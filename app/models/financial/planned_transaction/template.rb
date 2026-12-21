class Financial::PlannedTransaction::Template < ApplicationRecord
  self.table_name = "financial_planned_transaction_templates"

  DEFAULT_FIELDS = %w[description amount kind category_id financial_account_id counterparty_financial_account_id financial_liability_id notes commits_plan_funds].freeze
  ROUTE_ASSOCIATIONS = %i[financial_account counterparty_financial_account financial_liability].freeze

  belongs_to :account, class_name: "::Account"
  belongs_to :category, optional: true
  belongs_to :financial_account, class_name: "Financial::Asset", optional: true
  belongs_to :counterparty_financial_account, class_name: "Financial::Asset", optional: true
  belongs_to :financial_liability, class_name: "Financial::Liability", optional: true

  scope :for_account, ->(account) { where(account: account) }
  scope :by_description, -> { order(Arel.sql("LOWER(description)"), :id) }

  before_validation :copy_valid_defaults

  def self.from_transaction(transaction)
    new(transaction.slice(*DEFAULT_FIELDS).merge(account: transaction.account))
  end

  def defaults
    transaction = build_defaults
    ROUTE_ASSOCIATIONS.each do |association|
      financial_account = public_send(association)
      transaction.public_send("#{association}=", nil) unless financial_account&.status == "active" && financial_account.account_id == account_id
    end
    transaction.category = nil unless category&.account_id == account_id
    transaction
  end

  def save_defaults(transaction)
    @submitted_defaults = transaction
    save
  ensure
    @submitted_defaults = nil
  end

  def route_description
    defaults.route_description
  end

  private

  def build_defaults
    Financial::PlannedTransaction.new(slice(*DEFAULT_FIELDS).merge(account: account, status: "pending_to_pay")).tap do |transaction|
      ROUTE_ASSOCIATIONS.each { |association| transaction.public_send("#{association}=", public_send(association)) }
      transaction.category = category
    end
  end

  def copy_valid_defaults
    transaction = @submitted_defaults || build_defaults
    transaction.require_template_route = true
    if transaction.account != account
      errors.add(:account, "must match the transaction account")
    elsif transaction.valid?
      assign_attributes(transaction.slice(*DEFAULT_FIELDS))
    else
      errors.merge!(transaction.errors)
    end
  end
end
