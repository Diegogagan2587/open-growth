# frozen_string_literal: true

class Projects::TaskBoardComponent < ViewComponent::Base
  def initialize(tasks:, project: nil)
    @tasks_by_status = tasks.group_by(&:status)
    @project = project
  end

  private

  def task_details_path(task)
    @project ? helpers.project_task_path(@project, task) : helpers.task_task_path(task)
  end

  def task_link_data
    { turbo_frame: "task_detail_panel" } unless @project
  end
end
