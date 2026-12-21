class Financial::PlansController < ApplicationController
  before_action :set_plan, only: [ :show, :edit, :update, :destroy, :close ]
  before_action :load_form_collections, only: [ :new, :create, :edit, :update ]
  before_action :load_plan_collections, only: :show

  def index
    @budget_period = BudgetPeriod.for_account(Current.account).find_by(id: params[:budget_period_id])
    @month = params[:month].to_s if params[:month].to_s.match?(/\A\d{4}-(0[1-9]|1[0-2])\z/)
    @status = params[:status].to_s if params[:status].to_s.in?(Financial::Plan::LIFECYCLE_STATUSES)
    @plans = Financial::Plan.for_account(Current.account)
    @filtered_plans = @plans
    @filtered_plans = @filtered_plans.where(budget_period: @budget_period) if @budget_period
    @filtered_plans = @filtered_plans.where(expected_date: Date.strptime(@month, "%Y-%m").all_month) if @month
    @filtered_plans = @filtered_plans.where(lifecycle_status: @status) if @status
    @filtered_plans = @filtered_plans.chronological.reverse_order
    @overview = Financial::Plans::Overview.for(@filtered_plans, global_plans: @plans)
  end

  def show
    @order = params[:order].to_s.in?(%w[custom due_date]) ? params[:order].to_sym : @plan.default_transaction_order
    projection = Financial::Plan::Projection.for(@plan, order: @order)
    transactions = projection.transactions
    applied_transactions = transactions.reject { |transaction| transaction.execution_status == "pending" }
    ActiveRecord::Associations::Preloader.new(records: applied_transactions, associations: :financial_entry).call if applied_transactions.any?
    @workspace = {
      plan: @plan,
      order: @order,
      projection: projection,
      actuals: Financial::Plan::Actuals.for(@plan),
      funding_sources: @plan.funding_sources.includes(:financial_loan, :receipt_entry, :expected_destination_asset, :expected_destination_liability).order(:expected_date, :id),
      planned_transactions: transactions,
      actual_entries: @plan.financial_entries.includes(:category).by_date,
      other_plans: @other_plans
    }
    if turbo_frame_request_id == "plan-editor"
      render turbo_stream: [
        turbo_stream.update("plan-workspace", partial: "financial/plans/workspace", locals: @workspace, method: :morph),
        turbo_stream.update("flash-container", partial: "shared/flash"),
        turbo_stream.update("plan-editor", "")
      ]
    end
  end

  def new
    budget_period = BudgetPeriod.for_account(Current.account).find_by(id: params[:budget_period_id])
    @plan = Financial::Plan.new(planned_for: Date.current, lifecycle_status: "draft", budget_period: budget_period)
    @funding_source = Financial::Plan::FundingSource.new(expected_date: Date.current, kind: "income")
  end

  def create
    @plan = Financial::Plan.new(plan_params.merge(account: Current.account, expected_amount: initial_funding_params[:expected_amount], status: "pending", income_type: "regular"))
    @funding_source = @plan.funding_sources.new(initial_funding_params.merge(account: Current.account))

    if save_plan_with_initial_funding
      redirect_to finance_plan_path(@plan), notice: "Plan created"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @plan.update(plan_params)
      redirect_to finance_plan_path(@plan), notice: "Plan updated"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @plan.destroy
      redirect_to finance_plans_path, status: :see_other, notice: "Draft plan deleted"
    else
      redirect_to finance_plan_path(@plan), alert: @plan.errors.full_messages.to_sentence
    end
  end

  def close
    result = Financial::Plans::CloseService.call(plan: @plan)
    redirect_to finance_plan_path(@plan),
      notice: ("Plan closed" if result.success?),
      alert: (result.error_message unless result.success?)
  end

  private

  def set_plan
    @plan = Financial::Plan.for_account(Current.account).find(params[:id])
  end

  def plan_params
    permitted = params.expect(financial_plan: [ :name, :planned_for, :budget_period_id, :lifecycle_status ])
    if action_name == "update" && permitted[:lifecycle_status].present? && !permitted[:lifecycle_status].in?(%w[draft active])
      permitted.delete(:lifecycle_status)
    end
    permitted
  end

  def initial_funding_params
    params.expect(financial_funding_source: [
      :description,
      :expected_amount,
      :expected_date,
      :kind,
      :expected_destination_asset_id,
      :expected_destination_liability_id
    ])
  end

  def save_plan_with_initial_funding
    ActiveRecord::Base.transaction do
      @plan.save!
      @funding_source.financial_plan = @plan
      @funding_source.save!
    end
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  def load_form_collections
    @budget_periods = BudgetPeriod.for_account(Current.account).order(start_date: :desc)
    @assets = Financial::Asset.for_account(Current.account).active.order(:name)
    @liabilities = Financial::Liability.for_account(Current.account).active.order(:name)
  end

  def load_plan_collections
    @other_plans = Financial::Plan.for_account(Current.account).where(lifecycle_status: %w[draft active]).where.not(id: @plan.id).chronological
  end
end
