# frozen_string_literal: true

class Projects::TaskBoardComponent < ViewComponent::Base
  def initialize(tasks:, show_project_label: true)
    @tasks_by_status = tasks.group_by(&:status)
    @show_project_label = show_project_label
  end
end
