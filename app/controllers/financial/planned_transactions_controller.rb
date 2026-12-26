class Financial::PlannedTransactionsController < ApplicationController
  before_action :set_plan, only: [ :index, :new, :create, :edit, :update, :destroy ]
  before_action :set_planned_transaction, only: [ :edit, :update, :destroy, :apply, :move, :skip, :undo_skip ]
  before_action :set_editor_order, only: [ :new, :create, :edit, :update ]

  def index
    if @plan
      @planned_transactions = @plan.planned_transactions.by_position
      return
    end

    @unassigned_only = params[:filter] == "unassigned"
    transactions = Financial::PlannedTransaction.for_account(Current.account).includes(:plan)
    transactions = transactions.unassigned if @unassigned_only
    @planned_transactions = transactions.order(:planned_for, :created_at, :id).to_a
    skipped_unassigned = @planned_transactions.select { |transaction| transaction.skipped? && transaction.income_event_id.nil? }
    ActiveRecord::Associations::Preloader.new(records: skipped_unassigned, associations: :financial_entry).call
    @plans = Financial::Plan.for_account(Current.account).where(lifecycle_status: %w[draft active]).chronological
  end

  def new
    unless @plan.accepts_planned_transactions?
      return redirect_to finance_plan_path(@plan, order: @editor_order), alert: "This plan no longer accepts planned transactions"
    end

    return render_template_picker if params[:from] == "template"

    @transaction = @plan.planned_transactions.build(account: Current.account, due_date: @plan.planned_for)
    if params[:template_id].present?
      @template = find_template
      @transaction = @template.defaults
      @transaction.due_date = @plan.planned_for
      @transaction.require_template_route = true
      @transaction.valid?
      @confirmation_key = SecureRandom.uuid
    end
    load_form_options
  end

  def create
    return create_from_template if params[:template_id].present?

    @transaction = @plan.planned_transactions.new(planned_transaction_params.merge(account: Current.account, status: "pending_to_pay"))
    if @transaction.save
      redirect_to editor_plan_path(anchor: "plan-templates"), status: :see_other, notice: "Planned transaction added"
    elsif focused_editor?
      @transaction.transaction_type = params.dig(:planned_transaction, :transaction_type).presence
      load_form_options
      render :new, status: :unprocessable_entity
    else
      redirect_to finance_plan_path(@plan), alert: @transaction.errors.full_messages.to_sentence
    end
  end

  def edit
    if @plan.accepts_planned_transactions? && (@planned_transaction.pending? || @planned_transaction.financial_entry.present?)
      load_form_options
    else
      redirect_to finance_plan_path(@plan, order: @editor_order), alert: "This transaction is no longer editable"
    end
  end

  def update
    attributes = editable_planned_transaction_params
    message = "Only pending transactions or applied plan commitments can be edited"
    if attributes && @planned_transaction.update(attributes)
      redirect_to editor_plan_path(anchor: helpers.dom_id(@planned_transaction, :edit)), status: :see_other, notice: "Planned transaction updated"
    elsif focused_editor? && attributes
      load_form_options
      render :edit, status: :unprocessable_entity
    else
      redirect_to finance_plan_path(@planned_transaction.plan), alert: @planned_transaction.errors.full_messages.to_sentence.presence || message
    end
  end

  def destroy
    plan = @planned_transaction.plan
    if @planned_transaction.execution_status == "pending" && @planned_transaction.destroy
      redirect_to finance_plan_path(plan), status: :see_other, notice: "Planned transaction removed"
    else
      redirect_to finance_plan_path(plan), alert: "Only pending transactions can be removed"
    end
  end

  def apply
    result = Financial::PlannedTransactions::ApplyService.call(
      planned_transaction: @planned_transaction,
      amount: apply_params[:amount],
      interest_amount: apply_params[:interest_amount],
      entry_date: apply_params[:entry_date],
      description: apply_params[:description],
      category: scoped_category(apply_params[:category_id]),
      financial_account: scoped_asset(apply_params[:financial_account_id]),
      counterparty_financial_account: scoped_asset(apply_params[:counterparty_financial_account_id]),
      financial_liability: scoped_liability(apply_params[:financial_liability_id])
    )
    redirect_back fallback_location: finance_planned_transactions_path,
      notice: ("Transaction applied" if result.success?),
      alert: (result.error_message unless result.success?)
  end

  def move
    target = Financial::Plan.for_account(Current.account).find_by(id: params[:target_plan_id]) if params[:target_plan_id].present?
    result = Financial::PlannedTransactions::MoveService.call(planned_transaction: @planned_transaction, target_plan: target)
    redirect_back fallback_location: finance_planned_transactions_path,
      notice: ("Transaction moved" if result.success?),
      alert: (result.error_message unless result.success?)
  end

  def skip
    if @planned_transaction.skip
      if params[:return_to] == "dashboard"
        flash[:dashboard_skipped_transaction_id] = @planned_transaction.id
        return redirect_to root_path, status: :see_other
      end

      redirect_back fallback_location: root_path, notice: "Planned transaction dismissed"
    else
      redirect_back fallback_location: root_path, alert: "Only pending planned transactions can be dismissed"
    end
  end

  def undo_skip
    restored = @planned_transaction.undo_skip
    plan = @planned_transaction.plan
    redirect_back fallback_location: plan ? finance_plan_path(plan) : finance_planned_transactions_path,
      allow_other_host: false, status: :see_other,
      notice: ("Planned transaction restored to pending" if restored),
      alert: (@planned_transaction.errors.full_messages.to_sentence unless restored)
  end

  private

  def load_form_options
    @routing_accounts = Financial::Account.for_account(Current.account).active.order(:name, :id).to_a
    @account_options = @routing_accounts.map do |account|
      [ "#{account.account_group.humanize} · #{account.name}", "#{account.account_group}:#{account.id}" ]
    end
    @categories = Category.for_account(Current.account).order(:name)
  end

  def create_from_template
    @template = find_template
    @confirmation_key = params[:template_confirmation_key].to_s
    fields = params.expect(planned_transaction: [
      :description, :amount, :transaction_type, :category_id, :notes, :due_date,
      :source_selection, :destination_selection, :commits_plan_funds
    ])
    @plan.add_from_template!(template: @template, confirmation_key: @confirmation_key, fields: fields)
    redirect_to finance_plan_path(@plan, order: @editor_order, anchor: "plan-templates"), status: :see_other, notice: "Planned transaction added"
  rescue ActiveRecord::RecordInvalid => error
    @transaction = error.record
    load_form_options
    render :new, status: :unprocessable_entity
  end

  def render_template_picker
    @template_query = params[:q].to_s.strip.first(120)
    @templates = Financial::PlannedTransaction::Template.for_account(Current.account).by_description
      .includes(:account, :category, *Financial::PlannedTransaction::Template::ROUTE_ASSOCIATIONS)
    if @template_query.present?
      @templates = @templates.where("description ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@template_query)}%")
    end
    @used_template_ids = @plan.planned_transactions.where.not(planned_transaction_template_id: nil)
      .distinct.pluck(:planned_transaction_template_id).to_set
    render :templates
  end

  def set_editor_order
    @editor_order = params[:order].presence_in(%w[custom due_date])
  end

  def focused_editor?
    params[:editor] == "1"
  end

  def editor_plan_path(anchor:)
    finance_plan_path(@plan, order: @editor_order, anchor: (anchor if focused_editor?))
  end

  def find_template
    Financial::PlannedTransaction::Template.for_account(Current.account).find(params[:template_id])
  end

  def set_plan
    @plan = Financial::Plan.for_account(Current.account).find(params[:plan_id]) if params[:plan_id]
  end

  def set_planned_transaction
    scope = @plan ? @plan.planned_transactions : Financial::PlannedTransaction.for_account(Current.account)
    @planned_transaction = scope.find(params[:id])
  end

  def planned_transaction_params
    permitted = params.expect(planned_transaction: [
      :description, :amount, :kind, :planned_for, :due_date, :importance, :category_id,
      :financial_account_id, :counterparty_financial_account_id, :financial_liability_id,
      :transaction_type, :source_selection, :destination_selection, :commits_plan_funds, :notes
    ])
    transaction_type = permitted.delete(:transaction_type)
    return permitted if transaction_type.blank?

    permitted[:kind] = nil
    permitted[:destination_selection] = nil unless transaction_type == "transfer"
    permitted
  end

  def editable_planned_transaction_params
    return planned_transaction_params if @planned_transaction.execution_status == "pending"

    return unless @planned_transaction.execution_status == "applied"

    params.require(:planned_transaction).permit(:source_selection, :destination_selection, :commits_plan_funds)
  end

  def apply_params
    params.fetch(:planned_transaction, {}).permit(:amount, :interest_amount, :entry_date, :description, :category_id, :financial_account_id, :counterparty_financial_account_id, :financial_liability_id)
  end

  def scoped_category(id)
    Category.for_account(Current.account).find_by(id: id) if id.present?
  end

  def scoped_asset(id)
    Financial::Asset.for_account(Current.account).find_by(id: id) if id.present?
  end

  def scoped_liability(id)
    Financial::Liability.for_account(Current.account).find_by(id: id) if id.present?
  end
end
