class Financial::PlannedTransaction < PlannedExpense
  KINDS = %w[outflow liability_charge transfer liability_payment].freeze
  EXECUTION_STATUSES = %w[pending applied cancelled skipped].freeze
  DISMISSED_EXECUTION_STATUSES = %w[cancelled skipped].freeze
  SKIPPED_EXECUTION_STATUS = "skipped"
  IMPORTANCES = %w[low normal high essential].freeze

  attr_accessor :require_template_route
  attr_writer :transaction_type

  belongs_to :planned_transaction_template, class_name: "Financial::PlannedTransaction::Template", optional: true
  belongs_to :income_event, optional: true
  belongs_to :plan, class_name: "Financial::Plan", foreign_key: :income_event_id, optional: true

  alias_attribute :planned_amount, :amount
  alias_attribute :planned_execution_date, :planned_for

  before_validation :append_to_plan, on: :create

  validates :kind, inclusion: { in: KINDS }
  validates :execution_status, inclusion: { in: EXECUTION_STATUSES }
  validates :importance, inclusion: { in: IMPORTANCES }
  validates :position, numericality: { only_integer: true, greater_than: 0 }, uniqueness: { scope: :income_event_id }, if: :income_event_id?
  validate :plan_accepts_expectation_changes
  validate :category_belongs_to_account
  validate :template_route_is_usable, if: :require_template_route

  scope :unassigned, -> { where(income_event_id: nil) }

  def transaction_type
    @transaction_type || (kind.in?(%w[transfer liability_payment]) ? "transfer" : "expense")
  end

  def assign_template_fields(attributes)
    self.require_template_route = true
    self.transaction_type = attributes[:transaction_type].to_s
    assign_attributes(attributes.slice(:description, :amount, :category_id, :notes, :due_date, :commits_plan_funds))
    self.source_selection = attributes[:source_selection]
    if transaction_type == "transfer"
      self.destination_selection = attributes[:destination_selection]
      self.category_id = nil
    else
      self.commits_plan_funds = false
    end
  end

  def actual_payment_date
    financial_entry&.entry_date
  end

  def pending?
    execution_status == "pending"
  end

  def skipped?
    execution_status == SKIPPED_EXECUTION_STATUS
  end

  def skip
    with_lock do
      pending? && update(execution_status: SKIPPED_EXECUTION_STATUS)
    end
  end

  def undo_skip
    with_lock do
      if !skipped? || financial_entry.present?
        errors.add(:base, "Only skipped planned transactions without an actual entry can be restored")
        next false
      end

      if plan&.lifecycle_status.in?(%w[closed cancelled])
        errors.add(:base, "Skipped transactions cannot be restored in a closed or cancelled plan")
        next false
      end

      update(execution_status: "pending")
    end
  end

  def reduces_plan_balance?
    !execution_status.in?(DISMISSED_EXECUTION_STATUSES) && (budget_consuming? || commits_plan_funds?)
  end

  def payment_timing
    return if due_date.blank? || actual_payment_date.blank?
    return :early if actual_payment_date < due_date
    return :late if actual_payment_date > due_date

    :on_time
  end

  def route_description
    "#{route_source_label} → #{route_destination_label}"
  end

  def route_complete?
    !route_source_label.start_with?("Missing") && !route_destination_label.start_with?("Missing")
  end

  def destination_accounts(accounts:)
    case kind
    when "transfer"
      accounts.select(&:asset?)
    when "liability_payment"
      accounts.select(&:liability?)
    else
      []
    end
  end

  def route_source_label
    return financial_account.name if financial_account
    return financial_liability.name if kind == "liability_charge" && financial_liability

    "Missing source"
  end

  def route_destination_label
    case kind
    when "transfer"
      counterparty_financial_account&.name || "Missing destination"
    when "liability_payment"
      financial_liability&.name || "Missing destination"
    else
      "Expense"
    end
  end

  private

  def template_route_is_usable
    unless transaction_type.in?(%w[expense transfer])
      errors.add(:base, "Choose a transaction type")
      return
    end

    if transaction_type == "transfer"
      errors.add(:base, "Choose an active asset as the origin account") unless usable_template_account?(financial_account)
      unless usable_template_account?(counterparty_financial_account || financial_liability)
        errors.add(:base, "Choose an active destination account")
      end
    elsif !usable_template_account?(financial_account || financial_liability)
      errors.add(:base, "Choose an active source account")
    end
  end

  def category_belongs_to_account
    if category_id && category&.account_id != account_id
      errors.add(:category, "must belong to the current account")
    end
  end

  def usable_template_account?(financial_account)
    financial_account&.status == "active" && financial_account.account_id == account_id
  end

  def append_to_plan
    return if income_event_id.blank? || position.present?

    self.position = self.class.where(income_event_id: income_event_id).maximum(:position).to_i + 1
  end

  def plan_accepts_expectation_changes
    changed_expectation = new_record? || (changes.keys & %w[description amount kind planned_for due_date importance category_id financial_account_id counterparty_financial_account_id financial_liability_id income_event_id position commits_plan_funds]).any?
    return unless changed_expectation && plan&.lifecycle_status.in?(%w[closed cancelled])

    errors.add(:plan, "must be active before changing planned transactions")
  end
end
