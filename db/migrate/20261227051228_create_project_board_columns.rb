class CreateProjectBoardColumns < ActiveRecord::Migration[8.1]
  def change
    create_table :project_board_columns do |t|
      t.references :project, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false, limit: 60
      t.integer :position, null: false

      t.timestamps
    end

    add_index :project_board_columns, [ :project_id, :name ], unique: true
  end
end
