class Financial::Plans::FundingSourcesController < ApplicationController
  before_action :set_plan
  before_action :set_funding_source, only: %i[edit update destroy receive]

  def new
    return redirect_to finance_plan_path(@plan), alert: "This plan no longer accepts funding sources" unless @plan.accepts_planned_transactions?

    @funding_source = @plan.funding_sources.build(expected_date: @plan.planned_for, kind: "income")
    render_editor
  end

  def edit
    if @plan.accepts_planned_transactions? && @funding_source.receipt_entry.nil? && @funding_source.kind != "borrowed"
      render_editor
    else
      redirect_to finance_plan_path(@plan), alert: "This funding source is no longer editable"
    end
  end

  def create
    @funding_source = @plan.funding_sources.new(funding_source_params.merge(account: Current.account))
    save_expectation(notice: "Funding source added", anchor: "add-funding-source")
  end

  def update
    @funding_source.assign_attributes(funding_source_params)
    save_expectation(notice: "Funding source updated", anchor: helpers.dom_id(@funding_source, :edit))
  end

  def destroy
    if @funding_source.destroy
      redirect_to finance_plan_path(@plan), notice: "Funding source removed"
    else
      redirect_to finance_plan_path(@plan), alert: @funding_source.errors.full_messages.to_sentence
    end
  end

  def receive
    result = Financial::Plan::FundingSource::Receive.call(
      funding_source: @funding_source,
      amount: params.dig(:funding_source, :amount),
      entry_date: params.dig(:funding_source, :entry_date),
      description: params.dig(:funding_source, :description)
    )
    if result.success?
      redirect_back fallback_location: finance_plan_path(@plan), notice: "Funding received"
    else
      redirect_back fallback_location: finance_plan_path(@plan), alert: result.error_message
    end
  end

  private

  def save_expectation(notice:, anchor:)
    if @funding_source.save
      redirect_to finance_plan_path(@plan, order: params[:order].presence_in(%w[custom due_date]), anchor: (anchor if params[:editor] == "1")), status: :see_other, notice: notice
    elsif params[:editor] == "1"
      render_editor(status: :unprocessable_entity)
    else
      redirect_to finance_plan_path(@plan), alert: @funding_source.errors.full_messages.to_sentence
    end
  end

  def render_editor(status: :ok)
    @assets = Financial::Asset.for_account(Current.account).active.order(:name)
    @liabilities = Financial::Liability.for_account(Current.account).active.order(:name)
    render :form, status: status
  end

  def set_plan
    @plan = Financial::Plan.for_account(Current.account).find(params[:plan_id])
  end

  def set_funding_source
    @funding_source = @plan.funding_sources.find(params[:id])
  end

  def funding_source_params
    params.expect(funding_source: [
      :description,
      :expected_amount,
      :expected_date,
      :kind,
      :resolution,
      :expected_destination_asset_id,
      :expected_destination_liability_id
    ])
  end
end
