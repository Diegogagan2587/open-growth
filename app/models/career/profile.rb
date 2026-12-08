module Career
  class Profile < ApplicationRecord
    CONTACT_FIELDS = %w[applicant_name email phone location linkedin_url github_url].freeze
    PROFILE_FIELDS = %w[website_url resume_url headline bio elevator_pitch unique_selling_point cover_letter_snippet salary_preferences notes].freeze
    EXPERIENCE_FIELDS = %w[topic context detail engagement started_on ended_on].freeze
    ENGAGEMENT_TYPES = %w[paid unpaid].freeze
    MAX_EXPERIENCE_ENTRIES = 300
    SALARY_PERIODS = %w[hour day week month year].freeze
    SALARY_FIELDS = %i[ask floor].flat_map { |kind| %w[amount currency period].map { |part| "salary_#{kind}_#{part}" } }.freeze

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

    scope :for_account, ->(account) { where(account_id: account.id) }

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
  end
end
