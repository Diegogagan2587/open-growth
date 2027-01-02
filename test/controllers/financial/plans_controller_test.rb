require "test_helper"

class Financial::PlansControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @account = accounts(:one)
    @plan = IncomeEvent.create!(
      account: @account,
      description: "Migrated July plan",
      expected_date: Date.new(2026, 7, 15),
      expected_amount: 2_000,
      status: "pending"
    )
    sign_in_as(@user, @account)
  end

  teardown do
    Current.account = nil
    Current.session = nil
  end

  test "existing income event is visible as the same plan id in the dedicated plans UI" do
    get finance_plans_path

    assert_response :success
    assert_select "h1", text: "Financial plans"
    assert_select "a[href='#{finance_pending_expectations_path}']", text: "Pending transactions"
    assert_select "a[href='#{finance_plan_path(@plan)}']", text: /Migrated July plan/
    assert_select "h1", text: /Income Events/, count: 0

    get finance_plan_path(@plan)

    assert_response :success
    assert_select "h1", text: "Migrated July plan"
    assert_select "a[href='#{income_event_path(@plan)}']", count: 0
  end

  test "shows planned and actual execution totals" do
    plan = @plan.becomes(Financial::Plan)
    category = Category.create!(account: @account, name: "Execution bills")
    asset = Financial::Asset.create!(account: @account, name: "Execution checking", account_type: "checking", status: "active", opening_balance: -10_000)
    plan.funding_sources.create!(account: @account, description: "Salary", expected_amount: 2_000, expected_date: plan.planned_for, expected_destination_asset: asset)
    Financial::PlannedTransaction.create!(account: @account, plan:, category:, financial_account: asset, description: "Rent", amount: 700, due_date: Date.new(2026, 7, 20), status: "pending_to_pay")

    get finance_plan_path(plan)

    assert_response :success
    assert_select "h2", text: "Projection and plan execution"
    assert_select "section[aria-labelledby='plan-results-title'] table", count: 0
    assert_select "section[aria-labelledby='plan-results-title']" do
      assert_select "div", text: /Funding.*\$2,000.00.*Actual \$0.00/m
      assert_select "div", text: /Consumption.*\$700.00.*Actual \$0.00/m
      assert_select "div", text: /Plan balance.*\$1,300.00.*Actual \$0.00/m
    end
    assert_select "a[href='#{finance_plan_path(plan, order: "custom")}']", text: "Custom order"
    assert_select "a[href='#{finance_plan_path(plan, order: "due_date")}']", text: "Due-date order"
    assert_select "form[action='#{finance_plan_planned_transaction_order_path(plan)}']"
    assert_select "button[aria-label='Move Rent up']"
    assert_select "#actual-entries-title + p", text: /Planned and unplanned expenses count toward Actual consumption/
  end

  test "links funding sources to their corresponding loan or receipt" do
    plan = @plan.becomes(Financial::Plan)
    asset = Financial::Asset.create!(account: @account, name: "Linked checking", account_type: "checking", status: "active", opening_balance: 0)
    loan = Financial::Loan.create!(account: @account, name: "Linked loan", principal_amount: 500, lifecycle_status: "simulated")
    plan.funding_sources.create!(account: @account, financial_loan: loan, description: "Loan funding", expected_amount: 500, expected_date: plan.planned_for, expected_destination_asset: asset, kind: "borrowed")
    income = plan.funding_sources.create!(account: @account, description: "Income funding", expected_amount: 100, expected_date: plan.planned_for, expected_destination_asset: asset, kind: "income")
    receipt = Financial::Plan::FundingSource::Receive.call(funding_source: income).entry

    get finance_plan_path(plan)

    assert_select "a[href='#{finance_loan_path(loan)}']", text: "Loan funding"
    assert_select "a[href='#{finance_entry_path(receipt)}']", text: "Income funding"
  end

  test "moves received funding to another editable plan without changing its receipt" do
    source_plan = @plan.becomes(Financial::Plan)
    target_plan = Financial::Plan.create!(account: @account, name: "Target plan", planned_for: Date.new(2026, 8, 1), expected_amount: 1, lifecycle_status: "draft")
    closed_plan = Financial::Plan.create!(account: @account, name: "Closed plan", planned_for: Date.new(2026, 9, 1), expected_amount: 1, lifecycle_status: "closed")
    asset = Financial::Asset.create!(account: @account, name: "Move funding checking", account_type: "checking", status: "active", opening_balance: 0)
    source = source_plan.funding_sources.create!(account: @account, description: "Movable income", expected_amount: 125, expected_date: source_plan.planned_for, expected_destination_asset: asset, kind: "income")
    receipt = Financial::Plan::FundingSource::Receive.call(funding_source: source, amount: 120, entry_date: Date.new(2026, 7, 16)).entry
    receipt_attributes = receipt.attributes

    get finance_plan_path(source_plan)

    assert_select "details summary", text: "Move" do
      assert_select "+ div form[action='#{finance_plan_funding_source_plan_assignment_path(source_plan, source)}'] select[name='target_plan_id']" do
        assert_select "option[value='#{target_plan.id}']", text: target_plan.name
        assert_select "option[value='#{closed_plan.id}']", count: 0
      end
    end

    patch finance_plan_funding_source_plan_assignment_path(source_plan, source), params: { target_plan_id: target_plan.id }

    assert_redirected_to finance_plan_path(target_plan)
    assert_equal target_plan, source.reload.financial_plan
    assert_equal receipt_attributes, receipt.reload.attributes
    assert_equal 0.to_d, Financial::Plan::Actuals.for(source_plan).actual_funding
    assert_equal 120.to_d, Financial::Plan::Actuals.for(target_plan).actual_funding
  end

  test "does not move funding across accounts or from or into a finalized plan" do
    source_plan = @plan.becomes(Financial::Plan)
    target_plan = Financial::Plan.create!(account: @account, name: "Move target", planned_for: Date.new(2026, 8, 1), expected_amount: 1, lifecycle_status: "active")
    source = source_plan.funding_sources.create!(account: @account, description: "Locked funding", expected_amount: 125, expected_date: source_plan.planned_for, kind: "income")

    other_account = Account.create!(name: "Other move account")
    other_plan = Financial::Plan.create!(account: other_account, name: "Other plan", planned_for: Date.new(2026, 8, 1), expected_amount: 1, lifecycle_status: "active")
    patch finance_plan_funding_source_plan_assignment_path(source_plan, source), params: { target_plan_id: other_plan.id }
    assert_equal source_plan, source.reload.financial_plan

    target_plan.update!(lifecycle_status: "closed")
    patch finance_plan_funding_source_plan_assignment_path(source_plan, source), params: { target_plan_id: target_plan.id }
    assert_equal source_plan, source.reload.financial_plan

    target_plan.update_columns(lifecycle_status: "active")
    source_plan.update!(lifecycle_status: "closed")
    patch finance_plan_funding_source_plan_assignment_path(source_plan, source), params: { target_plan_id: target_plan.id }
    assert_equal source_plan, source.reload.financial_plan
  end

  test "shows reserve funds controls and badge for a neutral movement" do
    plan = @plan.becomes(Financial::Plan)
    source = Financial::Asset.create!(account: @account, name: "Reserve source", account_type: "checking", status: "active", opening_balance: 100)
    destination = Financial::Asset.create!(account: @account, name: "Reserve destination", account_type: "savings", status: "active", opening_balance: 0)
    transaction = Financial::PlannedTransaction.create!(account: @account, plan:, financial_account: source, counterparty_financial_account: destination, description: "Reserved transfer", amount: 25, status: "pending_to_pay", commits_plan_funds: true)

    get finance_plan_path(plan)

    assert_select "tbody", text: /Reserved transfer.*Funds reserved/m
    get edit_finance_plan_planned_transaction_path(plan, transaction)
    assert_select "input[name='planned_transaction[commits_plan_funds]'][type='checkbox']"
    assert_select "form[action='#{finance_plan_planned_transaction_path(plan, transaction)}']"
  end

  test "shows filtered portfolio overview figures separately" do
    @plan.update!(lifecycle_status: "active")
    august = Financial::Plan.create!(account: @account, name: "August plan", planned_for: Date.new(2026, 8, 1), expected_amount: 1, lifecycle_status: "active")

    get finance_plans_path, params: { month: "2026-07", status: "active" }

    assert_response :success
    assert_select "h2", text: "Plans overview"
    assert_select "dt", text: "Plans shown"
    assert_select "dd", text: "1"
    assert_select "dt", text: "Expected funding"
    assert_select "dt", text: "Planned consumption"
    assert_select "dt", text: "Planned balance"
    assert_select "a[href='#{finance_plan_path(august)}']", count: 0
  end

  test "shows each planned movement account route" do
    plan = @plan.becomes(Financial::Plan)
    source = Financial::Asset.create!(account: @account, name: "Route source", account_type: "checking", status: "active", opening_balance: 100)
    destination = Financial::Asset.create!(account: @account, name: "Route destination", account_type: "savings", status: "active", opening_balance: 0)
    Financial::PlannedTransaction.create!(account: @account, plan:, financial_account: source, counterparty_financial_account: destination, description: "Route transfer", amount: 25, status: "pending_to_pay")

    get finance_plan_path(plan)

    assert_response :success
    assert_select "tbody", text: /Route source → Route destination/
  end

  test "shows each funding destination on its source without a separate summary" do
    plan = @plan.becomes(Financial::Plan)
    asset = Financial::Asset.create!(account: @account, name: "Payroll checking", account_type: "checking", status: "active", opening_balance: 0)
    plan.funding_sources.create!(account: @account, description: "Payroll", expected_amount: 500, expected_date: plan.planned_for, expected_destination_asset: asset)

    get finance_plan_path(plan)

    assert_select "article", text: /Payroll.*Destination: Payroll checking/m
    assert_select "h3", text: "Plan funding", count: 0
  end

  test "corrects an applied planned route without changing the actual entry" do
    plan = @plan.becomes(Financial::Plan)
    source = Financial::Asset.create!(account: @account, name: "Original source", account_type: "checking", status: "active", opening_balance: 100)
    original_destination = Financial::Asset.create!(account: @account, name: "Original destination", account_type: "savings", status: "active", opening_balance: 0)
    corrected_destination = Financial::Asset.create!(account: @account, name: "Corrected destination", account_type: "savings", status: "active", opening_balance: 0)
    transaction = Financial::PlannedTransaction.create!(account: @account, plan:, financial_account: source, counterparty_financial_account: original_destination, description: "Correct route", amount: 25, status: "pending_to_pay")
    entry = Financial::PlannedTransactions::ApplyService.call(planned_transaction: transaction).entry

    patch finance_plan_planned_transaction_path(plan, transaction), params: {
      planned_transaction: {
        source_selection: "asset:#{source.id}",
        destination_selection: "asset:#{corrected_destination.id}"
      }
    }

    assert_redirected_to finance_plan_path(plan)
    assert_equal corrected_destination, transaction.reload.counterparty_financial_account
    assert_equal original_destination, entry.reload.counterparty_financial_account
  end

  test "rejects a planned route account from another household" do
    plan = @plan.becomes(Financial::Plan)
    source = Financial::Asset.create!(account: @account, name: "Owned source", account_type: "checking", status: "active", opening_balance: 100)
    destination = Financial::Asset.create!(account: @account, name: "Owned destination", account_type: "savings", status: "active", opening_balance: 0)
    other_account = Account.create!(name: "Other route household")
    foreign_source = Financial::Asset.create!(account: other_account, name: "Foreign source", account_type: "checking", status: "active", opening_balance: 100)
    transaction = Financial::PlannedTransaction.create!(account: @account, plan:, financial_account: source, counterparty_financial_account: destination, description: "Scoped route", amount: 25, status: "pending_to_pay")

    patch finance_plan_planned_transaction_path(plan, transaction), params: {
      planned_transaction: { source_selection: "asset:#{foreign_source.id}" }
    }

    assert_redirected_to finance_plan_path(plan)
    assert_equal source, transaction.reload.financial_account
    assert_match(/must belong to the current account/, flash[:alert])
  end

  test "rejects a planned transaction category from another household" do
    plan = @plan.becomes(Financial::Plan)
    other_account = Account.create!(name: "Other category household")
    foreign_category = Category.create!(account: other_account, name: "Private category")
    transaction = plan.planned_transactions.create!(account: @account, category: categories(:one),
      description: "Planned purchase", amount: 10, status: "pending_to_pay")

    patch finance_plan_planned_transaction_path(plan, transaction), params: {
      editor: "1", planned_transaction: { category_id: foreign_category.id }
    }

    assert_response :unprocessable_entity
    assert_equal categories(:one), transaction.reload.category
    assert_match(/must belong to the current account/, response.body)
  end

  test "shows route correction controls for an applied movement" do
    plan = @plan.becomes(Financial::Plan)
    source = Financial::Asset.create!(account: @account, name: "Edit source", account_type: "checking", status: "active", opening_balance: 100)
    destination = Financial::Asset.create!(account: @account, name: "Edit destination", account_type: "savings", status: "active", opening_balance: 0)
    transaction = Financial::PlannedTransaction.create!(account: @account, plan:, financial_account: source, counterparty_financial_account: destination, description: "Edit applied route", amount: 25, status: "pending_to_pay")
    Financial::PlannedTransactions::ApplyService.call(planned_transaction: transaction)

    get finance_plan_path(plan)

    assert_select "a", text: "Edit planned route"
    get edit_finance_plan_planned_transaction_path(plan, transaction)

    assert_select "form[action='#{finance_plan_planned_transaction_path(plan, transaction)}']" do
      assert_select "select[name='planned_transaction[source_selection]']"
      assert_select "select[name='planned_transaction[destination_selection]']"
      assert_select "select[name='planned_transaction[category_id]']", count: 0
    end
  end

  test "renders long plan dates in Spanish" do
    @user.update!(locale: "es")

    get finance_plans_path

    assert_response :success
    assert_includes response.body, "15 de Julio de 2026"
    assert_select "a[href='#{finance_pending_expectations_path}']", text: "Transacciones pendientes"
  end

  test "filters plans by month and lifecycle status" do
    @plan.update!(lifecycle_status: "active")
    closed_july = Financial::Plan.create!(account: @account, name: "Closed July plan", planned_for: Date.new(2026, 7, 20), expected_amount: 1, lifecycle_status: "closed")
    active_august = Financial::Plan.create!(account: @account, name: "Active August plan", planned_for: Date.new(2026, 8, 1), expected_amount: 1, lifecycle_status: "active")

    get finance_plans_path, params: { month: "2026-07", status: "active" }

    assert_response :success
    assert_select "form[action='#{finance_plans_path}'][method='get']"
    assert_select "input[name='month'][type='month'][value='2026-07']"
    assert_select "select[name='status'] option[selected][value='active']", text: "Active"
    assert_select "a[href='#{finance_plan_path(@plan)}']", text: @plan.description
    assert_select "a[href='#{finance_plan_path(closed_july)}']", count: 0
    assert_select "a[href='#{finance_plan_path(active_august)}']", count: 0
    assert_select "h2", text: "Plans overview"
    assert_select "dt", text: "Plans shown"
    assert_select "dd", text: "1"
    assert_select "p", text: /Forecast totals for the plans shown/
  end

  test "lists per-plan funding, consumption, net balance, and running balance for shown plans" do
    @plan.update!(lifecycle_status: "cancelled")
    first = Financial::Plan.find(income_events(:forecast_first).id)
    second = Financial::Plan.find(income_events(:forecast_second).id)
    filtered = Financial::Plan.find(income_events(:forecast_filtered).id)
    [ first, second, filtered ].each { |plan| plan.update!(lifecycle_status: "active") }

    get finance_plans_path, params: { month: "2026-07", status: "active" }

    assert_response :success
    assert_plan_metrics(first, funding: "$1,000.00", consumption: "$300.00", balance: "$700.00", global_balance: "$700.00")
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "$400.00")
    assert_select "a", text: "Filtered forecast", count: 0
    assert_select "form[action='#{finance_plan_global_balance_correction_path(first, month: "2026-07", status: "active")}']"
  end

  test "global balance includes earlier plans and checkpoints hidden by filters" do
    @plan.update!(lifecycle_status: "cancelled")
    first = Financial::Plan.find(income_events(:forecast_first).id)
    second = Financial::Plan.find(income_events(:forecast_second).id)
    [ first, second ].each { |plan| plan.update!(lifecycle_status: "active") }
    earlier = Financial::Plan.create!(account: @account, name: "Earlier plan", planned_for: Date.new(2026, 6, 1), expected_amount: 1, lifecycle_status: "active")
    earlier.funding_sources.create!(account: @account, description: "Earlier funding", expected_amount: 200, expected_date: earlier.planned_for)
    earlier.update!(lifecycle_status: "closed")

    get finance_plans_path, params: { month: "2026-07", status: "active" }

    assert_select "dt", text: "Plans shown"
    assert_select "dd", text: "2"
    assert_plan_metrics(first, funding: "$1,000.00", consumption: "$300.00", balance: "$700.00", global_balance: "$900.00")
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "$600.00")
    assert_select "a", text: "Earlier plan", count: 0

    earlier.set_global_balance_checkpoint!(125)
    get finance_plans_path, params: { month: "2026-07", status: "active" }

    assert_plan_metrics(first, funding: "$1,000.00", consumption: "$300.00", balance: "$700.00", global_balance: "$825.00")
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "$525.00")
  end

  test "global balance correction resets later plans and can be cleared" do
    @plan.update!(lifecycle_status: "cancelled")
    first = Financial::Plan.find(income_events(:forecast_first).id)
    second = Financial::Plan.find(income_events(:forecast_second).id)
    [ first, second ].each { |plan| plan.update!(lifecycle_status: "active") }
    correction_path = finance_plan_global_balance_correction_path(first, month: "2026-07", status: "active")

    patch correction_path, params: { financial_plan: { global_balance_override: "0" } }

    assert_redirected_to finance_plans_path(month: "2026-07", status: "active")
    assert_equal 0.to_d, first.reload.global_balance_override
    get finance_plans_path, params: { month: "2026-07", status: "active" }
    assert_select "article span", text: "Balance reconciled", count: 1
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "-$300.00")

    patch correction_path, params: { financial_plan: { global_balance_override: "-50" } }

    assert_equal(-50.to_d, first.reload.global_balance_override)
    get finance_plans_path, params: { month: "2026-07", status: "active" }
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "-$350.00")

    patch correction_path, params: { financial_plan: { global_balance_override: "" } }

    assert_nil first.reload.global_balance_override
    get finance_plans_path, params: { month: "2026-07", status: "active" }
    assert_select "article span", text: "Balance reconciled", count: 0
    assert_plan_metrics(second, funding: "$500.00", consumption: "$800.00", balance: "-$300.00", global_balance: "$400.00")
  end

  test "creates a plan and its initial funding source through the plans workflow" do
    asset = Financial::Asset.create!(
      account: @account,
      name: "Plan checking",
      account_type: "checking",
      status: "active",
      opening_balance: 0
    )

    get new_finance_plan_path
    assert_response :success
    assert_select "form[action='#{finance_plans_path}'][method='post']"

    assert_difference([ "Financial::Plan.count", "Financial::Plan::FundingSource.count" ], 1) do
      post finance_plans_path, params: {
        financial_plan: {
          name: "August household plan",
          planned_for: "2026-08-01",
          lifecycle_status: "draft"
        },
        financial_funding_source: {
          description: "Salary",
          expected_amount: "2500.00",
          expected_date: "2026-08-01",
          kind: "income",
          expected_destination_asset_id: asset.id
        }
      }
    end

    created_plan = Financial::Plan.order(:id).last
    assert_redirected_to finance_plan_path(created_plan)
    assert_equal "August household plan", created_plan.name
    assert_equal 1, created_plan.funding_sources.count
    assert_equal 2_500.to_d, created_plan.funding_sources.first.expected_amount
  end

  test "adds and receives funding without changing its expected values" do
    asset = Financial::Asset.create!(account: @account, name: "Receipt checking", account_type: "checking", status: "active", opening_balance: 0)

    assert_difference("Financial::Plan::FundingSource.count", 1) do
      post finance_plan_funding_sources_path(@plan), params: {
        funding_source: {
          description: "Freelance payment",
          expected_amount: "600.00",
          expected_date: "2026-07-15",
          kind: "income",
          expected_destination_asset_id: asset.id
        }
      }
    end

    source = Financial::Plan::FundingSource.order(:id).last
    assert_redirected_to finance_plan_path(@plan)

    assert_difference("Financial::Entry.count", 1) do
      post receive_finance_plan_funding_source_path(@plan, source), params: {
        funding_source: { amount: "575.00", entry_date: "2026-07-16" }
      }
    end

    assert_redirected_to finance_plan_path(@plan)
    assert_equal 600.to_d, source.reload.expected_amount
    assert_equal 575.to_d, source.actual_amount
    assert_equal "closed_with_variance", source.resolution
  end

  test "adds and applies a planned transaction while preserving the expectation" do
    category = Category.create!(account: @account, name: "Plan groceries")
    asset = Financial::Asset.create!(account: @account, name: "Spending checking", account_type: "checking", status: "active", opening_balance: 0)

    assert_difference("Financial::PlannedTransaction.count", 1) do
      post finance_plan_planned_transactions_path(@plan), params: {
        planned_transaction: {
          description: "Groceries",
          amount: "100.00",
          planned_for: "2026-07-15",
          due_date: "2026-07-15",
          kind: "outflow",
          importance: "essential",
          category_id: category.id,
          financial_account_id: asset.id
        }
      }
    end

    transaction = Financial::PlannedTransaction.order(:id).last
    assert_redirected_to finance_plan_path(@plan)

    assert_difference("Financial::Entry.count", 1) do
      patch apply_finance_planned_transaction_path(transaction), params: {
        planned_transaction: { amount: "92.00", entry_date: "2026-07-16" }
      }, headers: { "HTTP_REFERER" => finance_plan_url(@plan) }
    end

    assert_redirected_to finance_plan_path(@plan)
    assert_equal 100.to_d, transaction.reload.amount
    assert_equal "applied", transaction.execution_status
    assert_equal 92.to_d, transaction.financial_entry.amount

    get finance_plan_path(@plan)
    assert_select "tbody", text: /Paid 2026-07-16.*Late/m
  end

  test "undoes a skipped transaction and makes it editable, movable, and applicable again" do
    plan = @plan.becomes(Financial::Plan)
    asset = Financial::Asset.create!(account: @account, name: "Bill checking", account_type: "checking", status: "active", opening_balance: 500)
    transaction = plan.planned_transactions.create!(
      account: @account, category: categories(:one), financial_account: asset, description: "Skipped bill",
      amount: 25, due_date: plan.planned_for, status: "pending_to_pay"
    )
    referer = finance_plan_url(plan, order: "custom")
    headers = { "HTTP_REFERER" => referer }

    patch skip_finance_planned_transaction_path(transaction), headers: headers
    assert_equal "skipped", transaction.reload.execution_status
    assert_equal 0.to_d, Financial::Plan::Projection.for(plan).planned_consumption

    assert_no_difference("Financial::Entry.count") do
      patch undo_skip_finance_planned_transaction_path(transaction), headers: headers
    end
    assert_response :see_other
    assert_redirected_to referer
    assert transaction.reload.pending?
    assert_equal 25.to_d, Financial::Plan::Projection.for(plan).planned_consumption
    assert_equal plan.planned_for, transaction.due_date
    assert_equal 1, transaction.position

    patch finance_plan_planned_transaction_path(plan, transaction), params: { planned_transaction: { description: "Updated bill" } }
    assert_equal "Updated bill", transaction.reload.description

    patch move_finance_planned_transaction_path(transaction), params: { target_plan_id: income_events(:one).id }, headers: headers
    assert_equal income_events(:one).id, transaction.reload.income_event_id

    assert_difference("Financial::Entry.count", 1) do
      patch apply_finance_planned_transaction_path(transaction), headers: headers
    end
    assert_equal "applied", transaction.reload.execution_status
  end

  test "planned transaction index defaults to all and can show only unassigned" do
    plan = @plan.becomes(Financial::Plan)
    assigned = plan.planned_transactions.create!(
      account: @account, category: categories(:one), description: "Assigned electricity bill",
      amount: 25, due_date: plan.planned_for, status: "pending_to_pay"
    )
    unassigned = Financial::PlannedTransaction.create!(
      account: @account, category: categories(:one), description: "Unassigned internet bill",
      amount: 30, status: "pending_to_pay"
    )
    foreign_account = accounts(:two)
    Financial::PlannedTransaction.create!(
      account: foreign_account, category: Category.create!(account: foreign_account, name: "Other bills"),
      description: "Another household bill", amount: 40, status: "pending_to_pay"
    )

    get finance_planned_transactions_path

    assert_response :success
    assert_select "h1", text: "Planned transactions"
    assert_select "nav a[aria-current='page']", text: "All"
    assert_select "h2", text: assigned.description
    assert_select "h2", text: unassigned.description
    assert_select "h2", text: "Another household bill", count: 0
    assert_select "a[href='#{finance_plan_path(plan)}']", text: plan.name
    assert_select "form[action='#{move_finance_planned_transaction_path(assigned)}']", count: 0
    assert_select "form[action='#{move_finance_planned_transaction_path(unassigned)}'] button", text: "Assign"

    get finance_planned_transactions_path(filter: "unassigned")

    assert_response :success
    assert_select "nav a[aria-current='page']", text: "Unassigned"
    assert_select "h2", text: unassigned.description
    assert_select "h2", text: assigned.description, count: 0
    assert_select "h2", text: "Another household bill", count: 0

    get finance_plan_planned_transactions_path(plan)

    assert_response :success
    assert_select "h1", text: plan.name
    assert_select "h2", text: assigned.description
    assert_select "h2", text: unassigned.description, count: 0
  end

  test "restores a previously skipped unassigned transaction from its list" do
    transaction = Financial::PlannedTransaction.create!(
      account: @account, category: categories(:one), description: "Unassigned bill",
      amount: 25, execution_status: "skipped", status: "pending_to_pay"
    )
    undo_path = undo_skip_finance_planned_transaction_path(transaction)

    get finance_planned_transactions_path
    assert_select "form[action='#{undo_path}'] button", text: "Undo skip"

    patch undo_path
    assert_redirected_to finance_planned_transactions_path
    assert transaction.reload.pending?

    follow_redirect!
    assert_select "form[action='#{undo_path}']", count: 0
    assert_select "form[action='#{move_finance_planned_transaction_path(transaction)}'] button", text: "Assign"
  end

  test "cannot undo a skipped transaction from another account" do
    account = accounts(:two)
    transaction = Financial::PlannedTransaction.create!(
      account:, category: Category.create!(account:, name: "Bills"), description: "Other household bill",
      amount: 25, execution_status: "skipped", status: "pending_to_pay"
    )

    patch undo_skip_finance_planned_transaction_path(transaction)

    assert_response :not_found
    assert transaction.reload.skipped?
  end

  test "corrects an applied liability payment commitment without changing its actual entry" do
    asset = Financial::Asset.create!(account: @account, name: "Commitment checking", account_type: "checking", status: "active", opening_balance: 500)
    liability = Financial::Liability.create!(account: @account, name: "Commitment card", liability_type: "credit_card", status: "active", opening_balance: 125)
    transaction = Financial::PlannedTransaction.create!(
      account: @account,
      plan: @plan.becomes(Financial::Plan),
      description: "Pay commitment card",
      amount: 125,
      status: "pending_to_pay",
      financial_account: asset,
      financial_liability: liability
    )
    result = Financial::PlannedTransactions::ApplyService.call(planned_transaction: transaction)
    entry = result.entry

    patch finance_plan_planned_transaction_path(@plan, transaction), params: {
      planned_transaction: { commits_plan_funds: "1", description: "Changed history" }
    }

    assert_redirected_to finance_plan_path(@plan)
    assert transaction.reload.commits_plan_funds?
    assert_equal "Pay commitment card", transaction.description
    assert_equal 125.to_d, Financial::Plan::Projection.for(@plan).planned_consumption
    assert_equal "Pay commitment card", entry.reload.description
    assert_equal 125.to_d, entry.amount

    patch finance_plan_planned_transaction_path(@plan, transaction), params: {
      planned_transaction: { commits_plan_funds: "0" }
    }

    assert_not transaction.reload.commits_plan_funds?
    assert_equal 0.to_d, Financial::Plan::Projection.for(@plan).planned_consumption
  end

  test "does not edit commitments for non-applied transactions or finalized plans" do
    asset = Financial::Asset.create!(account: @account, name: "Locked checking", account_type: "checking", status: "active", opening_balance: 500)
    liability = Financial::Liability.create!(account: @account, name: "Locked card", liability_type: "credit_card", status: "active", opening_balance: 125)
    %w[cancelled skipped].each do |execution_status|
      transaction = Financial::PlannedTransaction.create!(
        account: @account,
        plan: @plan.becomes(Financial::Plan),
        description: "#{execution_status.humanize} payment",
        amount: 25,
        status: "pending_to_pay",
        execution_status: execution_status,
        financial_account: asset,
        financial_liability: liability
      )

      patch finance_plan_planned_transaction_path(@plan, transaction), params: {
        planned_transaction: { commits_plan_funds: "1" }
      }

      assert_not transaction.reload.commits_plan_funds?
      assert_equal "Only pending transactions or applied plan commitments can be edited", flash[:alert]
    end

    applied = Financial::PlannedTransaction.create!(
      account: @account,
      plan: @plan.becomes(Financial::Plan),
      description: "Applied payment",
      amount: 100,
      status: "pending_to_pay",
      financial_account: asset,
      financial_liability: liability
    )
    Financial::PlannedTransactions::ApplyService.call(planned_transaction: applied)
    @plan.update!(lifecycle_status: "closed")

    patch finance_plan_planned_transaction_path(@plan, applied), params: {
      planned_transaction: { commits_plan_funds: "1" }
    }

    assert_not applied.reload.commits_plan_funds?
    assert_equal "Plan must be active before changing planned transactions", flash[:alert]

    get finance_plan_path(@plan)
    assert_select "form[action='#{finance_plan_planned_transaction_path(@plan, applied)}']", count: 0
  end

  test "reserves an applied non-liability transaction without changing its actual entry" do
    category = Category.create!(account: @account, name: "Non-commitment expense")
    asset = Financial::Asset.create!(account: @account, name: "Expense checking", account_type: "checking", status: "active", opening_balance: 100)
    transaction = Financial::PlannedTransaction.create!(
      account: @account,
      plan: @plan.becomes(Financial::Plan),
      category: category,
      description: "Ordinary expense",
      amount: 25,
      status: "pending_to_pay",
      financial_account: asset
    )
    entry = Financial::PlannedTransactions::ApplyService.call(planned_transaction: transaction).entry

    patch finance_plan_planned_transaction_path(@plan, transaction), params: {
      planned_transaction: { commits_plan_funds: "1" }
    }

    assert transaction.reload.commits_plan_funds?
    assert_equal 25.to_d, entry.reload.amount
    assert_equal "Ordinary expense", entry.description
  end

  test "planned transaction form exposes expense or transfer with unified account routing" do
    asset = Financial::Asset.create!(account: @account, name: "Everyday cash", account_type: "checking", status: "active", opening_balance: 0)
    liability = Financial::Liability.create!(account: @account, name: "Rewards card", liability_type: "credit_card", status: "active", opening_balance: 0)

    get finance_plan_path(@plan)

    assert_select "#planned-transactions a", text: "Add planned transaction"
    assert_select "#planned-transactions select[name='planned_transaction[transaction_type]']", count: 0

    get new_finance_plan_planned_transaction_path(@plan)

    assert_response :success
    assert_select "select[name='planned_transaction[transaction_type]']" do
      assert_select "option[value='expense']", text: "Expense"
      assert_select "option[value='transfer']", text: "Transfer / payment"
    end
    assert_select "select[name='planned_transaction[source_selection]']" do
      assert_select "option[value='asset:#{asset.id}']"
      assert_select "option[value='liability:#{liability.id}']"
    end
    assert_select "[data-planned-transaction-form-target='destinationFields'] select[name='planned_transaction[destination_selection]']" do
      assert_select "option[value='asset:#{asset.id}']"
      assert_select "option[value='liability:#{liability.id}']"
    end
    assert_select "input[name='planned_transaction[due_date]'][type='date']"
    assert_select "input[name='planned_transaction[notes]']"
    assert_select "select[name='planned_transaction[kind]']", count: 0
    assert_select "select[name='planned_transaction[financial_account_id]']", count: 0
    assert_select "select[name='planned_transaction[financial_liability_id]']", count: 0
  end

  test "returns the editor frame and streams updated plan sections after save" do
    headers = { "Turbo-Frame" => "plan-editor" }
    get new_finance_plan_funding_source_path(@plan), headers: headers
    assert_response :success
    assert_select "turbo-frame#plan-editor h1", "Add funding source"

    post finance_plan_funding_sources_path(@plan), headers: headers, params: { editor: "1", funding_source: {
      description: "Panel funding", expected_amount: 35, expected_date: @plan.expected_date, kind: "income"
    } }
    assert_response :see_other
    follow_redirect! headers: headers
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=update][target=plan-workspace][method=morph]"
    assert_select "turbo-stream[action=update][target=plan-editor]"
    assert_includes response.body, "Panel funding"
  end

  test "from-scratch submissions return to the add action and keep transaction type on validation errors" do
    source = Financial::Asset.create!(account: @account, name: "Scratch checking", account_type: "checking", status: "active", opening_balance: 100)
    destination = Financial::Asset.create!(account: @account, name: "Scratch savings", account_type: "savings", status: "active", opening_balance: 0)
    fields = { description: "Move some cash", amount: "0", transaction_type: "transfer",
      source_selection: "asset:#{source.id}", destination_selection: "asset:#{destination.id}" }

    assert_no_difference "Financial::PlannedTransaction.count" do
      post finance_plan_planned_transactions_path(@plan), params: { editor: "1", order: "custom", planned_transaction: fields }
      assert_response :unprocessable_entity
      assert_select "select[name='planned_transaction[transaction_type]'] option[selected][value='transfer']"
      assert_select "input[name='planned_transaction[description]'][value='Move some cash']"
    end
    assert_difference "Financial::PlannedTransaction.count" do
      post finance_plan_planned_transactions_path(@plan), params: { editor: "1", order: "custom", planned_transaction: fields.merge(amount: "25") }
    end
    assert_redirected_to finance_plan_path(@plan, order: "custom", anchor: "plan-templates")
    assert_equal "transfer", Financial::PlannedTransaction.for_account(@account).find_by!(description: "Move some cash").kind
  end

  test "focused funding and expectation forms retain edits and focus their errors" do
    assert_no_difference "Financial::Plan::FundingSource.count" do
      get new_finance_plan_funding_source_path(@plan)
      assert_select "h1", text: "Add funding source"
      assert_select "input[name='funding_source[expected_amount]'][autofocus]"
      post finance_plan_funding_sources_path(@plan), params: { editor: "1", funding_source: {
        description: "Keep this funding draft", expected_amount: "0", expected_date: @plan.expected_date, kind: "income"
      } }
      assert_response :unprocessable_entity
      assert_select "[role=alert][autofocus]", text: /Expected amount/
      assert_select "input[name='funding_source[description]'][value='Keep this funding draft']"
    end

    transaction = @plan.becomes(Financial::Plan).planned_transactions.create!(account: @account,
      category: categories(:one), description: "Planned purchase", amount: 10, status: "pending_to_pay")
    get edit_finance_plan_planned_transaction_path(transaction.plan, transaction)
    assert_select "h1", text: "Edit expectation"
    patch finance_plan_planned_transaction_path(transaction.plan, transaction), params: {
      editor: "1", planned_transaction: { description: "Keep this transaction draft", amount: "0", category_id: categories(:two).id }
    }
    assert_response :unprocessable_entity
    assert_select "[role=alert][autofocus]", text: /Amount/
    assert_select "input[name='planned_transaction[description]'][value='Keep this transaction draft']"
    assert_select "select[name='planned_transaction[category_id]'] option[selected][value='#{categories(:two).id}']"
    assert_not_equal "Keep this transaction draft", transaction.reload.description
  end

  test "edits the category of pending expenses and card charges without creating actual entries" do
    plan = @plan.becomes(Financial::Plan)
    asset = Financial::Asset.create!(account: @account, name: "Category checking", account_type: "checking", status: "active", opening_balance: 100)
    card = Financial::Liability.create!(account: @account, name: "Category card", liability_type: "credit_card", status: "active")
    foreign_category = Category.create!(account: Account.create!(name: "Unrelated household"), name: "Private option")
    headers = { "Turbo-Frame" => "plan-editor" }

    [ { financial_account: asset }, { financial_liability: card } ].each do |route|
      transaction = plan.planned_transactions.create!(account: @account, category: categories(:one),
        description: "Planned purchase", amount: 10, status: "pending_to_pay", **route)
      get edit_finance_plan_planned_transaction_path(plan, transaction), headers: headers
      assert_response :success
      assert_select "turbo-frame#plan-editor select[name='planned_transaction[category_id]']" do
        assert_select "option[selected][value='#{categories(:one).id}']"
        assert_select "option[value='#{categories(:two).id}']"
        assert_select "option[value='#{foreign_category.id}']", count: 0
      end

      assert_no_difference "Financial::Entry.count" do
        patch finance_plan_planned_transaction_path(plan, transaction), headers: headers, params: {
          editor: "1", planned_transaction: { category_id: categories(:two).id, source_selection: transaction.source_selection }
        }
        assert_response :see_other
      end
      assert_equal categories(:two), transaction.reload.category
      assert_equal 10, transaction.amount
      assert transaction.pending?
    end
  end

  test "move selector shows the transaction's current plan by default" do
    category = Category.create!(account: @account, name: "Move selector category")
    transaction = Financial::PlannedTransaction.create!(
      account: @account,
      plan: @plan.becomes(Financial::Plan),
      description: "Assigned expense",
      amount: 20,
      category: category,
      kind: "outflow",
      status: "pending_to_pay"
    )

    get finance_plan_path(@plan)

    assert_response :success
    assert_select "form[action='#{move_finance_planned_transaction_path(transaction)}'] select[name='target_plan_id']" do
      assert_select "option[selected][value='#{@plan.id}']", text: @plan.description
      assert_select "option[value='']", text: "Unassigned"
    end
  end

  test "expense from a liability becomes a planned liability charge" do
    category = Category.create!(account: @account, name: "Planned utilities")
    liability = Financial::Liability.create!(account: @account, name: "Household card", liability_type: "credit_card", status: "active", opening_balance: 0)

    assert_difference("Financial::PlannedTransaction.count", 1) do
      post finance_plan_planned_transactions_path(@plan), params: {
        planned_transaction: {
          transaction_type: "expense",
          description: "Electric bill",
          amount: "80.00",
          planned_for: "2026-07-15",
          source_selection: "liability:#{liability.id}",
          destination_selection: "asset:999999",
          category_id: category.id
        }
      }
    end

    transaction = Financial::PlannedTransaction.order(:id).last
    assert_redirected_to finance_plan_path(@plan)
    assert_equal "liability_charge", transaction.kind
    assert_equal liability, transaction.financial_liability
    assert_nil transaction.financial_account
    assert_nil transaction.counterparty_financial_account
  end

  test "transfer from an asset to a liability becomes a planned liability payment" do
    asset = Financial::Asset.create!(account: @account, name: "Payment checking", account_type: "checking", status: "active", opening_balance: 0)
    liability = Financial::Liability.create!(account: @account, name: "Payment card", liability_type: "credit_card", status: "active", opening_balance: 0)

    assert_difference("Financial::PlannedTransaction.count", 1) do
      post finance_plan_planned_transactions_path(@plan), params: {
        planned_transaction: {
          transaction_type: "transfer",
          description: "Pay credit card",
          amount: "125.00",
          planned_for: "2026-07-15",
          source_selection: "asset:#{asset.id}",
          destination_selection: "liability:#{liability.id}",
          commits_plan_funds: "1"
        }
      }
    end

    transaction = Financial::PlannedTransaction.order(:id).last
    assert_redirected_to finance_plan_path(@plan)
    assert_equal "liability_payment", transaction.kind
    assert_equal asset, transaction.financial_account
    assert_equal liability, transaction.financial_liability
    assert_nil transaction.category
    assert transaction.commits_plan_funds?

    get finance_plan_path(@plan)
    assert_response :success
    assert_select "section[aria-labelledby='plan-results-title']", text: /Consumption.*\$125.00.*Actual \$0.00/m
    assert_select "tbody", text: /Pay credit card/
  end

  test "expense from an asset becomes a planned outflow" do
    category = Category.create!(account: @account, name: "Planned household")
    asset = Financial::Asset.create!(account: @account, name: "Expense checking", account_type: "checking", status: "active", opening_balance: 0)

    post finance_plan_planned_transactions_path(@plan), params: {
      planned_transaction: {
        transaction_type: "expense",
        description: "Groceries",
        amount: "95.00",
        planned_for: "2026-07-15",
        source_selection: "asset:#{asset.id}",
        category_id: category.id
      }
    }

    transaction = Financial::PlannedTransaction.order(:id).last
    assert_redirected_to finance_plan_path(@plan)
    assert_equal "outflow", transaction.kind
    assert_equal asset, transaction.financial_account
    assert_equal category, transaction.category
  end

  test "transfer between assets becomes a planned transfer" do
    source = Financial::Asset.create!(account: @account, name: "Transfer source", account_type: "checking", status: "active", opening_balance: 0)
    destination = Financial::Asset.create!(account: @account, name: "Transfer destination", account_type: "savings", status: "active", opening_balance: 0)

    post finance_plan_planned_transactions_path(@plan), params: {
      planned_transaction: {
        transaction_type: "transfer",
        description: "Move to savings",
        amount: "200.00",
        planned_for: "2026-07-15",
        source_selection: "asset:#{source.id}",
        destination_selection: "asset:#{destination.id}"
      }
    }

    transaction = Financial::PlannedTransaction.order(:id).last
    assert_redirected_to finance_plan_path(@plan)
    assert_equal "transfer", transaction.kind
    assert_equal source, transaction.financial_account
    assert_equal destination, transaction.counterparty_financial_account
    assert_nil transaction.category
  end

  test "legacy income event pages redirect to the same plan id" do
    get income_events_path
    assert_redirected_to finance_plans_path

    get income_event_path(@plan)
    assert_redirected_to finance_plan_path(@plan)

    get edit_income_event_path(@plan)
    assert_redirected_to edit_finance_plan_path(@plan)
  end

  test "edit form submits to the finance plan route and updates a migrated plan" do
    get edit_finance_plan_path(@plan)

    assert_response :success
    assert_select "form[action='#{finance_plan_path(@plan)}']" do
      assert_select "input[name='_method'][value='patch']"
    end

    patch finance_plan_path(@plan), params: {
      financial_plan: {
        name: "Updated migrated plan",
        planned_for: "2026-07-20",
        lifecycle_status: "active"
      }
    }

    assert_redirected_to finance_plan_path(@plan)
    updated_plan = Financial::Plan.find(@plan.id)
    assert_equal "Updated migrated plan", updated_plan.name
    assert_equal Date.new(2026, 7, 20), updated_plan.planned_for
  end

  test "edits a migrated loan plan without requiring obsolete income event loan routing" do
    legacy_loan_plan = IncomeEvent.new(
      account: @account,
      description: "Legacy loan plan",
      expected_date: Date.new(2026, 9, 1),
      expected_amount: 1_000,
      income_type: "loan",
      loan_amount: 1_000,
      status: "pending"
    )
    legacy_loan_plan.save!(validate: false)

    patch finance_plan_path(legacy_loan_plan), params: {
      financial_plan: {
        name: "Updated loan plan",
        planned_for: "2026-09-02",
        lifecycle_status: "active"
      }
    }

    assert_redirected_to finance_plan_path(legacy_loan_plan)
    assert_equal "Updated loan plan", Financial::Plan.find(legacy_loan_plan.id).name
  end

  test "edit can repair a migrated cross-account budget period" do
    other_account = Account.create!(name: "Other plan tenant")
    foreign_period = BudgetPeriod.create!(account: other_account, name: "Foreign period", start_date: Date.new(2026, 7, 1), end_date: Date.new(2026, 7, 31))
    @plan.update_column(:budget_period_id, foreign_period.id)

    patch finance_plan_path(@plan), params: {
      financial_plan: {
        name: "Repaired plan",
        planned_for: "2026-07-15",
        budget_period_id: "",
        lifecycle_status: "active"
      }
    }

    assert_redirected_to finance_plan_path(@plan)
    assert_nil Financial::Plan.find(@plan.id).budget_period
  end

  private

  def assert_plan_metrics(plan, funding:, consumption:, balance:, global_balance:)
    assert_select "article" do |cards|
      card = cards.find { |element| element.at_css("a[href='#{finance_plan_path(plan)}']") }
      assert card, "expected a plan card for #{plan.name}"
      text = card.text.squish
      assert_match(/Expected funding #{Regexp.escape(funding)}.*Planned consumption #{Regexp.escape(consumption)}.*Plan balance.*#{Regexp.escape(balance)}.*Global balance through this plan.*#{Regexp.escape(global_balance)}/, text)
    end
  end
end
