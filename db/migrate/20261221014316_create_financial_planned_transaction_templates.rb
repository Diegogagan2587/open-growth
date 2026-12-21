class CreateFinancialPlannedTransactionTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :financial_planned_transaction_templates do |t|
      t.references :account, null: false, foreign_key: true
      t.references :category, foreign_key: { on_delete: :nullify }
      t.references :financial_account, foreign_key: { on_delete: :nullify }
      t.references :counterparty_financial_account, foreign_key: { to_table: :financial_accounts, on_delete: :nullify }
      t.references :financial_liability, foreign_key: { to_table: :financial_accounts, on_delete: :nullify }
      t.string :description, null: false
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.string :kind, null: false
      t.text :notes
      t.boolean :commits_plan_funds, default: false, null: false
      t.timestamps
    end

    add_reference :planned_expenses, :planned_transaction_template,
      foreign_key: { to_table: :financial_planned_transaction_templates, on_delete: :nullify }
    add_column :planned_expenses, :template_confirmation_key, :uuid
    add_index :planned_expenses, [ :account_id, :template_confirmation_key ], unique: true,
      where: "template_confirmation_key IS NOT NULL", name: "index_planned_transactions_on_template_confirmation"
  end
end
