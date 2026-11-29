class AddCardEndingsToFinancialAccounts < ActiveRecord::Migration[8.1]
  def up
    add_column :financial_accounts, :card_endings, :string, array: true, default: [], null: false, if_not_exists: true

    # Some development databases ran the earlier single-card draft of this migration.
    return unless column_exists?(:financial_accounts, :card_last_four)

    execute <<~SQL
      UPDATE financial_accounts
      SET card_endings = ARRAY[card_last_four]
      WHERE cardinality(card_endings) = 0
        AND card_last_four ~ '^[0-9]{4}$'
    SQL
  end

  def down
    remove_column :financial_accounts, :card_endings, if_exists: true
  end
end
