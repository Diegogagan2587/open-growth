require "test_helper"

class Finance::ReconciliationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @household = accounts(:one)
    instrument = Financial::Asset.create!(account: @household, name: "Synthetic bank", account_type: "checking")
    @draft = Financial::ReconciliationDraft.import!(account: @household, instrument_id: instrument.id,
      from: "2026-12-01", to: "2026-12-31", currency: "MXN", idempotency_key: "web-test", rows: [ {
        bank: { date: "2026-12-02", description: "Synthetic deposit", direction: "credit", kind: "ordinary", amount: "60.25" },
        proposal: { action: "create", changes: { financial_account_id: instrument.id, entry_type: "inflow",
          entry_date: "2026-12-02", description: "Synthetic deposit proposed", amount: "60.25" } }
      } ])
    @row = @draft.rows.first
  end

  test "owner edits one row, reviews the resulting values and approves only the signed version" do
    sign_in_as(users(:one), @household)
    get finance_reconciliation_path(@draft)
    assert_response :success
    assert_select "dd[data-field=amount][data-reconciliation-change=added]", count: 1
    assert_select "dd[data-field=category_id]:not([data-reconciliation-change])", count: 1
    outdated_review = approval_token
    get edit_finance_reconciliation_row_path(@draft, @row)
    assert_response :success

    assert_no_difference "Financial::Entry.count" do
      patch finance_reconciliation_row_path(@draft, @row), params: { reconciliation: {
        action: "create", revision: @row.lock_version, bank: @row.bank,
        changes: @row.proposal.fetch("changes").merge("description" => "Owner correction")
      } }
      assert_response :redirect
      post finance_reconciliation_row_approval_path(@draft, @row), params: { review: outdated_review, confirm_mxn: "1" }
      assert_response :conflict
    end
    assert_select "dd [data-diff-value]", text: "Owner correction"

    assert_difference "Financial::Entry.count", 1 do
      post finance_reconciliation_row_approval_path(@draft, @row), params: { review: approval_token, confirm_mxn: "1" }
      assert_response :see_other
    end
    assert_equal "Owner correction", @row.reload.audit.dig("after", "description")
  end

  test "another household cannot read or approve the draft" do
    sign_in_as(users(:two), accounts(:two))
    get finance_reconciliation_path(@draft)
    assert_response :not_found
    post finance_reconciliation_row_approval_path(@draft, @row), params: { confirm_mxn: "1" }
    assert_response :not_found
  end

  test "review distinguishes changed ledger fields and leaves matching values unmarked" do
    entry = Financial::Entry.create!(account: @household, financial_account_id: @draft.instrument_id,
      entry_type: "inflow", entry_date: "2026-12-02", description: "Original deposit", amount: "59.25")
    @draft.revise!(@row, owner: account_memberships(:one), revision: @row.lock_version, bank: @row.bank,
      proposal: { action: "correct", entry_id: entry.id, entry_version: entry.updated_at.iso8601(6),
        changes: { description: "Corrected deposit", amount: "60.25" } })
    sign_in_as(users(:one), @household)

    get finance_reconciliation_path(@draft)

    assert_response :success
    assert_select "dd[data-field=description][data-reconciliation-change=removed]" do
      assert_select "[data-diff-value]", text: "Original deposit"
    end
    assert_select "dd[data-field=description][data-reconciliation-change=added]" do
      assert_select "[data-diff-value]", text: "Corrected deposit"
    end
    assert_select "dd[data-field=amount][data-reconciliation-change]", count: 2
    assert_select "dd[data-field=entry_date]:not([data-reconciliation-change])", count: 2
    assert_select "dd[data-field=entry_type]:not([data-reconciliation-change])", count: 2
  end

  private

  def approval_token
    css_select("input[name=review]").sole["value"]
  end
end
