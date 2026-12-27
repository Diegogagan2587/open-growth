# frozen_string_literal: true

class Projects::TaskBoardComponent < ViewComponent::Base
  def initialize(tasks:, board_columns: [], show_project_label: true, manual_order_url: nil)
    @board_columns = board_columns
    @manual_order_url = manual_order_url
    @show_project_label = show_project_label
    @tasks_by_column = if custom_columns?
      tasks.group_by { |task| task.board_column_id&.to_s || "unassigned" }
    else
      tasks.group_by(&:status)
    end
  end

  private

  def custom_columns?
    @board_columns.any?
  end

  def column_labels
    if custom_columns?
      [ [ "unassigned", t("projects.board_columns.unassigned") ] ] +
        @board_columns.map { |column| [ column.id.to_s, column.name ] }
    else
      Projects::Task::STATUSES.map { |status| [ status, t("tasks.status.#{status}") ] }
    end
  end
end
