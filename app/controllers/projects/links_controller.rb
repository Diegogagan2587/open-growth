module Projects
  class LinksController < ApplicationController
    before_action :set_project, if: -> { params[:project_id].present? }
    before_action :set_link, only: [ :show, :edit, :update, :destroy ]
    before_action :ensure_link_access, only: [ :show, :edit, :update, :destroy ]

    def index
      @links = if @project
        @project.links.order(created_at: :desc)
      else
        Link.for_account(Current.account).order(created_at: :desc)
      end
    end

    def show
    end

    def new
      @link = Link.new
      set_document_return(params)
    end

    def create
      set_document_return(params.require(:link))

      @link = Link.new(link_params)
      @link.account = Current.account

      if @link.save
        # Associate with project if provided
        if @project
          @project.links << @link unless @project.links.include?(@link)
        end

        if @return_to_doc
          @return_to_doc.links << @link
          redirect_to @return_to_doc_path, notice: t("links.flash.created"), status: :see_other
        elsif @project
          redirect_to project_link_path(@project, @link), notice: t("links.flash.created")
        else
          redirect_to link_path(@link), notice: t("links.flash.created")
        end
      else
        flash.now[:alert] = @link.errors.full_messages.to_sentence
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @link.update(link_params)
        respond_to do |format|
          if @project
            format.html { redirect_to project_link_path(@project, @link), notice: t("links.flash.updated") }
          else
            format.html { redirect_to link_path(@link), notice: t("links.flash.updated") }
          end
          format.json { render json: { id: @link.id }, status: :ok }
        end
      else
        respond_to do |format|
          format.html { render :edit }
          format.json { render json: { errors: @link.errors.full_messages }, status: :unprocessable_entity }
        end
      end
    end

    def destroy
      @link.destroy
      if @project
        redirect_to project_links_path(@project), notice: t("links.flash.destroyed")
      else
        redirect_to links_path, notice: t("links.flash.destroyed")
      end
    end

    private

    def set_project
      @project = Project.for_account(Current.account).find(params[:project_id])
    rescue ActiveRecord::RecordNotFound
      redirect_to projects_path
    end

    def set_link
      if @project
        @link = @project.links.find(params[:id])
      else
        @link = Link.for_account(Current.account).find(params[:id])
      end
    rescue ActiveRecord::RecordNotFound
      if @project
        redirect_to project_links_path(@project)
      else
        redirect_to links_path
      end
    end

    def ensure_link_access
      unless @link && @link.account_id == Current.account.id
        if @project
          redirect_to project_links_path(@project)
        else
          redirect_to links_path
        end
      end
    end

    def set_document_return(return_params)
      return if return_params[:return_to_doc_id].blank?

      @return_to_doc = Doc.for_account(Current.account).find(return_params[:return_to_doc_id])
      if return_params[:return_to_project_id].present?
        @return_to_project = @return_to_doc.projects.for_account(Current.account).find_by(id: return_params[:return_to_project_id])
      end
      @return_to_doc_path = @return_to_project ? project_doc_path(@return_to_project, @return_to_doc) : doc_path(@return_to_doc)
    end

    def link_params
      params.require(:link).permit(:title, :url, :description, :link_type)
    end
  end
end
