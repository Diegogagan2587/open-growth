class Financial::ReconciliationDraft < ApplicationRecord
  self.table_name = "financial_reconciliation_drafts"

  class Conflict < StandardError; end

  ROUTES = {
    "financial_account_id" => Financial::Asset,
    "counterparty_financial_account_id" => Financial::Asset,
    "financial_liability_id" => Financial::Liability,
    "counterparty_financial_liability_id" => Financial::Liability,
    "category_id" => Category
  }.freeze
  ENTRY_FIELDS = (%w[entry_date description amount entry_type] + ROUTES.keys).freeze
  BANK_TYPES = {
    "ordinary" => %w[inflow outflow liability_charge loan_disbursement adjustment],
    "transfer" => %w[transfer],
    "card_payment" => %w[liability_payment]
  }.freeze
  ENTRY_INSTRUMENT_FIELDS = {
    "inflow" => %w[financial_account_id counterparty_financial_liability_id],
    "outflow" => %w[financial_account_id],
    "transfer" => %w[financial_account_id counterparty_financial_account_id],
    "liability_charge" => %w[financial_liability_id],
    "liability_payment" => %w[financial_account_id financial_liability_id],
    "loan_disbursement" => %w[financial_account_id financial_liability_id counterparty_financial_liability_id],
    "adjustment" => %w[financial_account_id]
  }.freeze

  belongs_to :account, class_name: "::Account"
  belongs_to :instrument, class_name: "Financial::Account", inverse_of: :reconciliation_drafts
  has_many :rows, -> { order(:id) }, class_name: "Financial::ReconciliationDraft::Row", foreign_key: :draft_id,
    inverse_of: :draft, dependent: :destroy

  scope :for_account, ->(account) { where(account: account) }

  def self.import!(account:, instrument_id:, from:, to:, currency:, idempotency_key:, rows:)
    raise ArgumentError, "Explicit MXN is required." unless currency == "MXN"
    raise ArgumentError, "Provide 1 to 100 rows." unless rows.is_a?(Array) && rows.size.in?(1..100)
    raise ArgumentError, "Invalid idempotency key." unless idempotency_key.to_s.match?(/\A[a-zA-Z0-9_-]{1,100}\z/)

    instrument = Financial::Account.for_account(account).find(instrument_id)
    first_day = Date.iso8601(from)
    last_day = Date.iso8601(to)
    raise ArgumentError, "Invalid statement period." if first_day > last_day

    draft = new(account: account, instrument: instrument, period_start: first_day, period_end: last_day,
      currency: currency, idempotency_key: idempotency_key)
    normalized = rows.map do |item|
      item = item.stringify_keys
      raise ArgumentError, "Expected bank and proposal." unless item.keys.sort == %w[bank proposal]

      [ draft.normalize_bank(item.fetch("bank")), item.fetch("proposal").deep_stringify_keys ]
    end
    submission_digest = digest([ instrument.id, first_day, last_day, currency,
      normalized.map { |bank, proposal| [ bank, proposal.sort.to_h.merge("changes" => proposal.fetch("changes", {}).sort.to_h) ] } ])
    statement = digest([ instrument.id, first_day, last_day, normalized.map { |bank, _| digest(bank) }.sort ])
    occurrences = Hash.new(0)

    account.with_lock do
      existing = for_account(account).find_by(idempotency_key: idempotency_key)
      if existing
        raise Conflict, "That idempotency key belongs to another submission." if existing.submission_digest != submission_digest

        next existing
      end

      draft.update!(submission_digest: submission_digest)
      normalized.each do |bank, submitted_proposal|
        proposal = draft.normalize_proposal(submitted_proposal)
        row_digest = digest(bank)
        occurrences[row_digest] += 1
        draft.rows.create!(instrument: instrument, reference: bank["reference"], original_bank: bank, bank: bank,
          original_proposal: proposal, proposal: proposal,
          import_identity: digest([ statement, row_digest, occurrences.fetch(row_digest) ]))
      end
      draft
    end
  end

  def self.digest(value)
    Digest::SHA256.hexdigest(ActiveSupport::JSON.encode(value))
  end

  def review(row)
    return row.audit.slice("before", "after").symbolize_keys.merge(classification: row.status) if row.status != "pending"

    review_data(row, lock: false).except(:result)
  end

  def revise!(row, owner:, revision:, bank:, proposal:)
    decide(row, owner) do |locked|
      check_revision!(locked, revision)
      bank = normalize_bank(bank)
      proposal = normalize_proposal(proposal)
      locked.update!(bank: bank, reference: bank["reference"], proposal: proposal)
    end
  end

  def reject!(row, owner:, revision:)
    decide(row, owner) do |locked|
      check_revision!(locked, revision)
      locked.update!(status: "rejected", audit: decision_audit(owner))
    end
  end

  def currency_confirmed?
    rows.where(status: "approved").exists?
  end

  def approve!(row, owner:, review:, mxn_confirmed:, distinct: false)
    decide(row, owner, retry_version: review) do |locked|
      raise Conflict, "Confirm MXN before approving." unless currency == "MXN" && (mxn_confirmed || currency_confirmed?)

      current = review_data(locked, lock: true)
      raise Conflict, "The row or ledger changed. Review it again." unless current.fetch(:version) == review
      raise Conflict, current.fetch(:message) unless current.fetch(:approvable)
      if current.fetch(:classification) == :possible_duplicate && locked.proposal.fetch("action") != "link" && !distinct
        raise Conflict, "Confirm that this is a distinct transaction."
      end

      result = current.fetch(:result)
      result.save! if locked.proposal.fetch("action") != "link"
      locked.update!(status: "approved", applied_entry_id: result.id, audit: decision_audit(owner).merge(
        "review" => review, "before" => current.fetch(:before), "after" => snapshot(result), "entry_id" => result.id,
        "currency" => currency, "confirmed_mxn" => mxn_confirmed, "confirmed_distinct" => distinct
      ))
    end
  rescue ActiveRecord::RecordNotUnique
    raise Conflict, "This bank row or ledger entry was already reconciled for this account or card."
  end

  def normalize_bank(input)
    input = input.stringify_keys
    raise ArgumentError, "Unknown bank fields." if (input.keys - %w[date description amount direction kind reference]).any?

    date = Date.iso8601(input.fetch("date"))
    raise ArgumentError, "Bank row falls outside the statement period." unless date.between?(period_start, period_end)
    raise ArgumentError, "Invalid bank direction." unless input["direction"].in?(%w[debit credit])
    raise ArgumentError, "Invalid bank movement kind." unless input["kind"].in?(BANK_TYPES.keys)

    { "date" => date.iso8601, "description" => safe_text(input["description"]), "amount" => decimal(input["amount"]),
      "direction" => input["direction"], "kind" => input["kind"], "reference" => safe_text(input["reference"], optional: true) }
  end

  def normalize_proposal(input)
    input = input.stringify_keys
    action = input["action"]
    raise ArgumentError, "Invalid proposal." unless action.in?(%w[link create correct]) &&
      (input.keys - %w[action entry_id entry_version changes]).empty?

    changes = (input["changes"] || {}).stringify_keys
    raise ArgumentError, "Unknown proposed fields." if (changes.keys - ENTRY_FIELDS).any?
    raise ArgumentError, "A link cannot edit an entry." if action == "link" && changes.any?
    raise ArgumentError, "Provide the proposed changes." if action != "link" && changes.empty?

    changes.each do |field, value|
      changes[field] = case field
      when "amount" then decimal(value)
      when "description" then safe_text(value)
      when "entry_date" then Date.iso8601(value).iso8601
      when "entry_type"
        raise ArgumentError, "Invalid entry type." unless Financial::Entry::ENTRY_TYPES.include?(value)

        value
      else
        ROUTES.fetch(field).for_account(account).find(value).id unless value.blank?
      end
    end

    normalized = { "action" => action, "changes" => changes.sort.to_h }
    return normalized if action == "create" && input["entry_id"].blank? && input["entry_version"].blank?
    raise ArgumentError, "A creation cannot target an entry." if action == "create"
    raise ArgumentError, "Provide the target entry version." if input["entry_version"].blank?

    entry = Financial::Entry.for_account(account).find(input["entry_id"])
    normalized.merge("entry_id" => entry.id, "entry_version" => Time.iso8601(input["entry_version"]).utc.iso8601(6))
  end

  private

  def review_data(row, lock:)
    proposal = row.proposal
    target_scope = Financial::Entry.for_account(account)
    target = (lock ? target_scope.lock : target_scope).find_by(id: proposal["entry_id"])
    before = snapshot(target)
    creating_routed_entry = !target || !target.entry_type.in?(%w[transfer liability_payment])
    protected = target && proposal["action"] == "correct" && protected_entry?(target)
    result = target || Financial::Entry.new(account: account)
    result.assign_attributes(proposal.fetch("changes"))
    after = snapshot(result)
    duplicates = Financial::Entry.for_account(account).touching_instrument(instrument)
      .where(entry_date: Date.iso8601(row.bank.fetch("date")), amount: row.bank.fetch("amount")).order(:id)
    duplicates = duplicates.where.not(id: target.id) if target
    duplicates = duplicates.limit(10).map { |entry| [ entry.id, entry_version(entry) ] }
    message = review_problem(row, target, result, protected: protected, creating_routed_entry: creating_routed_entry)
    classification = if message
      :manual_review
    elsif duplicates.any?
      :possible_duplicate
    elsif proposal["action"] == "link" && before["entry_date"] == row.bank.fetch("date") &&
        before["description"].casecmp?(row.bank.fetch("description"))
      :safe_match
    else
      :review_required
    end
    version = self.class.digest([ id, row.id, row.lock_version, before, after, duplicates, message ])
    { target_changed: before && proposal["entry_version"] != before["version"],
      before: before, after: after, candidates: duplicates.map(&:first), message: message, classification: classification,
      version: version, approvable: message.nil?, result: result }
  end

  def review_problem(row, target, result, protected:, creating_routed_entry:)
    return "The target entry no longer exists." if row.proposal["entry_id"] && !target
    return "This bank row was already reconciled." if reconciled?(row, target)
    return "Corrections to loan or plan entries require manual review." if protected
    return "An account or category is unavailable." unless scoped_routes?(result)
    return "The entry fields do not pass validation." unless result.valid?
    return "The entry does not match the bank movement kind." unless BANK_TYPES.fetch(row.bank.fetch("kind")).include?(result.entry_type)
    if row.proposal["action"] != "link"
      return "Loan disbursements require manual review." if result.entry_type == "loan_disbursement"

      unused = ROUTES.keys - ENTRY_INSTRUMENT_FIELDS.fetch(result.entry_type) - [ "category_id" ]
      return "Clear accounts that do not belong to this entry type." if unused.any? { |field| result.public_send(field).present? }
    end

    delta = instrument.asset? ? result.account_delta_for(instrument_id) : -result.liability_delta_for(instrument_id)
    bank_amount = BigDecimal(row.bank.fetch("amount"))
    bank_amount = -bank_amount if row.bank.fetch("direction") == "debit"
    return "The amount and direction must match this bank row." if delta != bank_amount
    if creating_routed_entry && result.entry_type.in?(%w[transfer liability_payment]) &&
        result.financial_account_id != instrument_id
      return "Reconcile this payment or transfer from the originating account first."
    end
    return "Adjustments require manual review." if !target && result.entry_type == "adjustment"

    nil
  end

  def reconciled?(row, entry)
    approved = Financial::ReconciliationDraft::Row.where(instrument_id: instrument_id, status: "approved").where.not(id: row.id)
    return true if row.reference && approved.exists?(reference: row.reference)
    return true if approved.exists?(import_identity: row.import_identity)

    entry && approved.exists?(applied_entry_id: entry.id)
  end

  def protected_entry?(entry)
    entry.financial_loan_id || entry.income_event_id || entry.planned_expense_id || entry.funding_source_id ||
      Financial::Loan.for_account(account).where(activation_expense_entry_id: entry.id)
        .or(Financial::Loan.for_account(account).where(disbursement_fee_entry_id: entry.id)).exists? ||
      Financial::Loan::Installment.where(account: account, payment_entry_id: entry.id)
        .or(Financial::Loan::Installment.where(account: account, interest_entry_id: entry.id)).exists?
  end

  def scoped_routes?(entry)
    ROUTES.all? do |field, model|
      value = entry.public_send(field)
      value.nil? || model.for_account(account).exists?(value)
    end
  end

  def snapshot(entry)
    return unless entry

    route = entry.instrument_route
    entry.slice(*ENTRY_FIELDS).merge("id" => entry.id, "version" => entry_version(entry),
      "entry_date" => entry.entry_date&.iso8601, "amount" => entry.amount&.to_s("F"),
      "source_id" => route[:source], "destination_id" => route[:destination])
  end

  def entry_version(entry)
    entry.updated_at&.utc&.iso8601(6)
  end

  def decide(row, owner, retry_version: nil)
    account.with_lock do
      membership = account.account_memberships.lock.find(owner.id)
      raise ActiveRecord::RecordNotFound unless membership.owner?

      locked = rows.lock.find(row.id)
      if locked.status == "approved" && retry_version && locked.audit["review"] == retry_version
        next locked
      end
      raise Conflict, "This row already has a decision." unless locked.status == "pending"

      yield locked
      locked
    end
  end

  def check_revision!(row, revision)
    raise Conflict, "The row changed. Review it again." if row.lock_version.to_s != revision.to_s
  end

  def decision_audit(owner)
    { "user_id" => owner.user_id, "membership_id" => owner.id, "decided_at" => Time.current.iso8601(6) }
  end

  def decimal(value)
    raise ArgumentError, "Use a positive exact decimal string with up to two decimal places." unless
      value.is_a?(String) && value.match?(/\A\d{1,10}(?:\.\d{1,2})?\z/) && BigDecimal(value).positive?

    BigDecimal(value).to_s("F")
  end

  def safe_text(value, optional: false)
    return if optional && value.blank?

    unless value.is_a?(String) && value.strip.present? && value.length <= 255 &&
        !value.match?(/[[:cntrl:]]|(?:\d[ -]?){12,}/)
      raise ArgumentError, "Use a short sanitized description or opaque reference without bank details."
    end

    value.strip
  end
end
