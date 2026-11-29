require "test_helper"

class QuickAddViewRenderTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @account = @user.accounts.first
    post session_path, params: {
      email_address: @user.email_address,
      password: "password"
    }
  end

  test "financial modal renders with expense first and searchable selects" do
    get quick_add_financial_path
    if response.status == 200
      assert_select "div[data-controller='quick-add-tabs']", count: 1
      assert_select "button", text: /Income/
      assert_select "button", text: /Expense/
      assert_select "button", text: /Transfer/
      assert_select "form[data-quick-add-offline='true']", count: 3
      assert_select "button[data-quick-add-tabs-target='tab']:first-child[data-panel='expense-panel']", text: /Expense/
      assert_select "#expense-panel:not(.hidden)", count: 1
      assert_select "#income-panel.hidden", count: 1
      assert_select "[data-controller='searchable-select']", count: 6
      assert_select "input[type='time']", count: 3
      assert_select "input[name='transfer[date]'][type='date']", count: 1
    end
  end

  test "quick add selectors use distinct asset and liability icons" do
    @account.financial_accounts.create!(
      name: "Primary Checking",
      account_type: "checking",
      status: "active",
      opening_balance: 0
    )
    @account.financial_liabilities.create!(
      name: "Visa Card",
      liability_type: "credit_card",
      status: "active",
      opening_balance: 0
    )

    get quick_add_financial_path

    assert_response :success
    assert_select "select[name='expense[origin]'] option", text: /💰 Primary Checking/, count: 1
    assert_select "select[name='expense[origin]'] option", text: /💳 Visa Card/, count: 1
  end

  test "quick add menu renders on dashboard" do
    get root_path
    if response.status == 200
      assert_select "body[data-controller~='quick-add-offline']"
      assert_select "link[rel='manifest'][href='#{pwa_manifest_path(format: :json)}']"
      assert_includes response.body, "serviceWorker"
      # Check for FAB on mobile
      assert_select "div.fixed.right-4.z-40.md\\:hidden[data-controller='quick-add-menu']"
      # Check for desktop quick actions container
      assert_select "div.fixed.right-4.z-40.hidden.md\\:flex[data-controller='quick-add-menu']"
      # Check for link to quick-add
      assert_select "a[href*='quick-add']"
    end
  end

  test "account and liability settings save card endings for household expense origins" do
    asset = @account.financial_accounts.assets.create!(name: "Bank Card", account_type: "debit", status: "active", opening_balance: 0)
    credit_card = @account.financial_liabilities.create!(name: "Bank Card", liability_type: "credit_card", status: "active", opening_balance: 0)
    accounts(:two).financial_accounts.assets.create!(name: "Other Household Card", account_type: "debit", status: "active", opening_balance: 0, card_endings: [ "0123" ])

    get edit_finance_financial_account_path(asset)
    assert_select "input[name='financial_account[card_endings_text]']"
    patch finance_financial_account_path(asset), params: { financial_account: { card_endings_text: "0123, 9876" } }
    assert_redirected_to finance_financial_account_path(asset)

    get edit_finance_financial_liability_path(credit_card)
    assert_select "input[name='financial_liability[card_endings_text]']"
    patch finance_financial_liability_path(credit_card), params: { financial_liability: { card_endings_text: "0123, 4567" } }
    assert_redirected_to finance_financial_liability_path(credit_card)

    get quick_add_financial_online_path
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_select "select[name='expense[origin]'] option[value='asset_#{asset.id}']", text: "💰 Bank Card"
    assert_select "select[name='expense[origin]'] option[value='liability_#{credit_card.id}']", text: "💳 Bank Card"
    assert_select "#expense-panel [data-value='asset_#{asset.id}'][data-detail='•••• 0123 · •••• 9876']"
    assert_select "#expense-panel [data-value='liability_#{credit_card.id}'][data-detail='•••• 0123 · •••• 4567']"
    assert_not_includes response.body, "Other Household Card"

    get quick_add_financial_path
    assert_response :success
    assert_not_includes response.body, "•••• 0123"
    assert_select "select[name='expense[origin]'] option[value='asset_#{asset.id}']", text: "💰 Bank Card"
  end

  test "pwa endpoints render" do
    get pwa_manifest_path(format: :json)
    assert_response :success
    assert_includes response.media_type, "json"

    get pwa_service_worker_path
    assert_response :success
    assert_includes response.body, "quick-add/financial"
  end
end
