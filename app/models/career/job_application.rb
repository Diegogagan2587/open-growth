module Career
  class JobApplication < ApplicationRecord
    STATUSES = %w[saved researching applied screening interviewing technical_test offer rejected withdrawn ghosted].freeze

    belongs_to :account
    belongs_to :company,
      class_name: "Career::Company",
      foreign_key: :career_company_id,
      inverse_of: :job_applications

    has_many :events,
      class_name: "Career::Event",
      foreign_key: :career_job_application_id,
      dependent: :destroy,
      inverse_of: :job_application

    has_many :tasks, as: :taskable, class_name: "Projects::Task", dependent: :nullify
    has_many :documents, as: :documentable, class_name: "Projects::Doc", dependent: :nullify
    has_many :meetings, as: :meetingable, dependent: :nullify

    enum :priority, { low: 0, medium: 1, high: 2 }, prefix: true

    validate :company_matches_account, if: -> { will_save_change_to_career_company_id? || will_save_change_to_account_id? }

    validates :role_title, presence: true
    validates :status, inclusion: { in: STATUSES }
    validates :currency, presence: true
    validates :fit_score, inclusion: { in: 0..100 }, allow_nil: true

    scope :for_account, ->(account) { where(account_id: account.id) }
    scope :by_status, ->(status) { status.present? ? where(status: status) : all }
    scope :by_priority, lambda { |priority|
      return all if priority.blank?

      key = priority.to_s
      priorities.key?(key) ? where(priority: priorities[key]) : all
    }
    scope :by_source, ->(source) { source.present? ? where(source: source) : all }
    scope :by_remote_type, ->(remote_type) { remote_type.present? ? where(remote_type: remote_type) : all }
    scope :recent_first, -> { order(created_at: :desc, id: :desc) }
    scope :needs_action, lambda {
      joins(:tasks).merge(Projects::Task.pending).where("tasks.account_id = career_job_applications.account_id").distinct
    }

    scope :filtered, lambda { |status: nil, priority: nil, source: nil, remote_type: nil, needs_action: false|
      results = by_status(status).by_priority(priority).by_source(source).by_remote_type(remote_type)
      needs_action ? results.needs_action : results
    }

    def self.save_discovered_posting(account:, user:, params:)
      if (params[:salary_min].present? || params[:salary_max].present?) && params[:currency].blank?
        raise ArgumentError, "Provide the disclosed currency when saving salary figures."
      end

      url = normalized_posting_url!(params[:job_url])

      account.with_lock do
        existing = Career::JobApplication.for_account(account).where.not(job_url: nil).find_each.find do |record|
          normalized_posting_url(record.job_url) == url
        end
        next existing if existing

        result = JobApplications::CreateService.call(
          account: account, user: user, params: { priority: :medium }.merge(params, status: "saved", job_url: params[:job_url].strip)
        )
        raise ArgumentError, result.errors.to_sentence unless result.success?

        result.job_application
      end
    end

    def self.normalized_posting_url!(value)
      normalized_posting_url(value) || raise(ArgumentError, "Provide an HTTP or HTTPS posting URL.")
    end

    def self.normalized_posting_url(value)
      uri = URI.parse(value.to_s.strip)
      return unless uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.nil?

      uri.host = uri.host.downcase
      uri.path = "/" if uri.path.empty?
      uri.fragment = nil unless uri.fragment&.start_with?("/", "!")
      uri.to_s
    rescue URI::Error
      nil
    end
    private_class_method :normalized_posting_url

    def record_submission!(actor:, submitted_at: nil)
      submitted_at ||= Time.current

      with_lock(requires_new: true) do
        next if applied_on.present? || submission_event

        previous_status = status
        self.status = "applied" if status.in?(%w[saved researching])
        self.applied_on = submitted_at.to_date
        save!
        record_status_event!("applied", previous_status: previous_status, actor: actor, occurred_at: submitted_at)
      end
    end

    def update_status!(attributes, actor:, comment: nil)
      with_lock(requires_new: true) do
        previous_status = status
        assign_attributes(attributes.except(:company_name))
        if attributes[:company_name].present?
          self.company = Career::Company.find_or_create_by_name!(account, attributes[:company_name])
        end
        changed_status = previous_status != status
        self.applied_on ||= Date.current if changed_status && status == "applied"
        save!
        record_status_event!(status_event_type, previous_status: previous_status, actor: actor, note: comment) if changed_status
      end
    end

    def salary_currency
      currency if salary_min || salary_max
    end

    def submission_event
      events.for_account(account).where(event_type: "applied").order(:id).first
    end

    def suggested_actions
      existing_keys = tasks.pending
        .where("metadata ->> 'source' = ?", "career_template")
        .pluck(Arel.sql("metadata ->> 'template_key'"))
        .compact

      TaskTemplates.for_status(status).reject { |template| existing_keys.include?(template.key) }
    end

    private

    def record_status_event!(type, previous_status:, actor:, occurred_at: Time.current, note: nil)
      events.create!(
        account: account,
        event_type: type,
        occurred_at: occurred_at,
        metadata: { from: previous_status, to: status, updated_by_id: actor&.id, note: note }.compact
      )
    end

    def company_matches_account
      if company && company.account_id != account_id
        errors.add(:company, "must belong to the same account")
      end
    end

    def status_event_type
      case status
      when "applied", "rejected", "withdrawn", "ghosted" then status
      when "offer" then "offer_received"
      else "status_changed"
      end
    end
  end
end
