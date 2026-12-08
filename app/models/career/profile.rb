module Career
  class Profile < ApplicationRecord
    CONTACT_FIELDS = %w[applicant_name email phone location linkedin_url github_url].freeze
    PROFILE_FIELDS = %w[website_url resume_url headline bio elevator_pitch unique_selling_point cover_letter_snippet salary_preferences notes].freeze
    EXPERIENCE_FIELDS = %w[topic context detail engagement started_on ended_on].freeze
    ENGAGEMENT_TYPES = %w[paid unpaid].freeze
    MAX_EXPERIENCE_ENTRIES = 300
    SALARY_PERIODS = %w[hour day week month year].freeze
    SALARY_PARTS = %w[amount currency period].freeze
    SALARY_FIELDS = %i[ask floor].flat_map { |kind| SALARY_PARTS.map { |part| "salary_#{kind}_#{part}" } }.freeze

    belongs_to :account
    has_many :links,
      class_name: "Career::ProfileLink",
      foreign_key: :career_profile_id,
      dependent: :destroy,
      inverse_of: :profile
    has_many :carl_stories,
      class_name: "Career::CarlStory",
      foreign_key: :career_profile_id,
      dependent: :destroy,
      inverse_of: :profile

    validates :account_id, uniqueness: true
    validates :applicant_name, length: { maximum: 255 }, allow_nil: true
    validate :validate_application_data

    scope :for_account, ->(account) { where(account_id: account.id) }

    def self.update_application_data!(account:, changes:)
      changes = changes.deep_stringify_keys
      attributes = changes.slice(*PROFILE_FIELDS, "experience").merge(changes.fetch("contact", {}).slice(*CONTACT_FIELDS))
      { "salary_ask" => "ask", "private_minimum" => "floor" }.each do |field, kind|
        next unless changes.key?(field)

        salary = changes[field] || SALARY_PARTS.index_with { nil }
        salary.slice(*SALARY_PARTS).each { |part, value| attributes["salary_#{kind}_#{part}"] = value }
      end
      if attributes.empty? && changes.values_at("links", "carl_stories").all?(&:blank?)
        raise ArgumentError, "Provide at least one profile change."
      end

      account.with_lock do
        profile = for_account(account).first_or_initialize
        profile.update!(attributes)
        save_profile_records!(profile.links, changes["links"], Career::ProfileLink::PROFILE_FIELDS)
        save_profile_records!(profile.carl_stories, changes["carl_stories"], Career::CarlStory::PROFILE_FIELDS)
        profile
      end
    end

    def self.save_profile_records!(association, changes, fields)
      Array(changes).each do |change|
        attributes = change.slice(*fields)
        if change["id"]
          record = association.find_by(id: change["id"])
          raise ArgumentError, "A profile record was not found in this account." unless record

          record.update!(attributes)
        else
          association.find_or_create_by!(fields.index_with { |field| attributes[field] })
        end
      end
    end
    private_class_method :save_profile_records!

    def experience_entries
      return experience if experience.is_a?(Array)

      # Read the original grouped format until the owner next saves their entries.
      experience.flat_map do |category, rows|
        topic = category.humanize
        next [ { "topic" => topic, "detail" => "No experience reported." } ] if rows.empty?

        rows.map do |row|
          entry = row.slice(*EXPERIENCE_FIELDS).merge("topic" => topic)
          if category == "paid_rails_roles"
            entry.merge!("context" => row["employer"], "detail" => row["role"], "engagement" => "paid")
          end
          entry.compact_blank
        end
      end
    end

    def application_data(job_id: nil, fact_keys: [])
      entries = experience_entries
      topics = entries.pluck("topic").compact.map { |topic| normalize_topic(topic) }.to_set
      gaps = CONTACT_FIELDS.select { |field| self[field].blank? }.map { |field| "contact.#{field}" }
      gaps << "salary_ask" unless salary(:ask)
      gaps.concat(fact_keys.reject { |topic| topics.include?(normalize_topic(topic)) })

      slice(*PROFILE_FIELDS).merge(
        job_id: job_id, contact: slice(*CONTACT_FIELDS), salary_ask: salary(:ask), private_minimum: salary(:floor), experience: entries, missing_facts: gaps,
        links: links.order(:id).map { |link| link.slice(:id, *Career::ProfileLink::PROFILE_FIELDS) },
        carl_stories: carl_stories.order(:id).map { |story| story.slice(:id, *Career::CarlStory::PROFILE_FIELDS) }
      )
    end

    private

    def normalize_topic(topic)
      topic.tr("_", " ").squish.downcase
    end

    def salary(kind)
      amount = self["salary_#{kind}_amount"]
      if amount
        { amount: format("%.2f", amount), currency: self["salary_#{kind}_currency"], period: self["salary_#{kind}_period"] }
      end
    end

    def validate_application_data
      %i[ask floor].each do |kind|
        amount, currency, period = %i[amount currency period].map { |field| self["salary_#{kind}_#{field}"].presence }
        next if [ amount, currency, period ].all?(&:nil?)
        unless amount&.positive? && amount < 1_000_000_000_000 && currency&.match?(/\A[A-Z]{3}\z/) && SALARY_PERIODS.include?(period)
          errors.add(:base, "Enter a positive salary #{kind}, three-letter currency, and period together.")
        end
      end

      return unless will_save_change_to_experience? && experience.is_a?(Array)

      if experience.size > MAX_EXPERIENCE_ENTRIES
        errors.add(:experience, "can have up to #{MAX_EXPERIENCE_ENTRIES} entries")
      end
      experience.each_with_index do |entry, index|
        valid = entry.is_a?(Hash) && (entry.keys - EXPERIENCE_FIELDS).empty? &&
          entry.values.all? { |value| value.is_a?(String) && value.length <= 4_000 } &&
          entry["topic"].present? && entry["topic"].length <= 255 &&
          (entry["engagement"].blank? || ENGAGEMENT_TYPES.include?(entry["engagement"]))
        errors.add(:experience, "entry #{index + 1} needs a topic and valid details") unless valid
      end
    end
  end
end
