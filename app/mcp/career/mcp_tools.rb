class Career::McpTools
  STRING = { type: "string", minLength: 1, maxLength: 255 }.freeze
  TEXT = { type: "string", maxLength: 20_000 }.freeze
  SALARY = { type: "integer", minimum: -(2**31), maximum: 2**31 - 1 }.freeze
  ID = { type: "integer", minimum: 1, maximum: 2**63 - 1 }.freeze
  CALLS_PER_MINUTE = 120

  def self.definitions
    statuses = { type: "string", enum: Career::JobApplication::STATUSES }
    priorities = { type: "string", enum: Career::JobApplication.priorities.keys }
    posting_fields = {
      company_name: STRING, role_title: STRING, job_url: { type: "string", minLength: 1, maxLength: 4_096 },
      source: STRING, remote_type: STRING, location: STRING, salary_min: SALARY, salary_max: SALARY,
      currency: { type: "string", minLength: 1, maxLength: 3 },
      fit_score: { type: "integer", minimum: 0, maximum: 100, description: "Optional fit score from 0 to 100." },
      priority: priorities, found_on: { type: "string", format: "date" }, notes: TEXT, job_description: TEXT
    }

    configuration = Career::McpConfiguration
    profile_read_scopes = [ configuration::READ, configuration::APPLICATION ]

    [
      tool(:get_career_application_profile, "Read the full Career profile, including contact details, profile text, links, CARL stories, experience, and both salary amounts. Optional fact keys report topics with no matching entry.", {
        job_id: ID, fact_keys: { type: "array", uniqueItems: true, maxItems: 50, items: { type: "string", minLength: 1, maxLength: 255 } }
      }, scopes: profile_read_scopes),
      tool(:update_career_application_profile, "Update your account’s Career profile and return the saved data. Omit fields to keep their values. An experience list replaces the existing list. Supply IDs to edit links or CARL stories, or omit IDs to add them.", {
        changes: profile_changes_schema
      }, required: [ :changes ], write: true, scopes: [ *profile_read_scopes, configuration::APPLICATION_WRITE ]),
      tool(:list_job_applications, "List saved postings and applications. Filter by status, priority, source, remote type, or pending action.", {
        status: statuses, priority: priorities, source: STRING, remote_type: STRING, needs_action: { type: "boolean" },
        limit: { type: "integer", minimum: 1, maximum: 50, default: 20 },
        offset: { type: "integer", minimum: 0, maximum: 2**31 - 51, default: 0 }
      }),
      tool(:get_job_application, "Read posting details, current application status, and any recorded submission by tracker ID.", { id: ID }, required: [ :id ]),
      tool(:list_financial_transactions, "Read actual financial transactions for the authorized household. Results are actual entries, not planned transactions.", {
        from: { type: "string", format: "date" }, to: { type: "string", format: "date" },
        entry_type: { type: "string", enum: Financial::Entry::ENTRY_TYPES },
        limit: { type: "integer", minimum: 1, maximum: 100, default: 20 },
        offset: { type: "integer", minimum: 0, maximum: 2**31 - 101, default: 0 }
      }),
      tool(:get_financial_transaction, "Read one actual financial transaction by ID from the authorized household.", { id: ID }, required: [ :id ]),
      tool(:save_job_posting, "Save a discovered posting in the Saved status with optional details such as a fit score from 0 to 100. Retries by posting URL return the existing record.",
        posting_fields, required: [ :company_name, :role_title, :job_url ], write: true),
      tool(:update_job_application, "Edit posting details by tracker ID. Include only the fields to change, such as fit_score, job_description, or notes. Use the status or submission tool for those actions.",
        { id: ID, **posting_fields }, required: [ :id ], write: true),
      tool(:record_job_application_submission, "Record submission for a tracked posting. Use an ISO 8601 timestamp with offset or omit it to use the current time. Retries return the existing submission.", {
        id: ID, submitted_at: { type: "string", format: "date-time" }
      }, required: [ :id ], write: true),
      tool(:update_job_application_status, "Change the status of a saved posting or application and optionally add a note to the timeline entry.", {
        id: ID, status: statuses, comment: { type: "string" }
      }, required: [ :id, :status ], write: true)
    ]
  end

  def self.profile_changes_schema
    short_text = { type: [ "string", "null" ], maxLength: 255 }
    long_text = { type: [ "string", "null" ], maxLength: 20_000 }
    url = { type: [ "string", "null" ], maxLength: 4_096 }
    contact = Career::Profile::CONTACT_FIELDS.index_with { |field| field.end_with?("_url") ? url : short_text }
    profile_fields = Career::Profile::PROFILE_FIELDS.index_with { |field| field.end_with?("_url") ? url : long_text }
    profile_fields["headline"] = short_text
    salary = {
      type: [ "object", "null" ], additionalProperties: false, properties: {
        amount: { type: "string", pattern: "^[0-9]{1,12}(\\.[0-9]{1,2})?$" },
        currency: { type: "string", pattern: "^[A-Z]{3}$" },
        period: { type: "string", enum: Career::Profile::SALARY_PERIODS }
      }
    }
    experience = Career::Profile::EXPERIENCE_FIELDS.index_with { { type: "string", maxLength: 4_000 } }
    experience["topic"] = STRING
    experience["engagement"] = { type: "string", enum: Career::Profile::ENGAGEMENT_TYPES }

    {
      type: "object", minProperties: 1, additionalProperties: false, properties: profile_fields.merge(
        contact: { type: "object", properties: contact, additionalProperties: false },
        salary_ask: salary, private_minimum: salary,
        experience: {
          type: "array", maxItems: Career::Profile::MAX_EXPERIENCE_ENTRIES,
          items: { type: "object", properties: experience, required: [ "topic" ], additionalProperties: false }
        },
        links: profile_records_schema(Career::ProfileLink::PROFILE_FIELDS.index_with { |field| field == "url" ? url : short_text }),
        carl_stories: profile_records_schema(Career::CarlStory::PROFILE_FIELDS.index_with { long_text })
      )
    }
  end

  def self.profile_records_schema(properties)
    {
      type: "array", maxItems: 50,
      items: { type: "object", properties: properties.merge(id: ID), minProperties: 1, additionalProperties: false }
    }
  end
  private_class_method :profile_changes_schema, :profile_records_schema

  def self.tool(name, description, properties, required: [], write: false, scopes: nil)
    configuration = Career::McpConfiguration
    scopes ||= write ? configuration::BASE_SCOPES : [ configuration::READ ]
    security = [ { type: "oauth2", scopes: scopes } ]
    MCP::Tool.define(
      name: name.to_s, description: description,
      input_schema: { properties: properties, required: required, additionalProperties: false },
      annotations: { read_only_hint: !write, idempotent_hint: true, destructive_hint: name.in?([ :update_career_application_profile, :update_job_application, :update_job_application_status ]), open_world_hint: false },
      meta: { securitySchemes: security }
    ) do |server_context:, **args|
      Career::McpTools.new(server_context.auth_info).call(name, scopes, args)
    end.tap do |definition|
      definition.define_singleton_method(:to_h) { super().merge(securitySchemes: security) }
    end
  end
  private_class_method :tool

  def initialize(auth)
    @auth = auth
  end

  def call(name, scopes, args)
    return insufficient_scope(scopes) unless scopes.all? { |scope| @auth&.scope?(scope) }

    @membership = AccountMembership.find(@auth.subject)
    if scopes.intersect?(Career::McpConfiguration::PROFILE_SCOPES) && !@membership.owner?
      return error("Application data requires an account owner.")
    end
    return error("Too many career tool calls. Try again in a minute.") if rate_limited?

    MCP::Tool::Response.new(structured_content: send(name, **args))
  rescue ActiveRecord::RecordNotFound
    error("Job application not found.")
  rescue ActiveRecord::RecordInvalid => e
    error(e.record.errors.full_messages.to_sentence)
  rescue ArgumentError => e
    error(e.message)
  end

  private

  def rate_limited?
    minute = Time.current.to_i / 60
    key = "career/mcp/tools/#{@membership.id}/#{minute}"
    Rails.cache.increment(key, 1, expires_in: 1.minute).to_i > CALLS_PER_MINUTE
  end

  def get_career_application_profile(job_id: nil, fact_keys: [])
    applications.find(job_id) if job_id
    account = @membership.account
    profile = account.career_profile || account.build_career_profile
    profile.application_data(job_id: job_id, fact_keys: fact_keys)
  end

  def update_career_application_profile(changes:)
    Career::Profile.update_application_data!(account: @membership.account, changes: changes).application_data
  end

  def list_job_applications(limit: 20, offset: 0, **filters)
    records = applications.filtered(**filters).recent_first.limit(limit + 1).offset(offset).to_a
    records_on_page = records.first(limit)
    company_names = Career::Company.for_account(@membership.account)
      .where(id: records_on_page.map(&:career_company_id)).pluck(:id, :name).to_h
    page = records_on_page.map { |record| posting_summary(record, company_name: company_names[record.career_company_id]) }
    { job_applications: page, next_offset: (offset + limit if records.length > limit) }
  end

  def get_job_application(id:)
    record = applications.find(id)
    company_name = Career::Company.for_account(@membership.account).where(id: record.career_company_id).pick(:name)
    posting_summary(record, company_name: company_name).merge(
      submission(record), record.slice(:source, :remote_type, :location, :salary_min, :salary_max, :priority, :fit_score, :found_on, :job_description, :notes),
      currency: record.salary_currency
    )
  end

  def list_financial_transactions(from: nil, to: nil, entry_type: nil, limit: 20, offset: 0)
    records = financial_entries.by_date
    records = records.where(entry_date: Date.iso8601(from)..) if from
    records = records.where(entry_date: ..Date.iso8601(to)) if to
    records = records.where(entry_type: entry_type) if entry_type
    page = records.limit(limit + 1).offset(offset).to_a
    { transactions: page.first(limit).map { |entry| financial_transaction_summary(entry) }, next_offset: (offset + limit if page.length > limit) }
  rescue Date::Error
    raise ArgumentError, "Provide from and to dates in YYYY-MM-DD format."
  end

  def get_financial_transaction(id:)
    financial_transaction_summary(financial_entries.find(id))
  end

  def financial_entries
    Financial::Entry.for_account(@membership.account)
  end

  def financial_transaction_summary(entry)
    entry.slice(:id, :entry_type, :entry_date, :entry_time, :amount, :description, :notes, :category_id,
      :financial_account_id, :counterparty_financial_account_id, :financial_liability_id,
      :counterparty_financial_liability_id, :planned_expense_id, :budget_period_id)
  end

  def save_job_posting(**params)
    params[:found_on] = parse_found_on(params[:found_on]) if params.key?(:found_on)
    record = Career::JobApplication.save_discovered_posting(account: @membership.account, user: @membership.user, params: params)
    write_summary(record)
  end

  def update_job_application(id:, **params)
    record = applications.find(id)
    params[:found_on] = parse_found_on(params[:found_on]) if params.key?(:found_on)
    if params.key?(:job_url)
      Career::JobApplication.normalized_posting_url!(params[:job_url])
      params[:job_url] = params[:job_url].strip
    end
    record.update_status!(params, actor: @membership.user)
    write_summary(record)
  end

  def record_job_application_submission(id:, submitted_at: nil)
    record = applications.find(id)
    timestamp = parse_submission_timestamp(submitted_at) if submitted_at
    record.record_submission!(actor: @membership.user, submitted_at: timestamp)
    write_summary(record).merge(submission(record))
  end

  def update_job_application_status(id:, status:, comment: nil)
    record = applications.find(id)
    record.update_status!({ status: status }, actor: @membership.user, comment: comment)
    write_summary(record)
  end

  def parse_found_on(value)
    date = Date.iso8601(value)
    raise Date::Error unless date.iso8601 == value

    date
  rescue Date::Error
    raise ArgumentError, "Provide a valid found_on date in YYYY-MM-DD format."
  end

  def parse_submission_timestamp(value)
    raise Date::Error unless value.match?(/(?:[Zz]|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/)

    DateTime.rfc3339(value).to_time
  rescue Date::Error
    raise ArgumentError, "Provide a valid ISO 8601 submission timestamp with an offset."
  end

  def applications
    Career::JobApplication.for_account(@membership.account)
  end

  def write_summary(record)
    path = Rails.application.routes.url_helpers.career_job_application_path(record)
    { id: record.id, status: record.status, record_url: "#{Career::McpConfiguration.origin}#{path}" }
  end

  def posting_summary(record, company_name:)
    write_summary(record).merge(company_name: company_name, role_title: record.role_title, job_url: record.job_url)
  end

  def submission(record)
    { applied_on: record.applied_on&.iso8601, submitted_at: record.submission_event&.occurred_at&.utc&.iso8601 }
  end

  def error(message, meta: nil)
    MCP::Tool::Response.new([ { type: "text", text: message } ], error: true, meta: meta)
  end

  def insufficient_scope(scopes)
    message = "Reconnect to authorize the required career permissions."
    challenge = MCP::Server::OAuth::Challenge.build(
      error: "insufficient_scope", error_description: message, scope: scopes.join(" "),
      resource_metadata: Career::McpConfiguration.resource_metadata.well_known_url
    )
    error(message, meta: { "mcp/www_authenticate" => [ challenge ] })
  end
end
