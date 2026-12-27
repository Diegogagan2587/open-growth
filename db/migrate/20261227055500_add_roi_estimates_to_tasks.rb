class AddRoiEstimatesToTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :expected_benefit, :integer
    add_column :tasks, :estimated_effort, :integer
  end
end
