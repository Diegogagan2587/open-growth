require "test_helper"

class Financial::ReconciliationDraftTest < ActiveSupport::TestCase
  setup do
    @household = accounts(:one)
    @instrument = Financial::Asset.create!(account: @household, name: "Synthetic bank", account_type: "checking")
  end

  test "draft retries leave the ledger alone" do
    assert_no_difference("Financial::Entry.count") do
      draft = import
      assert_equal draft, import
      assert_equal "pending", draft.rows.sole.status
      assert_equal "12.45", draft.rows.sole.bank.fetch("amount")
      assert draft.review(draft.rows.sole).fetch(:approvable)
    end
  end

  private

  def import(count: 1, proposal: nil, instrument: @instrument, key: "synthetic", kind: "ordinary",
    direction: "credit", reference: :generated)
    Financial::ReconciliationDraft.import!(account: @household, instrument_id: instrument.id,
      from: "2026-12-01", to: "2026-12-15", currency: "MXN", idempotency_key: key,
      rows: Array.new(count) { |index|
        { bank: { date: "2026-12-01", description: "Synthetic deposit", amount: "12.45", direction: direction,
            kind: kind, reference: reference == :generated ? "bank-#{index}" : reference },
          proposal: proposal || { action: "create", changes: { entry_type: "inflow", entry_date: "2026-12-01",
            description: "Synthetic deposit", amount: "12.45", financial_account_id: @instrument.id } } }
      })
  end
end
