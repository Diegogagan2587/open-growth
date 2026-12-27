class AddContextsToTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :contexts, :text, array: true, default: [], null: false
  end
end
