class Projects::Task::BoardOrder
  class InvalidPlacement < StandardError; end

  def initialize(account:)
    @account = account
  end

  def place!(task_id:, column_key:, before_id: nil)
    @account.with_lock do
      tasks = Projects::Task.for_account(@account)
      task = tasks.lock.find(task_id)
      raise InvalidPlacement unless column_key.in?(Projects::Task::STATUSES)

      task.update!(status: column_key) unless task.status == column_key

      ids = tasks.where(status: column_key).where.not(id: task.id).by_task_board_position.by_urgency.order(:id).pluck(:id)
      index = before_id.present? ? ids.index { |id| id.to_s == before_id.to_s } : ids.size
      raise InvalidPlacement if index.nil?

      ids.insert(index, task.id)
      ids.each_with_index do |id, position|
        tasks.where(id: id).where("task_board_position IS DISTINCT FROM ?", position).update_all(task_board_position: position)
      end
    end
  end
end
