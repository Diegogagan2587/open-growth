class AddActivationExpenseToFinancialLoans < ActiveRecord::Migration[8.1]
  def change
    add_reference :financial_loans, :activation_expense_entry,
      foreign_key: { to_table: :financial_entries }, index: { unique: true }
  end
end
