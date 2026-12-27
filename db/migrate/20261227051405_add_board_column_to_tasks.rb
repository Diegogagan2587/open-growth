class AddBoardColumnToTasks < ActiveRecord::Migration[8.1]
  def change
    add_reference :tasks, :board_column, foreign_key: { to_table: :project_board_columns }
  end
end
