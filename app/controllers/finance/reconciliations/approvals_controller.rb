class Finance::Reconciliations::ApprovalsController < Finance::ReconciliationsController
  def create
    row = @draft.rows.find(params[:row_id])
    owner_id, draft_id, row_id, version = review_verifier.verified(params[:review].to_s, purpose: :approval)
    if [ owner_id, draft_id, row_id ] != [ @owner.id, @draft.id, row.id ]
      raise Financial::ReconciliationDraft::Conflict, "Review this row again before approving."
    end

    @draft.approve!(row, owner: @owner, review: version, mxn_confirmed: params[:confirm_mxn] == "1",
      distinct: params[:confirm_distinct] == "1")
    redirect_to finance_reconciliation_path(@draft, anchor: ActionView::RecordIdentifier.dom_id(row)), status: :see_other
  rescue ActiveRecord::RecordInvalid
    raise Financial::ReconciliationDraft::Conflict, "The ledger entry could not be saved. Review this row again."
  end
end
