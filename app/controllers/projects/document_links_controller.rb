class Projects::DocumentLinksController < ApplicationController
  before_action :set_project

  def new
    @document_options = account_documents.where.not(id: @project.project_docs.select(:doc_id)).order(:title).pluck(:title, :id)
  end

  def create
    doc = account_documents.find_by(id: params.permit(:doc_id)[:doc_id])
    unless doc
      return redirect_to new_project_document_link_path(@project), status: :see_other, alert: t("projects.document_links.unavailable")
    end

    @project.project_docs.find_or_create_by!(doc: doc)
    redirect_to project_path(@project), status: :see_other, notice: t("projects.document_links.linked")
  end

  private

  def set_project
    @project = Projects::Project.for_account(Current.account).find(params[:project_id])
  end

  def account_documents
    Projects::Doc.for_account(Current.account)
  end
end
