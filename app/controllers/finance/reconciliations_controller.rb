class Finance::ReconciliationsController < ApplicationController
  before_action :require_owner
  before_action :load_draft, except: :index

  rescue_from Financial::ReconciliationDraft::Conflict do |error|
    @review_error = error.message
    load_review
    render "finance/reconciliations/show", status: :conflict
  end

  def index
    @drafts = Financial::ReconciliationDraft.for_account(Current.account).includes(:instrument).order(id: :desc)
  end

  def show
    load_review
  end

  private

  def require_owner
    @owner = Current.user.account_memberships.owners.find_by(account: Current.account)
    head :forbidden unless @owner
  end

  def load_draft
    @draft = Financial::ReconciliationDraft.for_account(Current.account).find(params[:reconciliation_id] || params[:id])
  end

  def load_review
    @account_names = Financial::Account.for_account(Current.account).pluck(:id, :name).to_h
    @category_names = Category.for_account(Current.account).pluck(:id, :name).to_h
    @currency_confirmed = @draft.currency_confirmed?
    @row_reviews = @draft.rows.map { |row| [ row, @draft.review(row) ] }
  end

  def review_verifier
    Rails.application.message_verifier(:reconciliation_review)
  end

  def review_token(row, version)
    review_verifier.generate([ @owner.id, @draft.id, row.id, version ], purpose: :approval, expires_in: 1.hour)
  end
  helper_method :review_token
end
