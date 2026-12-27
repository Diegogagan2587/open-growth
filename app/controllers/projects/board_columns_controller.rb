# frozen_string_literal: true

class Projects::BoardColumnsController < ApplicationController
  before_action :set_project
  before_action :require_project_owner

  def index
    load_columns
  end

  def create
    @new_column = @project.board_columns.build(column_params)
    if @new_column.save
      redirect_to project_board_columns_path(@project), notice: t("projects.board_columns.saved"), status: :see_other
    else
      load_columns
      render :index, status: :unprocessable_entity
    end
  end

  def update
    @editing_column = @project.board_columns.find(params[:id])
    if @editing_column.update(column_params)
      redirect_to project_board_columns_path(@project), notice: t("projects.board_columns.saved"), status: :see_other
    else
      load_columns
      render :index, status: :unprocessable_entity
    end
  end

  def destroy
    column = @project.board_columns.find(params[:id])
    if column.destroy
      redirect_to project_board_columns_path(@project), notice: t("projects.board_columns.removed"), status: :see_other
    else
      redirect_to project_board_columns_path(@project), alert: t("projects.board_columns.occupied"), status: :see_other
    end
  rescue ActiveRecord::InvalidForeignKey
    redirect_to project_board_columns_path(@project), alert: t("projects.board_columns.occupied"), status: :see_other
  end

  private

  def set_project
    @project = Projects::Project.for_account(Current.account).find(params[:project_id])
  end

  def require_project_owner
    head :forbidden unless @project.owned_by?(Current.user)
  end

  def load_columns
    @columns = @project.board_columns.to_a.select(&:persisted?)
    @new_column ||= Projects::BoardColumn.new
  end

  def column_params
    params.require(:board_column).permit(:name, :position)
  end
end
