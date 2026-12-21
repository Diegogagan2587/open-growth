class Financial::PlannedTransactionTemplatesController < ApplicationController
  before_action :set_template, only: %i[edit update destroy]
  before_action :set_return_plan
  before_action :load_template_form_options, only: %i[new edit create update]

  def index
    @templates = templates.by_description.includes(:account, :category, *Financial::PlannedTransaction::Template::ROUTE_ASSOCIATIONS)
  end

  def new
    @template = if params[:source_transaction_id].present?
      source = Financial::PlannedTransaction.for_account(Current.account).find(params[:source_transaction_id])
      Financial::PlannedTransaction::Template.from_transaction(source)
    else
      templates.new
    end
    @transaction = @template.defaults
    render :form
  end

  def edit
    @transaction = @template.defaults
    @transaction.require_template_route = true
    @transaction.valid?
    render :form
  end

  def create
    @template = templates.new
    save_template
  end

  def update
    save_template
  end

  def destroy
    @template.destroy!
    redirect_to finance_planned_transaction_templates_path(plan_id: @return_plan&.id, order: params[:order].presence_in(%w[custom due_date])), status: :see_other, notice: "Template removed"
  end

  private

  def load_template_form_options
    @account_options = Financial::Account.for_account(Current.account).active.order(:name, :id).map do |account|
      [ "#{account.account_group.humanize} · #{account.name}", "#{account.account_group}:#{account.id}" ]
    end
    @categories = Category.for_account(Current.account).order(:name)
  end

  def save_template
    attributes = params.expect(planned_transaction: [
      :description, :amount, :transaction_type, :category_id, :notes,
      :source_selection, :destination_selection, :commits_plan_funds
    ])
    @transaction = Financial::PlannedTransaction.new(account: Current.account, status: "pending_to_pay")
    @transaction.assign_template_fields(attributes)
    if @template.save_defaults(@transaction)
      anchor = "plan-templates" if @return_plan&.accepts_planned_transactions?
      location = @return_plan ? finance_plan_path(@return_plan, order: params[:order].presence_in(%w[custom due_date]), anchor: anchor) : finance_planned_transaction_templates_path
      redirect_to location, status: :see_other, notice: "Template saved"
    else
      render :form, status: :unprocessable_entity
    end
  end

  def templates
    Financial::PlannedTransaction::Template.for_account(Current.account)
  end

  def set_template
    @template = templates.find(params[:id])
  end

  def set_return_plan
    @return_plan = Financial::Plan.for_account(Current.account).find(params[:plan_id]) if params[:plan_id].present?
  end
end
