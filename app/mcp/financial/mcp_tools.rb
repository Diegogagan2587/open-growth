class Financial::McpTools
  ID = { type: "integer", minimum: 1 }.freeze
  DATE = { type: "string", format: "date" }.freeze
  TEXT = { type: "string", minLength: 1, maxLength: 255 }.freeze
  DECIMAL = { type: "string", pattern: '^[0-9]{1,10}(\.[0-9]{1,2})?$' }.freeze
  TYPES = { type: "string", enum: Financial::Entry::ENTRY_TYPES }.freeze
  PAGE = { limit: { type: "integer", minimum: 1, maximum: 100 }, cursor: { type: "string", maxLength: 2048 } }.freeze

  def self.definitions
    [
      tool(:list_financial_accounts, "List household accounts and cards with aliases and types.", PAGE),
      tool(:list_financial_categories, "List household transaction categories.", PAGE),
      tool(:list_financial_transactions, "List posted transactions from either side of an account, transfer or payment.",
        PAGE.merge(instrument_id: ID, from: DATE, to: DATE, entry_type: TYPES)),
      tool(:get_financial_transaction, "Read a posted household transaction and its version.", { id: ID }, required: [ :id ]),
      tool(:create_reconciliation_draft, "Submit normalized MXN rows for individual owner review. Only a draft is written.", {
        instrument_id: ID, from: DATE, to: DATE, currency: { type: "string", enum: %w[MXN] },
        idempotency_key: { type: "string", pattern: "^[a-zA-Z0-9_-]{1,100}$" },
        rows: { type: "array", minItems: 1, maxItems: 100, items: row_schema }
      }, required: %i[instrument_id from to currency idempotency_key rows], proposal: true, write: true),
      tool(:get_reconciliation_draft, "Read a draft and each row's decision.", { id: ID }, required: [ :id ], proposal: true)
    ]
  end

  def self.row_schema
    changes = {
      entry_date: DATE, description: TEXT, amount: DECIMAL, entry_type: TYPES,
      **Financial::ReconciliationDraft::ROUTES.keys.index_with { ID.merge(type: %w[integer null]) }.symbolize_keys
    }
    object({
      bank: object({
        date: DATE, description: TEXT, amount: DECIMAL, reference: TEXT.merge(type: %w[string null]),
        direction: { type: "string", enum: %w[debit credit] },
        kind: { type: "string", enum: Financial::ReconciliationDraft::BANK_TYPES.keys }
      }, %i[date description amount direction kind]),
      proposal: object({
        action: { type: "string", enum: %w[link create correct] }, entry_id: ID,
        entry_version: { type: "string", format: "date-time" }, changes: object(changes, [])
      }, [ :action ])
    }, %i[bank proposal])
  end

  def self.object(properties, required)
    { type: "object", properties: properties, required: required, additionalProperties: false }
  end

  def self.tool(name, description, properties, required: [], proposal: false, write: false)
    scopes = [ Financial::McpConfiguration::READ ]
    scopes << Financial::McpConfiguration::PROPOSE if proposal
    security = [ { type: "oauth2", scopes: scopes } ]
    MCP::Tool.define(name: name.to_s, description: description, input_schema: object(properties, required),
      annotations: { read_only_hint: !write, idempotent_hint: true, destructive_hint: false, open_world_hint: false },
      meta: { securitySchemes: security }) do |server_context:, **args|
      Financial::McpTools.new(server_context.auth_info).call(name, scopes, args)
    end.tap do |definition|
      definition.define_singleton_method(:to_h) { super().merge(securitySchemes: security) }
    end
  end

  def initialize(auth)
    @auth = auth
  end

  def call(name, scopes, args)
    unless scopes.all? { |scope| @auth&.scope?(scope) }
      return MCP::Tool::Response.new([ { type: "text", text: "Insufficient Finance permission." } ], error: true,
        meta: { "mcp/www_authenticate" => [ %(Bearer error="insufficient_scope", scope="#{scopes.join(' ')}") ] })
    end

    @membership = AccountMembership.owners.find(@auth.subject)
    key = "finance/mcp/#{@membership.id}/#{Time.current.to_i / 60}"
    return error("Too many Finance requests.") if Rails.cache.increment(key, 1, expires_in: 1.minute).to_i > 120

    MCP::Tool::Response.new(structured_content: send(name, **args))
  rescue ActiveRecord::RecordNotFound
    error("Record not available in this household.")
  rescue Financial::ReconciliationDraft::Conflict => e
    error(e.message)
  rescue ArgumentError, TypeError, KeyError, ActiveRecord::RecordInvalid
    error("Invalid Finance input. Check dates, decimal amounts, references and MXN.")
  end

  private

  def account
    @membership.account
  end

  def list_financial_accounts(limit: 20, cursor: nil)
    page(Financial::Account.for_account(account), "accounts", limit, cursor) do |record|
      { id: record.id, alias: record.name.to_s.gsub(/(?:\d[ -]?){12,}/, "[redacted]"), type: record.account_type }
    end
  end

  def list_financial_categories(limit: 20, cursor: nil)
    page(Category.for_account(account), "categories", limit, cursor) { |record| record.slice(:id, :name) }
  end

  def page(scope, key, limit, cursor)
    binding = [ key, account.id ]
    last_id = decode_cursor(cursor, binding)&.first
    scope = scope.where("id > ?", last_id) if last_id
    records = scope.order(:id).limit(limit + 1).to_a
    { key => records.first(limit).map { |record| yield record },
      next_cursor: (encode_cursor(binding, [ records[limit - 1].id ]) if records.size > limit) }
  end

  def list_financial_transactions(instrument_id: nil, from: nil, to: nil, entry_type: nil, limit: 20, cursor: nil)
    scope = Financial::Entry.for_account(account)
    scope = scope.touching_instrument(Financial::Account.for_account(account).find(instrument_id)) if instrument_id
    first_day = Date.iso8601(from) if from
    last_day = Date.iso8601(to) if to
    raise ArgumentError if first_day && last_day && first_day > last_day

    scope = scope.where(entry_date: first_day..) if first_day
    scope = scope.where(entry_date: ..last_day) if last_day
    scope = scope.where(entry_type: entry_type) if entry_type
    binding = [ "transactions", account.id, instrument_id, from, to, entry_type ]
    if (position = decode_cursor(cursor, binding))
      scope = scope.where("(entry_date, id) < (?, ?)", Date.iso8601(position[0]), position[1])
    end

    records = scope.order(entry_date: :desc, id: :desc).limit(limit + 1).to_a
    last = records[limit - 1]
    { transactions: records.first(limit).map { |entry| transaction(entry) },
      next_cursor: (encode_cursor(binding, [ last.entry_date.iso8601, last.id ]) if records.size > limit) }
  end

  def get_financial_transaction(id:)
    transaction(Financial::Entry.for_account(account).find(id))
  end

  def transaction(entry)
    route = entry.instrument_route
    entry.slice(:id, :entry_type, :category_id, :financial_account_id, :counterparty_financial_account_id,
      :financial_liability_id, :counterparty_financial_liability_id)
      .merge("description" => entry.description.gsub(/(?:\d[ -]?){12,}/, "[redacted]"), "date" => entry.entry_date.iso8601,
        "amount" => entry.amount.to_s("F"), "version" => entry.updated_at.utc.iso8601(6),
        "source_id" => route[:source], "destination_id" => route[:destination])
  end

  def create_reconciliation_draft(**args)
    draft_summary(Financial::ReconciliationDraft.import!(account: account, **args))
  end

  def get_reconciliation_draft(id:)
    draft_summary(Financial::ReconciliationDraft.for_account(account).find(id))
  end

  def draft_summary(draft)
    path = Rails.application.routes.url_helpers.finance_reconciliation_path(draft)
    { id: draft.id, review_url: "#{Financial::McpConfiguration.origin}#{path}", currency: draft.currency,
      instrument_id: draft.instrument_id, from: draft.period_start.iso8601, to: draft.period_end.iso8601,
      rows: draft.rows.map { |row| { id: row.id, action: row.proposal["action"], status: row.status, entry_id: row.applied_entry_id } } }
  end

  def encode_cursor(binding, position)
    verifier.generate([ binding, position ], purpose: :finance_page)
  end

  def decode_cursor(cursor, binding)
    return if cursor.nil?

    signed_binding, position = verifier.verified(cursor, purpose: :finance_page)
    raise ArgumentError, "Invalid cursor." unless signed_binding == binding

    position
  end

  def verifier
    Rails.application.message_verifier(:finance_mcp_cursor)
  end

  def error(message)
    MCP::Tool::Response.new([ { type: "text", text: message } ], error: true)
  end
end
