module Projects
  class Task < ApplicationRecord
    STATUSES = %w[blocked backlog in_progress in_review done cancelled].freeze
    PRIORITIES = %w[low medium high].freeze
    ROI_ESTIMATES = [ 1, 2, 3, 5, 8, 13, 21 ].freeze

    belongs_to :project, optional: true
    belongs_to :board_column, optional: true, inverse_of: :tasks
    belongs_to :taskable, polymorphic: true, optional: true
    belongs_to :account
    belongs_to :user, foreign_key: :owner_id
    has_many :dashboard_task_deferrals,
      as: :task,
      class_name: "Projects::Task::Deferral",
      dependent: :destroy
    has_many :comments, class_name: "Projects::Task::Comment", dependent: :destroy
    has_many :project_docs, through: :project
    has_many :project_links, through: :project
    has_many :project_meetings, through: :project

    before_validation :clear_previous_board_column, if: :will_save_change_to_project_id?
    before_validation :clear_task_board_position, if: :will_save_change_to_status?
    before_validation :clear_project_board_position, if: :project_lane_changed?
    before_create :set_account_and_task_number

    normalizes :contexts, with: ->(values) { values.compact.map { |value| value.squish.downcase }.reject(&:blank?).uniq }

    validates :title, presence: true
    validates :task_number, uniqueness: { scope: :account_id, allow_nil: true }
    validates :status, inclusion: { in: STATUSES }
    validates :priority, inclusion: { in: PRIORITIES }
    validates :expected_benefit, :estimated_effort,
      numericality: { only_integer: true }, inclusion: { in: ROI_ESTIMATES }, allow_nil: true
    validate :board_column_matches_project
    validate :owner_belongs_to_account, if: -> { new_record? || will_save_change_to_owner_id? || will_save_change_to_account_id? }
    scope :for_account, ->(account) { where(account_id: account.id) }
    scope :owned_by, ->(user) { where(owner_id: user.id) }
    scope :pending, -> { where(status: %w[blocked backlog in_progress in_review]) }
    scope :completed, -> { where(status: %w[done cancelled]) }
    scope :by_status, ->(status) { status.present? ? where(status: status) : all }
    scope :by_priority, ->(priority) { priority.present? ? where(priority: priority) : all }
    scope :by_project, ->(project_id) do
      if project_id.blank? || project_id == "all"
        all
      elsif project_id == "unassigned"
        where(project_id: nil)
      else
        where(project_id: project_id)
      end
    end
    scope :by_context, ->(name) { name.present? ? where("? = ANY(tasks.contexts)", name) : all }
    scope :unassigned, -> { where(project_id: nil) }

    # Sort scopes
    scope :by_urgency, lambda {
      # Overdue first, then high priority, then soonest due date
      order(
        Arel.sql("CASE WHEN due_date < CURRENT_DATE THEN 0 ELSE 1 END"),
        Arel.sql("CASE WHEN priority = 'high' THEN 0 WHEN priority = 'medium' THEN 1 ELSE 2 END"),
        Arel.sql("CASE WHEN due_date IS NULL THEN 1 ELSE 0 END"),
        due_date: :asc,
        created_at: :desc
      )
    }
    scope :by_priority_desc, lambda {
      order(
        Arel.sql("CASE WHEN priority = 'high' THEN 0 WHEN priority = 'medium' THEN 1 ELSE 2 END"),
        Arel.sql("CASE WHEN due_date IS NULL THEN 1 ELSE 0 END"),
        due_date: :asc
      )
    }
    scope :by_due_date_asc, lambda {
      order(
        Arel.sql("CASE WHEN due_date < CURRENT_DATE THEN 0 ELSE 1 END"),
        Arel.sql("CASE WHEN due_date IS NULL THEN 1 ELSE 0 END"),
        due_date: :asc
      )
    }
    scope :by_task_board_position, -> { order(task_board_position: :asc) }
    scope :by_project_board_position, -> { order(project_board_position: :asc) }
    scope :by_roi, -> { order(Arel.sql("expected_benefit::numeric / NULLIF(estimated_effort, 0) DESC NULLS LAST")) }
    scope :newest_first, -> { order(created_at: :desc) }

    before_save :sync_completed_at, if: :will_save_change_to_status?
    after_update :clear_dashboard_task_deferrals, if: :dashboard_visibility_changed?

    def self.context_names
      distinct.pluck(Arel.sql("unnest(tasks.contexts)")).sort
    end

    def contexts_text
      contexts.join(", ")
    end

    def contexts_text=(text)
      self.contexts = text.split(",")
    end

    def roi_score
      expected_benefit.fdiv(estimated_effort) if expected_benefit && estimated_effort&.positive?
    end

    def status_label
      I18n.t("tasks.status.#{status}", default: status)
    end

    def priority_label
      I18n.t("tasks.priority.#{priority}", default: priority)
    end

    def project_name
      project&.name || I18n.t("tasks.project.unassigned", default: "Unassigned")
    end

    def overdue?
      due_date.present? && due_date < Date.current
    end

    private

    def clear_task_board_position
      self.task_board_position = nil
    end

    def project_lane_changed?
      will_save_change_to_project_id? || will_save_change_to_board_column_id? ||
        (will_save_change_to_status? && project_board_position.present? && !project&.board_columns&.exists?)
    end

    def clear_project_board_position
      self.project_board_position = nil
    end

    def clear_previous_board_column
      self.board_column_id = nil unless will_save_change_to_board_column_id?
    end

    def board_column_matches_project
      return if board_column_id.blank?
      return if Projects::BoardColumn.exists?(id: board_column_id, project_id: project_id, account_id: account_id)

      errors.add(:board_column, :invalid)
    end

    def owner_belongs_to_account
      return if account.nil? || owner_id.nil?
      return if account.account_memberships.exists?(user_id: owner_id)

      errors.add(:user, "must be a member of this account")
    end

    def set_account_and_task_number
      self.account = Current.account if account.nil?
      generate_task_number
    end

    def generate_task_number
      return if task_number.present?

      current_acc = account || Current.account
      last_task = Task.where(account_id: current_acc.id).order(created_at: :desc).first
      next_number = if last_task
                      last_task.task_number.match(/\d+/)&.to_s&.to_i.to_i + 1
      else
                      1
      end
      self.task_number = "TASK-#{next_number}"
    end

    def sync_completed_at
      _, new_status = status_change_to_be_saved

      if completed_status?(new_status)
        self.completed_at ||= Time.current
      else
        self.completed_at = nil
      end
    end

    def clear_dashboard_task_deferrals
      dashboard_task_deferrals.delete_all
    end

    def completed_status_changed?
      saved_change_to_status? && %w[done cancelled].include?(status)
    end

    def dashboard_visibility_changed?
      saved_change_to_owner_id? || completed_status_changed?
    end

    def completed_status?(value)
      %w[done cancelled].include?(value)
    end
  end
end
