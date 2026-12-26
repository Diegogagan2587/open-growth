class CreateFinancialReconciliationDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :financial_reconciliation_drafts do |t|
      t.references :account, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: { to_table: :financial_accounts }
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.string :currency, null: false
      t.string :idempotency_key, null: false
      t.string :submission_digest, null: false
      t.timestamps
      t.index [ :account_id, :idempotency_key ], unique: true, name: "idx_reconciliation_submission"
      t.check_constraint "currency = 'MXN' AND period_start <= period_end", name: "reconciliation_mxn_period"
    end

    create_table :financial_reconciliation_rows do |t|
      t.references :draft, null: false, foreign_key: { to_table: :financial_reconciliation_drafts }
      t.references :instrument, null: false, foreign_key: { to_table: :financial_accounts }
      t.string :import_identity, null: false
      t.string :reference
      t.jsonb :original_bank, null: false
      t.jsonb :original_proposal, null: false
      t.jsonb :bank, null: false
      t.jsonb :proposal, null: false
      t.string :status, null: false, default: "pending"
      t.bigint :applied_entry_id
      t.jsonb :audit
      t.integer :lock_version, null: false, default: 0
      t.timestamps
      t.index [ :instrument_id, :reference ], unique: true, where: "status = 'approved' AND reference IS NOT NULL", name: "idx_reconciliation_bank_reference"
      t.index [ :instrument_id, :import_identity ], unique: true, where: "status = 'approved'", name: "idx_reconciliation_import_identity"
      t.index [ :instrument_id, :applied_entry_id ], unique: true, where: "status = 'approved'", name: "idx_reconciliation_instrument_entry"
      t.check_constraint "status IN ('pending', 'approved', 'rejected')", name: "reconciliation_row_status"
    end
  end
end
