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

    def update_status!(attributes, actor:)
      with_lock(requires_new: true) do
        previous_status = status
        assign_attributes(attributes)
        changed_status = previous_status != status
        self.applied_on ||= Date.current if changed_status && status == "applied"
        save!
        record_status_event!(status_event_type, previous_status: previous_status, actor: actor) if changed_status
      end
    end

    def suggested_actions
      existing_keys = tasks.pending
        .where("metadata ->> 'source' = ?", "career_template")
        .pluck(Arel.sql("metadata ->> 'template_key'"))
        .compact

      TaskTemplates.for_status(status).reject { |template| existing_keys.include?(template.key) }
    end

    private

    def record_status_event!(type, previous_status:, actor:, occurred_at: Time.current)
      events.create!(
        account: account,
        event_type: type,
        occurred_at: occurred_at,
        metadata: { from: previous_status, to: status, updated_by_id: actor&.id }.compact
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
