class Finance::Reconciliations::RowsController < Finance::ReconciliationsController
  before_action :load_row

  def edit
    load_options
  end

  def update
    form = params.expect(reconciliation: [
      :revision, :action, :entry_id,
      bank: %i[date description amount direction kind reference],
      changes: Financial::ReconciliationDraft::ENTRY_FIELDS.map(&:to_sym)
    ])
    proposal = { "action" => form.fetch(:action) }
    if proposal["action"] != "create"
      entry = Financial::Entry.for_account(Current.account).find(form[:entry_id])
      proposal.merge!("entry_id" => entry.id, "entry_version" => entry.updated_at.utc.iso8601(6))
    end
    if proposal["action"] != "link"
      proposal["changes"] = form.fetch(:changes).to_h.reject { |_, value| value.blank? }
        .transform_values { |value| value == "__clear__" ? nil : value }
    end
    @draft.revise!(@row, owner: @owner, revision: form[:revision], bank: form.fetch(:bank).to_h, proposal: proposal)
    redirect_to finance_reconciliation_path(@draft, anchor: ActionView::RecordIdentifier.dom_id(@row)), status: :see_other
  rescue ArgumentError, KeyError
    @review_error = t("reconciliation.invalid")
    load_options
    render :edit, status: :unprocessable_entity
  end

  private

  def load_row
    @row = @draft.rows.find(params[:id])
    raise ActiveRecord::RecordNotFound unless @row.status == "pending"
  end

  def load_options
    @route_options = Financial::ReconciliationDraft::ROUTES.transform_values do |model|
      model.for_account(Current.account).order(:name).pluck(:name, :id)
    end
  end
end
