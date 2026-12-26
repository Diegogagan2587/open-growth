require "application_system_test_case"

class BankReconciliationTest < ApplicationSystemTestCase
  test "correcting and approving one statement row leaves the next row pending" do
    account = accounts(:one)
    bank = account.financial_accounts.assets.create!(name: "Synthetic bank", account_type: "checking")
    rows = [ "Synthetic first deposit", "Synthetic second deposit" ].map do |description|
      {
        bank: { date: "2026-12-02", description: description, direction: "credit", kind: "ordinary", amount: "12.45" },
        proposal: { action: "create", changes: { financial_account_id: bank.id, entry_type: "inflow",
          entry_date: "2026-12-02", description: description, amount: "12.45" } }
      }
    end
    draft = Financial::ReconciliationDraft.import!(account: account, instrument_id: bank.id, from: "2026-12-01",
      to: "2026-12-31", currency: "MXN", idempotency_key: "browser-review", rows: rows)
    first, second = draft.rows.to_a

    visit new_session_path
    fill_in "email_address", with: users(:one).email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
    visit finance_reconciliation_path(draft)
    within "##{ActionView::RecordIdentifier.dom_id(first)}" do
      assert_unchecked_field I18n.t("reconciliation.confirm_mxn")
      click_link I18n.t("reconciliation.edit")
    end
    fill_in "proposal_description", with: "Owner checked deposit"
    click_button I18n.t("reconciliation.save")
    within "##{ActionView::RecordIdentifier.dom_id(first)}" do
      assert_text "Owner checked deposit"
      check I18n.t("reconciliation.confirm_mxn")
      click_button I18n.t("reconciliation.approve")
      assert_text I18n.t("reconciliation.states.approved")
    end
    assert_equal "Owner checked deposit", first.reload.audit.dig("after", "description")
    assert_equal "pending", second.reload.status
  end
end
