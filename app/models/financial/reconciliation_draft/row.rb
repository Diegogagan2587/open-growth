class Financial::ReconciliationDraft::Row < ApplicationRecord
  self.table_name = "financial_reconciliation_rows"

  belongs_to :draft, class_name: "Financial::ReconciliationDraft", inverse_of: :rows
  belongs_to :instrument, class_name: "Financial::Account"

  attr_readonly :draft_id, :instrument_id, :import_identity, :original_bank, :original_proposal
end
