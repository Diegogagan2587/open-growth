class Task::BoardOrdersController < ApplicationController
  def update
    placement = params.permit(:task_id, :column_key, :before_id)
    project_id = request.path_parameters[:project_id]
    project = Projects::Project.for_account(Current.account).find(project_id) if project_id
    Projects::Task::BoardOrder.new(account: Current.account, project: project).place!(
      task_id: placement[:task_id], column_key: placement[:column_key], before_id: placement[:before_id]
    )
    head :no_content
  rescue Projects::Task::BoardOrder::InvalidPlacement, ActiveRecord::RecordInvalid
    head :unprocessable_entity
  end
end
