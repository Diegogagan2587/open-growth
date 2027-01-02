require "application_system_test_case"

class FinancialPlanExecutionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @account = accounts(:one)
    category = categories(:one)
    asset = Financial::Asset.create!(account: @account, name: "System checking", account_type: "checking", status: "active", opening_balance: 500)
    @plan = Financial::Plan.create!(account: @account, name: "System execution", planned_for: Date.current, expected_amount: 1)
    Financial::PlannedTransaction.create!(account: @account, plan: @plan, category:, financial_account: asset, description: "First payment", amount: 25, due_date: Date.current, status: "pending_to_pay")
    Financial::PlannedTransaction.create!(account: @account, plan: @plan, category:, financial_account: asset, description: "Second payment", amount: 25, due_date: Date.current + 1, status: "pending_to_pay")
  end

  test "reorders planned movements and switches sort views" do
    open_plan_as_user(order: "custom")
    within "section[aria-labelledby='planned-transactions-title'] tbody" do
      activate(all("tr").last.find("button[aria-label='Move Second payment up']"))
    end

    assert_text "Payment priority updated"
    assert_current_path finance_plan_path(@plan, order: "custom")
    within "section[aria-labelledby='planned-transactions-title'] tbody" do
      assert_text "Second payment"
      assert_includes all("tr").first.text, "Second payment"
    end

    activate(find_link("Due-date order"))
    assert_selector "section[aria-labelledby='planned-transactions-title'] tbody tr:first-child", text: "First payment"
  end

  test "shows planned transactions as readable cards on a narrow screen" do
    resize_browser_to(420, 900)
    open_plan_as_user(order: "custom")

    within "#planned-transactions" do
      assert_selector "tbody tr", count: 2
      assert_text "First payment"
      assert_text "$25.00"
      assert_text "Consumed"
      assert_text "Left"
      assert_text "Pending"
      assert_operator page.evaluate_script("document.querySelector('#planned-transactions table').scrollWidth"), :<=, page.evaluate_script("document.querySelector('#planned-transactions table').clientWidth")
      assert_operator page.evaluate_script("document.querySelector('#planned-transactions thead').getBoundingClientRect().width"), :<=, 1
      assert_operator page.evaluate_script("document.querySelector('#planned-transactions tbody tr').getBoundingClientRect().width"), :<=, page.evaluate_script("document.querySelector('#planned-transactions section').clientWidth")
      assert_equal "grid", page.evaluate_script("getComputedStyle(document.querySelector('#planned-transactions tbody tr')).display")
      activate(find("button[aria-label='Move Second payment up']"))
    end

    assert_text "Payment priority updated"
    assert_selector "#planned-transactions tbody tr:first-child", text: "Second payment"

    resize_browser_to(1366, 900)
    assert_selector "#planned-transactions thead th", text: "Transaction"
    assert_equal "table-row", page.evaluate_script("getComputedStyle(document.querySelector('#planned-transactions tbody tr')).display")
  end

  test "opens the actual entry from an applied planned transaction" do
    open_plan_as_user

    within "section[aria-labelledby='planned-transactions-title'] tbody tr", text: "First payment" do
      submit_editor("Apply")
    end
    assert_text "View actual entry"

    within "section[aria-labelledby='planned-transactions-title'] tbody tr", text: "First payment" do
      activate(find_link("View actual entry"))
    end

    assert_selector "h1", text: "First payment"
  end

  test "keeps payment and reassignment controls within narrow transaction cards" do
    @plan.update!(name: "A long plan name for the first half of the month")
    resize_browser_to(420, 900)
    open_plan_as_user

    within "#planned-transactions tbody tr", text: "First payment" do
      assert_field "Actual amount"
      assert_selector "select[aria-label='Destination plan']"
      assert_button "Move"
      assert_operator page.evaluate_script("document.querySelector('#planned-transactions tbody tr').scrollWidth"), :<=, page.evaluate_script("document.querySelector('#planned-transactions tbody tr').clientWidth")
      submit_editor("Apply")
    end
    assert_text "View actual entry"

    within "#planned-transactions tbody tr", text: "First payment" do
      assert_text "Applied"
      assert_no_button "Apply"
      activate(find_link("View actual entry"))
    end
    assert_selector "h1", text: "First payment"
  end

  test "reviews and confirms a template on a narrow plan screen" do
    card = Financial::Liability.create!(account: @account, name: "System credit card", liability_type: "credit_card", status: "active", opening_balance: 100)
    checking = Financial::Asset.for_account(@account).find_by!(name: "System checking")
    Financial::PlannedTransaction::Template.create!(account: @account, kind: "liability_payment", description: "Pay card",
      amount: 35, financial_account: checking, financial_liability: card, commits_plan_funds: true)
    resize_browser_to(420, 900)
    open_plan_as_user

    open_add_editor
    activate(find_link("Use a template"))
    assert_selector "h1", text: "Choose a template"
    activate(find_link("Use template"))
    assert_field "Destination account", with: "liability:#{card.id}"
    assert_checked_field "Reserve funds in this plan"
    select "Expense", from: "Type"
    assert_no_field "Destination account"
    assert_field "Category"
    select "Transfer / payment", from: "Type"
    assert_field "Destination account", with: "liability:#{card.id}"
    assert_checked_field "Reserve funds in this plan"

    confirm = find_button("Add to plan")
    page.execute_script("arguments[0].form.requestSubmit(arguments[0])", confirm)
    assert_editor_closed
    assert_focus "#plan-templates"
    within "#planned-transactions tbody" do
      assert_text "Pay card"
      assert_text "$35.00"
    end
  end

  { desktop: [ 1366, 900 ], mobile: [ 420, 900 ] }.each do |viewport, dimensions|
    test "keeps add and edit tasks focused on a long #{viewport} plan" do
      checking = Financial::Asset.for_account(@account).find_by!(name: "System checking")
      card = Financial::Liability.create!(account: @account, name: "Funding card", liability_type: "credit_card", status: "active", opening_balance: 100)
      24.times do |index|
        @plan.planned_transactions.create!(account: @account, category: categories(:one), financial_account: checking,
          description: "Plan bill #{index + 1}", amount: 25, due_date: Date.current + 3, status: "pending_to_pay")
        Financial::PlannedTransaction::Template.create!(account: @account, kind: "outflow", description: "Saved bill #{index + 1}",
          amount: 25, financial_account: checking, category: categories(:one))
      end
      @plan.funding_sources.create!(account: @account, description: "Payroll", expected_amount: 1_500, expected_date: Date.current)
      resize_browser_to(*dimensions)
      open_plan_as_user

      page.execute_script("window.planDocumentMarker = true")
      assert_selector "#planned-transactions tbody tr", count: 26
      assert_no_text "Saved bill 24"
      assert page.evaluate_script("document.querySelector('#plan-templates').compareDocumentPosition(document.querySelector('#planned-transactions table')) & 4").positive?
      open_add_editor
      assert_focus "#plan-transaction-amount"
      assert_no_selector "#plan-editor form.rounded-xl"
      assert_link "Use a template"
      assert_selector "#planned-transactions table", visible: :all
      assert_current_path finance_plan_path(@plan)
      page.execute_script("document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }))")
      assert_no_selector "#plan-editor-dialog[open]"
      assert_focus "#plan-templates"

      open_add_editor
      within("#plan-editor-dialog") { activate(find("button[aria-label='Close']")) }
      assert_focus "#plan-templates"

      within "#planned-transactions tbody tr", text: "Plan bill 24" do
        activate(find_link("Edit expectation"))
      end
      assert_selector "h1", text: "Edit expectation"
      assert_field "Description", with: "Plan bill 24"
      assert_focus "#plan-editor input[name='planned_transaction[amount]']"
      change_editor_field("Description", "Keep my notes")
      change_editor_field("Amount", "0")
      submit_editor("Save expectation", skip_browser_validation: true)
      assert_focus "#plan-editor [role='alert']", text: /Amount/
      assert_field "Description", with: "Keep my notes"
      assert_selector "#plan-editor-dialog[open]"
      assert_selector "#planned-transactions table", visible: :all
      assert_current_path finance_plan_path(@plan)
      change_editor_field("Amount", "28")
      submit_editor("Save expectation")
      assert_focus "#planned-transactions tbody tr a", text: "Edit expectation"
      assert_selector "#planned-transactions tbody tr", text: "Keep my notes"
      assert page.evaluate_script("window.planDocumentMarker")

      activate(find_link("Add funding source"))
      assert_selector "h1", text: "Add funding source"
      assert_focus "#plan-editor input[name='funding_source[expected_amount]']"
      change_editor_field("Description", "Refund from store")
      change_editor_field("Expected amount", "42")
      select "System checking", from: "Asset account"
      select "Funding card", from: "Or liability account"
      submit_editor("Add source")
      assert_focus "#plan-editor [role='alert']", text: /select only one expected destination/
      assert_field "Description", with: "Refund from store"
      assert_field "Asset account", with: checking.id.to_s
      assert_field "Or liability account", with: card.id.to_s
      select "None", from: "Or liability account"
      submit_editor("Add source")
      assert_focus "#add-funding-source"
      assert page.evaluate_script("window.planDocumentMarker")
      within "article", text: "Refund from store" do
        activate(find_link("Edit expectation"))
      end
      assert_selector "h1", text: "Edit funding expectation"
      within("#plan-editor-dialog") { activate(find_button("Cancel")) }
      assert_focus "article a", text: "Edit expectation"
    end
  end

  private

  def open_plan_as_user(order: nil)
    visit new_session_path
    change_editor_field("email_address", @user.email_address)
    change_editor_field("password", "password")
    submit_editor(I18n.t("sessions.submit"))
    assert_current_path quick_add_financial_path
    visit finance_plan_path(@plan, order: order)
    assert_selector "#planned-transactions"
  end

  def assert_editor_closed
    assert_no_selector "#plan-editor-dialog[open]"
  end

  def assert_focus(selector, **options)
    assert_selector(selector, **options) { |element| page.evaluate_script("document.activeElement === arguments[0]", element) }
  end

  def open_add_editor
    activate(find_link("Add planned transaction"))
    assert_selector "#plan-editor-dialog[open] h1", text: "Add planned transaction"
  end

  def activate(element)
    page.execute_script("arguments[0].click()", element)
  end

  def change_editor_field(label, value)
    page.execute_script("arguments[0].value = arguments[1]", find_field(label), value)
  end

  def submit_editor(label, skip_browser_validation: false)
    button = find_button(label)
    page.execute_script("arguments[0].form.noValidate = arguments[1]; arguments[0].form.requestSubmit(arguments[0])", button, skip_browser_validation)
  end
end
