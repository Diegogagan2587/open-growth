class Financial::LoansController < ApplicationController
  before_action :set_loan, only: [ :show, :edit, :update, :destroy, :activate, :status, :undo_disbursement ]
  before_action :load_collections, only: [ :new, :create, :edit, :update, :show ]

  def index
    @status = params[:status].to_s if params[:status].to_s.in?(Financial::Loan::LIFECYCLE_STATUSES)
    @sort = params[:sort].to_s.in?(%w[newest oldest amount_desc amount_asc name]) ? params[:sort].to_s : "newest"
    @loans = Financial::Loan.for_account(Current.account)
    @loans = @loans
      .left_joins(:installments)
      .select(
        "financial_loans.*",
        "COUNT(financial_loan_installments.id) AS installments_count",
        "COUNT(CASE WHEN financial_loan_installments.resolution = 'paid' THEN 1 END) AS paid_installments_count"
      )
      .group("financial_loans.id")
      .includes(:liability, :installments)
    @loans = filter_loans(@loans).order(loan_order)
  end

  def show
    installments = @loan.installments.includes(:planned_transaction, :payment_entry)
    installments = installments.includes(:interest_entry) if installments.where.not(interest_entry_id: nil).exists?
    @installments = installments.order(:installment_number)
    @entries = @loan.entries.by_date
    @first_payment_date = @loan.first_payment_date || @loan.installments.minimum(:due_date)
    @eligible_expenses = @loan.eligible_activation_expenses if @loan.simulated?
  end

  def new
    @loan = Financial::Loan.new(lifecycle_status: "simulated", payment_frequency: "monthly")
    @loan.interest_category = @categories.find { |category| category.name == "Commissions and Interest" }
  end

  def create
    @loan = Financial::Loan.new(account: Current.account, lifecycle_status: "simulated")
    if assign_loan_attributes(@loan) && @loan.save
      redirect_to finance_loan_path(@loan), notice: "Loan simulation created"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    assigned = assign_loan_attributes(@loan)
    repayment_changed = assigned && repayment_attributes_changed?
    if assigned && @loan.save
      notice = repayment_changed && @loan.installments.exists? ? "Loan updated. Regenerate the schedule to apply the new repayment terms." : "Loan updated"
      redirect_to finance_loan_path(@loan), notice: notice
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    return redirect_to(finance_loan_path(@loan), alert: "Undo the disbursement and installment payments before deleting the loan") if @loan.entries.exists?
    return redirect_to(finance_loan_path(@loan), alert: "Undo each paid installment before deleting the loan") if @loan.installments.where("resolution = 'paid' OR payment_entry_id IS NOT NULL OR interest_entry_id IS NOT NULL").exists?
    return redirect_to(finance_loan_path(@loan), alert: "Delete each planned installment before deleting the loan") if @loan.installments.where.not(planned_transaction_id: nil).exists?

    ActiveRecord::Base.transaction do
      @loan.funding_sources.each(&:destroy!)
      @loan.installments.each(&:destroy!)
      @loan.reload.destroy!
    end
    redirect_to finance_loans_path, status: :see_other, notice: "Loan deleted"
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => error
    redirect_to finance_loan_path(@loan), alert: error.message
  end

  def activate
    result = case params[:activation_kind]
    when "existing_expense"
      expense = Financial::Entry.for_account(Current.account).find(params[:expense_id])
      Financial::Loan::BillActivation.create(loan: @loan, expense: expense)
    when "new_expense"
      category = Category.for_account(Current.account).find(params[:category_id])
      Financial::Loan::BillActivation.create(loan: @loan, category: category, description: params[:description], entry_date: params[:entry_date])
    else
      plan = Financial::Plan.for_account(Current.account).find(params[:plan_id]) if params[:plan_id].present?
      Financial::Loans::ActivateService.call(loan: @loan, plan: plan, entry_date: params[:entry_date].presence)
    end
    redirect_to finance_loan_path(@loan), notice: ("Loan activated" if result.success?), alert: (result.error_message unless result.success?)
  end

  def status
    target = params.expect(:lifecycle_status)
    unless (@loan.lifecycle_status == "active" && target == "paid") || (@loan.lifecycle_status == "paid" && target == "active")
      return redirect_to finance_loan_path(@loan), alert: "This loan status cannot be changed"
    end

    if @loan.update(lifecycle_status: target)
      redirect_to finance_loan_path(@loan), notice: target == "paid" ? "Loan marked as paid" : "Loan reopened"
    else
      redirect_to finance_loan_path(@loan), alert: @loan.errors.full_messages.to_sentence
    end
  end

  def undo_disbursement
    direct_expense = @loan.activation_expense_entry.present?
    if @loan.undo_disbursement
      redirect_to finance_loan_path(@loan), notice: (direct_expense ? "Loan activation undone; bill expense retained" : "Loan disbursement undone")
    else
      redirect_to finance_loan_path(@loan), alert: @loan.errors.full_messages.to_sentence
    end
  end

  private

  def filter_loans(loans)
    case @status
    when "paid"
      loans.where(lifecycle_status: %w[active paid]).having(<<~SQL.squish)
        financial_loans.lifecycle_status = 'paid' OR
        (COUNT(financial_loan_installments.id) > 0 AND
        COUNT(CASE WHEN financial_loan_installments.resolution = 'paid' THEN 1 END) = COUNT(financial_loan_installments.id))
      SQL
    when "active"
      loans.where(lifecycle_status: "active").having(<<~SQL.squish)
        COUNT(financial_loan_installments.id) = 0 OR
        COUNT(CASE WHEN financial_loan_installments.resolution = 'paid' THEN 1 END) < COUNT(financial_loan_installments.id)
      SQL
    when nil then loans
    else loans.where(lifecycle_status: @status)
    end
  end

  def loan_order
    case @sort
    when "oldest" then { created_at: :asc }
    when "amount_desc" then { principal_amount: :desc, created_at: :desc }
    when "amount_asc" then { principal_amount: :asc, created_at: :desc }
    when "name" then { name: :asc }
    else { created_at: :desc }
    end
  end

  def set_loan
    @loan = Financial::Loan.for_account(Current.account).find(params[:id])
  end

  def loan_params
    params.expect(financial_loan: [
      :name, :lender_name, :principal_amount, :interest_rate, :number_of_payments,
      :payment_frequency, :payment_amount, :different_payment_amount, :different_payment_position, :repayment_basis,
      :disbursement_fee_amount, :interest_category_id, :liability_id, :destination_asset_id,
      :destination_liability_id, :first_payment_date, :notes
    ])
  end

  def assign_loan_attributes(loan)
    attributes = loan_params
    term_keys = %w[repayment_basis interest_rate number_of_payments payment_frequency payment_amount different_payment_amount different_payment_position first_payment_date]
    loan.assign_attributes(attributes.except(*term_keys))
    loan.first_payment_date = attributes[:first_payment_date] if attributes.key?(:first_payment_date)

    explicit_basis = attributes.key?(:repayment_basis)
    basis = attributes[:repayment_basis].presence
    basis ||= "payment_amounts" if !explicit_basis && attributes[:payment_amount].present?
    basis ||= "annual_rate" if !explicit_basis && attributes[:interest_rate].present?
    return true if basis.blank? && (attributes.keys & term_keys).empty?

    if !explicit_basis && (attributes[:number_of_payments].blank? || attributes[:payment_frequency].blank?)
      loan.assign_attributes(attributes.slice(*term_keys).except("repayment_basis"))
      return true
    end

    if basis.blank?
      loan.assign_attributes(repayment_basis: nil, interest_rate: nil, number_of_payments: nil, payment_frequency: nil, payment_amount: nil, different_payment_amount: nil, different_payment_position: "final")
      return true
    end

    terms = Financial::Loans::RepaymentTerms.new(
      principal: loan.principal_amount,
      number_of_payments: attributes[:number_of_payments],
      payment_frequency: attributes[:payment_frequency],
      repayment_basis: basis,
      annual_rate: attributes[:interest_rate],
      regular_payment: attributes[:payment_amount],
      different_payment_amount: attributes[:different_payment_amount],
      different_payment_position: attributes[:different_payment_position]
    )
    loan.configure_repayment(terms)
    true
  rescue ArgumentError => error
    loan.errors.add(:base, error.message)
    false
  end

  def repayment_attributes_changed?
    (@loan.changes.keys & %w[principal_amount repayment_basis interest_rate number_of_payments payment_frequency payment_amount different_payment_amount different_payment_position first_payment_date]).any?
  end

  def load_collections
    @liabilities = Financial::Liability.for_account(Current.account).active.order(:name)
    @assets = Financial::Asset.for_account(Current.account).active.order(:name)
    @categories = Category.for_account(Current.account).order(:name)
    @plans = Financial::Plan.for_account(Current.account).where(lifecycle_status: %w[draft active]).chronological
  end
end
