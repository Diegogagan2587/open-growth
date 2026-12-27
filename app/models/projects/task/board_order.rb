class Projects::Task::BoardOrder
  class InvalidPlacement < StandardError; end

  def initialize(account:, project: nil)
    @account = account
    @project = project
  end

  def place!(task_id:, column_key:, before_id: nil)
    @account.with_lock do
      tasks = Projects::Task.for_account(@account)
      tasks = tasks.where(project: @project) if @project
      task = tasks.lock.find(task_id)
      lane = lane_attributes(column_key)
      task.update!(lane) if lane.any? { |field, value| task.public_send(field) != value }

      lane_tasks = tasks.where(lane).where.not(id: task.id)
      ids = ordered(lane_tasks).pluck(:id)
      index = before_id.present? ? ids.index { |id| id.to_s == before_id.to_s } : ids.size
      raise InvalidPlacement if index.nil?

      ids.insert(index, task.id)
      ids.each_with_index do |id, position|
        row = tasks.where(id: id)
        row.where.not(position_field => position).or(row.where(position_field => nil)).update_all(position_field => position)
      end
    end
  end

  private

  def lane_attributes(column_key)
    if @project&.board_columns&.exists?
      return { board_column_id: nil } if column_key == "unassigned"

      column = @project.board_columns.find_by(id: Integer(column_key, exception: false))
      raise InvalidPlacement unless column

      { board_column_id: column.id }
    else
      raise InvalidPlacement unless column_key.in?(Projects::Task::STATUSES)

      { status: column_key }
    end
  end

  def position_field
    @project ? :project_board_position : :task_board_position
  end

  def ordered(tasks)
    scope = tasks.order(position_field => :asc)
    scope = @project ? scope.newest_first : scope.by_urgency
    scope.order(:id)
  end
end
