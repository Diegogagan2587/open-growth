module Career
  class Event < ApplicationRecord
    EVENT_TYPES = %w[
      found
      applied
      status_changed
      followed_up
      interview_scheduled
      interview_completed
      test_received
      test_completed
      rejected
      offer_received
      withdrawn
      ghosted
      note
    ].freeze

    belongs_to :account
    belongs_to :job_application,
      class_name: "Career::JobApplication",
      foreign_key: :career_job_application_id,
      inverse_of: :events

    validates :event_type, presence: true
    validates :event_type, inclusion: { in: EVENT_TYPES }
    validates :occurred_at, presence: true
    before_validation :omit_blank_note
    validate :note_is_text

    scope :for_account, ->(account) { where(account_id: account.id) }
    scope :recent_first, -> { order(occurred_at: :desc, created_at: :desc) }

    private

    def omit_blank_note
      return unless metadata.is_a?(Hash) && metadata.key?("note")

      note = metadata["note"]
      if note.nil? || (note.is_a?(String) && note.blank?)
        self.metadata = metadata.except("note")
      end
    end

    def note_is_text
      return unless metadata.is_a?(Hash) && metadata.key?("note")

      errors.add(:note, "must be a string") unless metadata["note"].is_a?(String)
    end
  end
end
