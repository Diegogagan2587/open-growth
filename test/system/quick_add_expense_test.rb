require "application_system_test_case"

class QuickAddExpenseTest < ApplicationSystemTestCase
  test "Quick Add defaults to the browser date after UTC midnight" do
    travel_to Time.utc(2026, 12, 19, 0, 30) do
      visit new_session_path
      fill_in "email_address", with: users(:one).email_address
      fill_in "password", with: "password"
      click_button I18n.t("sessions.submit")
      assert_no_current_path new_session_path
      visit root_path

      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "America/Mexico_City")
      execute_script <<~JS
        const RealDate = window.Date
        window.Date = class extends RealDate {
          constructor(...args) {
            super(...(args.length ? args : ["2026-12-19T00:30:00Z"]))
          }
        }
      JS

      open_quick_add_expense
      assert_field "expense_date", with: "2026-12-18"
      execute_script("document.getElementById('expense_date').value = '2026-12-17'")

      find("[role='tab'][data-panel='income-panel']").click
      assert_field "income_date", with: "2026-12-18"
      find("[role='tab'][data-panel='transfer-panel']").click
      assert_field "transfer_date", with: "2026-12-18"
      find("[role='tab'][data-panel='expense-panel']").click
      assert_field "expense_date", with: "2026-12-17"
    ensure
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "")
    end
  end

  test "selects a card by its last four digits in Quick Add" do
    account = accounts(:one)
    debit = account.financial_accounts.assets.create!(name: "Debit card", account_type: "debit", status: "active", opening_balance: 0, card_endings: [ "0123", "9876" ])
    credit = account.financial_liabilities.create!(name: "Credit card", liability_type: "credit_card", status: "active", opening_balance: 0, card_endings: [ "0123", "4567" ])
    account.financial_accounts.assets.create!(name: "Cash", account_type: "checking", status: "active", opening_balance: 0)

    visit new_session_path
    fill_in "email_address", with: users(:one).email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
    visit root_path
    open_quick_add_expense

    within "#expense-panel" do
      fill_in "amount", with: "12.50"
      fill_in "description", with: "Receipt purchase"
      origin = find("[role='combobox'][aria-label='#{I18n.t("quick_add.expense_form.account")}']")
      origin.set("Cash")
      assert_selector "[role='option']", text: "Cash", count: 1

      origin.set("0123")
      assert_selector "[role='option']", text: "0123", count: 2
      assert_no_selector "[role='option']", text: "Cash"
      find("[role='option']", text: "Debit card").click
      assert_selector "select[name='expense[origin]'] option:checked[value='asset_#{debit.id}']", visible: :all

      origin.set("4567")
      assert_selector "[role='option']", text: "4567", count: 1
      assert_no_selector "[role='option']", text: "Debit card"
      find("[role='option']", text: "Credit card").click
      assert_selector "select[name='expense[origin]'] option:checked[value='liability_#{credit.id}']", visible: :all

      category = find("[role='combobox'][aria-label='#{I18n.t("quick_add.expense_form.category")}']")
      category.set(categories(:one).name)
      find("[role='option']", text: categories(:one).name).click
      click_button I18n.t("quick_add.expense_form.submit")
    end

    assert_no_selector "#expense-panel"
    assert_equal credit.id, account.financial_entries.find_by!(description: "Receipt purchase").financial_liability_id
  end

  private

  def open_quick_add_expense
    within "[data-controller='quick-add-menu'][data-quick-add-menu-modal-open-value='false']" do
      find("a[href='#{quick_add_financial_online_path}']").send_keys(:enter)
    end
    assert_selector "#quick-add-modal-container #expense-panel"
  end
end
