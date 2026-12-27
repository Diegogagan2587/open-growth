class Finance::Reconciliations::RejectionsController < Finance::ReconciliationsController
  def create
    row = @draft.rows.find(params[:row_id])
    @draft.reject!(row, owner: @owner, revision: params[:revision])
    redirect_to finance_reconciliation_path(@draft, anchor: ActionView::RecordIdentifier.dom_id(row)), status: :see_other
  end
end
