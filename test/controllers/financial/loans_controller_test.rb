require "test_helper"

class Financial::LoansControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @account = accounts(:one)
    sign_in_as(@user, @account)
  end

  teardown do
    Current.account = nil
    Current.session = nil
  end

  test "creates and displays a simulated loan without creating an entry" do
    assert_difference("Financial::Loan.count", 1) do
      assert_no_difference("Financial::Entry.count") do
        post finance_loans_path, params: {
          financial_loan: {
            name: "Car simulation",
            principal_amount: "10000",
            interest_rate: "12",
            number_of_payments: "24",
            payment_frequency: "monthly"
          }
        }
      end
    end

    loan = Financial::Loan.order(:id).last
    assert_redirected_to finance_loan_path(loan)

    get finance_loans_path
    assert_response :success
    assert_select "a[href='#{finance_loan_path(loan)}']", text: /Car simulation/
  end

  test "activates a loan without a plan on the selected receipt date" do
    liability = Financial::Liability.create!(account: @account, name: "Unplanned debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Unplanned cash", account_type: "checking", status: "active")
    loan = Financial::Loan.create!(account: @account, name: "Already received", principal_amount: 500, liability: liability, destination_asset: asset)
    received_on = Date.new(2026, 10, 30)

    get finance_loan_path(loan)
    assert_select "form[action='#{activate_finance_loan_path(loan)}']" do
      assert_select "select[name='plan_id']:not([required]) option[value='']", text: "No plan"
      assert_select "input[name='entry_date'][type='date'][required]"
    end

    assert_difference("Financial::Entry.count", 1) do
      assert_no_difference("Financial::Plan::FundingSource.count") do
        post activate_finance_loan_path(loan), params: { plan_id: "", entry_date: received_on.iso8601 }
      end
    end

    assert_redirected_to finance_loan_path(loan)
    entry = loan.entries.find_by!(entry_type: "loan_disbursement")
    assert_equal received_on, entry.entry_date
    assert_nil entry.income_event
    assert_nil entry.funding_source
    assert_equal 500.to_d, liability.current_balance
    assert_equal "active", loan.reload.lifecycle_status

    assert_no_difference("Financial::Entry.count") do
      post activate_finance_loan_path(loan), params: { plan_id: "", entry_date: Date.current.iso8601 }
    end
    assert_equal received_on, entry.reload.entry_date

    assert_difference("Financial::Entry.count", -1) do
      delete disbursement_finance_loan_path(loan)
    end
    assert_equal "simulated", loan.reload.lifecycle_status
  end

  test "records and reverses a dated disbursement fee without a plan" do
    liability = Financial::Liability.create!(account: @account, name: "Advance debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Advance cash", account_type: "checking", status: "active")
    category = Category.create!(account: @account, name: "Advance fees")
    loan = Financial::Loan.create!(account: @account, name: "Cash advance", principal_amount: 500, disbursement_fee_amount: 25, liability: liability, destination_asset: asset, interest_category: category)
    received_on = Date.new(2026, 10, 30)

    assert_difference("Financial::Entry.count", 2) do
      assert_no_difference("Financial::Plan::FundingSource.count") do
        post activate_finance_loan_path(loan), params: { entry_date: received_on.iso8601 }
      end
    end

    payout = loan.entries.find_by!(entry_type: "loan_disbursement")
    fee = loan.reload.disbursement_fee_entry
    assert_equal 475.to_d, payout.amount
    assert_equal 25.to_d, fee.amount
    assert_equal received_on, payout.entry_date
    assert_equal received_on, fee.entry_date
    assert_equal 500.to_d, loan.actual_balance

    assert_difference("Financial::Entry.count", -2) do
      delete disbursement_finance_loan_path(loan)
    end
    assert_equal "simulated", loan.reload.lifecycle_status
    assert_equal 0.to_d, liability.current_balance
  end

  test "records the selected receipt date while linking a loan to a plan" do
    liability = Financial::Liability.create!(account: @account, name: "Planned debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Planned cash", account_type: "checking", status: "active")
    plan = Financial::Plan.create!(account: @account, name: "Borrowing plan", planned_for: Date.new(2026, 11, 15), expected_amount: 1)
    loan = Financial::Loan.create!(account: @account, name: "Planned borrowing", principal_amount: 500, liability: liability, destination_asset: asset)

    post activate_finance_loan_path(loan), params: { plan_id: plan.id, entry_date: "2026-11-03" }

    assert_redirected_to finance_loan_path(loan)
    entry = loan.entries.find_by!(entry_type: "loan_disbursement")
    assert_equal Date.new(2026, 11, 3), entry.entry_date
    assert_equal plan.id, entry.income_event_id
    assert_equal plan.planned_for, entry.funding_source.expected_date
    assert_equal "received", entry.funding_source.resolution
  end

  test "rejects an invalid receipt date without activating the loan" do
    liability = Financial::Liability.create!(account: @account, name: "Invalid date debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Invalid date cash", account_type: "checking", status: "active")
    loan = Financial::Loan.create!(account: @account, name: "Invalid date loan", principal_amount: 500, liability: liability, destination_asset: asset)

    assert_no_difference("Financial::Entry.count") do
      post activate_finance_loan_path(loan), params: { entry_date: "not-a-date" }
    end

    assert_equal "simulated", loan.reload.lifecycle_status
    assert_match(/valid disbursement date/, flash[:alert])
  end

  test "activates from an existing bill charge without duplicating debt or changing its date" do
    liability = Financial::Liability.create!(account: @account, name: "Bill loan debt", liability_type: "personal_credit", status: "active")
    category = Category.create!(account: @account, name: "Electricity")
    expense = Financial::Entry.create!(account: @account, financial_liability: liability, category: category, entry_type: "liability_charge", entry_date: Date.new(2026, 10, 30), amount: 500, description: "Electricity bill")
    loan = Financial::Loan.create!(account: @account, name: "Electricity loan", principal_amount: 500, liability: liability)

    get finance_loan_path(loan)
    assert_select "form[action='#{activate_finance_loan_path(loan)}'] select[name='expense_id'] option[value='#{expense.id}']"

    assert_no_difference("Financial::Entry.count") do
      post activate_finance_loan_path(loan), params: { activation_kind: "existing_expense", expense_id: expense.id }
    end

    assert_redirected_to finance_loan_path(loan)
    assert_equal "active", loan.reload.lifecycle_status
    assert_equal expense.id, loan.activation_expense_entry_id
    assert_equal loan.id, expense.reload.financial_loan_id
    assert_equal Date.new(2026, 10, 30), expense.entry_date
    assert_equal 500.to_d, loan.actual_balance
    assert_equal 500.to_d, liability.current_balance
    assert_not loan.entries.where(entry_type: "loan_disbursement").exists?

    assert_no_difference("Financial::Entry.count") do
      post activate_finance_loan_path(loan), params: { entry_date: Date.current.iso8601 }
    end
    assert_match(/already activated with a bill expense/, flash[:alert])

    assert_no_difference("Financial::Entry.count") do
      delete finance_entry_path(expense)
    end
    assert_redirected_to finance_entry_path(expense)
    assert_match(/Undo the loan activation/, flash[:alert])

    assert_no_difference("Financial::Entry.count") do
      delete disbursement_finance_loan_path(loan)
    end
    assert_equal "simulated", loan.reload.lifecycle_status
    assert_nil expense.reload.financial_loan_id
    assert_equal 500.to_d, liability.current_balance
  end

  test "creates a dated bill charge when activating a loan that paid a service directly" do
    liability = Financial::Liability.create!(account: @account, name: "Direct bill debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Unused destination", account_type: "checking", status: "active")
    category = Category.create!(account: @account, name: "Direct bill utilities")
    loan = Financial::Loan.create!(account: @account, name: "Utility loan", principal_amount: 750, liability: liability, destination_asset: asset)

    assert_difference("Financial::Entry.count", 1) do
      post activate_finance_loan_path(loan), params: { activation_kind: "new_expense", category_id: category.id, description: "Power bill", entry_date: "2026-10-25" }
    end

    assert_redirected_to finance_loan_path(loan)
    assert_equal "active", loan.reload.lifecycle_status
    assert_nil loan.destination_asset
    entry = loan.activation_expense_entry
    assert_equal "liability_charge", entry.entry_type
    assert_equal Date.new(2026, 10, 25), entry.entry_date
    assert_equal category, entry.category
    assert_equal 750.to_d, entry.amount
    assert_equal 750.to_d, liability.current_balance
    assert_not loan.entries.where(entry_type: "loan_disbursement").exists?

    assert_not entry.update(amount: 700)
    entry.reload
    other_liability = Financial::Liability.create!(account: @account, name: "Other direct bill debt", liability_type: "personal_credit", status: "active")
    assert_not loan.update(liability: other_liability)
  end

  test "preserves the activation expense when editing and reopening a paid loan" do
    liability = Financial::Liability.create!(account: @account, name: "Bill lender", liability_type: "personal_credit", status: "active")
    other_liability = Financial::Liability.create!(account: @account, name: "Other lender", liability_type: "personal_credit", status: "active")
    category = Category.create!(account: @account, name: "Paid loan utilities")
    loan = Financial::Loan.create!(account: @account, name: "Bill loan", principal_amount: 500, liability: liability)

    post activate_finance_loan_path(loan), params: { activation_kind: "new_expense", category_id: category.id, description: "Power bill", entry_date: "2026-10-25" }
    patch status_finance_loan_path(loan), params: { lifecycle_status: "paid" }
    assert_equal "paid", loan.reload.lifecycle_status
    expense = loan.activation_expense_entry

    patch finance_loan_path(loan), params: { financial_loan: { liability_id: other_liability.id } }
    assert_response :unprocessable_entity
    assert_equal liability.id, loan.reload.liability_id

    patch finance_loan_path(loan), params: { financial_loan: { principal_amount: 600 } }
    assert_response :unprocessable_entity
    assert_equal 500.to_d, loan.reload.principal_amount

    patch finance_loan_path(loan), params: { financial_loan: { notes: "Paid in full" } }
    assert_redirected_to finance_loan_path(loan)
    assert_equal "Paid in full", loan.reload.notes

    patch status_finance_loan_path(loan), params: { lifecycle_status: "active" }
    assert_equal "active", loan.reload.lifecycle_status
    assert_equal expense.id, loan.activation_expense_entry_id
    assert_equal 500.to_d, loan.actual_balance
  end

  test "rejects a bill charge for a different amount" do
    liability = Financial::Liability.create!(account: @account, name: "Mismatch debt", liability_type: "personal_credit", status: "active")
    category = Category.create!(account: @account, name: "Mismatch bill")
    expense = Financial::Entry.create!(account: @account, financial_liability: liability, category: category, entry_type: "liability_charge", entry_date: Date.current, amount: 400, description: "Partial bill")
    loan = Financial::Loan.create!(account: @account, name: "Full bill loan", principal_amount: 500, liability: liability)

    post activate_finance_loan_path(loan), params: { activation_kind: "existing_expense", expense_id: expense.id }

    assert_equal "simulated", loan.reload.lifecycle_status
    assert_nil expense.reload.financial_loan_id
    assert_match(/full principal/, flash[:alert])
  end

  test "rejects direct bill activation with a configured payout fee" do
    liability = Financial::Liability.create!(account: @account, name: "Bill debt with fee", liability_type: "personal_credit", status: "active")
    category = Category.create!(account: @account, name: "Bill fees")
    loan = Financial::Loan.create!(account: @account, name: "Bill loan with fee", principal_amount: 500, disbursement_fee_amount: 25, liability: liability)

    assert_no_difference("Financial::Entry.count") do
      post activate_finance_loan_path(loan), params: { activation_kind: "new_expense", category_id: category.id, description: "Power bill", entry_date: "2026-10-25" }
    end

    assert_equal "simulated", loan.reload.lifecycle_status
    assert_match(/remove the withdrawal \/ transfer fee/i, flash[:alert])
  end

  test "shows installment payment progress on the loan list" do
    loan = Financial::Loan.create!(account: @account, name: "Progress loan", principal_amount: 300)
    3.times do |index|
      Financial::Loan::Installment.create!(
        account: @account,
        financial_loan: loan,
        installment_number: index + 1,
        due_date: Date.current + index.months,
        expected_amount: 100,
        expected_principal: 100,
        expected_interest: 0,
        resolution: index.zero? ? "paid" : "scheduled"
      )
    end

    get finance_loans_path

    assert_response :success
    assert_select "[role='progressbar'][aria-valuenow='1'][aria-valuemax='3'][aria-label='Payment progress for Progress loan']"
    assert_select "span", text: "1 of 3 payments made"
    assert_select "span", text: "33%"
  end

  test "filters loans by status and sorts them" do
    simulated = Financial::Loan.create!(account: @account, name: "Small simulation", principal_amount: 100, lifecycle_status: "simulated")
    pending = Financial::Loan.create!(account: @account, name: "Pending loan", principal_amount: 300, lifecycle_status: "active", liability: Financial::Liability.create!(account: @account, name: "Pending debt", liability_type: "personal_credit", status: "active"), destination_asset: Financial::Asset.create!(account: @account, name: "Loan cash", account_type: "checking", status: "active"))
    paid = Financial::Loan.create!(account: @account, name: "Paid loan", principal_amount: 200, lifecycle_status: "paid")
    completed = Financial::Loan.create!(account: @account, name: "Completed active loan", principal_amount: 250, lifecycle_status: "active", liability: pending.liability, destination_asset: pending.destination_asset)
    Financial::Loan::Installment.create!(account: @account, financial_loan: completed, installment_number: 1, due_date: Date.current, expected_amount: 250, expected_principal: 250, expected_interest: 0, resolution: "paid")

    get finance_loans_path(status: "active")

    assert_response :success
    assert_select "a[aria-current='page']", text: "Pending"
    assert_select "article[data-loan-id='#{pending.id}']", count: 1
    assert_select "article[data-loan-id='#{completed.id}']", count: 0
    assert_select "article[data-loan-id='#{simulated.id}']", count: 0
    assert_select "article[data-loan-id='#{paid.id}']", count: 0

    get finance_loans_path(status: "paid")

    assert_select "article[data-loan-id='#{completed.id}']" do
      assert_select "span", text: "Paid"
    end
    assert_select "article[data-loan-id='#{paid.id}']", count: 1
    assert_select "article[data-loan-id='#{pending.id}']", count: 0

    get finance_loans_path(sort: "amount_desc")

    assert_equal [ pending.id, completed.id, paid.id, simulated.id ], css_select("article[data-loan-id]").map { |article| article["data-loan-id"].to_i }
  end

  test "creates a simulated loan with an annual interest rate above one thousand percent" do
    assert_difference("Financial::Loan.count", 1) do
      post finance_loans_path, params: {
        financial_loan: {
          name: "High-interest simulation",
          principal_amount: "2000",
          interest_rate: "1200",
          number_of_payments: "6",
          payment_frequency: "quincenal"
        }
      }
    end

    loan = Financial::Loan.order(:id).last
    assert_redirected_to finance_loan_path(loan)
    assert_equal 1200.to_d, loan.interest_rate
  end

  test "creates a simulated loan without an arbitrary interest rate ceiling" do
    assert_difference("Financial::Loan.count", 1) do
      post finance_loans_path, params: {
        financial_loan: {
          name: "Very high-interest simulation",
          principal_amount: "2000",
          interest_rate: "100000"
        }
      }
    end

    loan = Financial::Loan.order(:id).last
    assert_redirected_to finance_loan_path(loan)
    assert_equal 100_000.to_d, loan.interest_rate
  end

  test "loan edit form uses finance routes and updates the simulation" do
    loan = Financial::Loan.create!(account: @account, name: "Editable loan", principal_amount: 500, lifecycle_status: "simulated")

    get edit_finance_loan_path(loan)
    assert_response :success
    assert_select "form[action='#{finance_loan_path(loan)}']" do
      assert_select "input[name='_method'][value='patch']"
    end

    patch finance_loan_path(loan), params: {
      financial_loan: { name: "Updated loan", principal_amount: "500" }
    }

    assert_redirected_to finance_loan_path(loan)
    assert_equal "Updated loan", loan.reload.name
  end

  test "loan form exposes the different payment position selector" do
    loan = Financial::Loan.create!(account: @account, name: "Position form loan", principal_amount: 500, lifecycle_status: "simulated")

    get edit_finance_loan_path(loan)

    assert_response :success
    assert_select "select[name='financial_loan[different_payment_position]']" do
      assert_select "option[value='beginning']", text: "Beginning"
      assert_select "option[value='final']", text: "Final", selected: true
    end
  end

  test "creates exact-payment terms and infers the annual rate" do
    post finance_loans_path, params: {
      financial_loan: {
        name: "Known payments",
        principal_amount: "2000",
        repayment_basis: "payment_amounts",
        number_of_payments: "2",
        payment_frequency: "monthly",
        payment_amount: "1165"
      }
    }

    loan = Financial::Loan.order(:id).last
    assert_redirected_to finance_loan_path(loan)
    assert_equal "payment_amounts", loan.repayment_basis
    assert loan.interest_rate_estimated?
    assert_equal 129.781.to_d, loan.interest_rate
  end

  test "creates exact-payment terms with a beginning different payment" do
    post finance_loans_path, params: {
      financial_loan: {
        name: "Beginning payment loan",
        principal_amount: "1000",
        repayment_basis: "payment_amounts",
        number_of_payments: "3",
        payment_frequency: "monthly",
        payment_amount: "400",
        different_payment_amount: "350",
        different_payment_position: "beginning"
      }
    }

    loan = Financial::Loan.order(:id).last
    assert_redirected_to finance_loan_path(loan)
    assert_equal "beginning", loan.different_payment_position
    assert_equal 350.to_d, loan.different_payment_amount
  end

  test "explains the minimum beginning payment when the configured amount is invalid" do
    post finance_loans_path, params: {
      financial_loan: {
        name: "Invalid beginning payment loan",
        principal_amount: "5000",
        repayment_basis: "payment_amounts",
        number_of_payments: "6",
        payment_frequency: "monthly",
        payment_amount: "1311",
        different_payment_amount: "50",
        different_payment_position: "beginning"
      }
    }

    assert_response :unprocessable_entity
    assert_select "p", text: /Installment 1 payment of 50.*estimated accrued interest.*enter at least/
  end

  test "shows an actionable schedule alert for a legacy invalid payment stream" do
    loan = Financial::Loan.create!(account: @account, name: "Legacy invalid loan", principal_amount: 5_000, repayment_basis: "payment_amounts", number_of_payments: 6, payment_frequency: "monthly", payment_amount: 1_311, lifecycle_status: "simulated")
    loan.update_columns(different_payment_amount: 50, different_payment_position: "beginning")

    post finance_loan_schedule_path(loan), params: { first_payment_date: "2026-09-15" }

    assert_redirected_to finance_loan_path(loan)
    assert_match(/Installment 1 payment of 50.*estimated accrued interest.*enter at least/, flash[:alert])
  end

  test "creates a schedule through the nested schedule resource" do
    loan = Financial::Loan.create!(
      account: @account,
      name: "Scheduled loan",
      principal_amount: 2_000,
      repayment_basis: "payment_amounts",
      interest_rate: 129.781,
      number_of_payments: 2,
      payment_frequency: "monthly",
      payment_amount: 1_165
    )

    post finance_loan_schedule_path(loan), params: { start_date: "2026-08-01" }

    assert_redirected_to finance_loan_path(loan)
    assert_equal [ 1_165.to_d, 1_165.to_d ], loan.installments.order(:installment_number).pluck(:expected_amount)
  end

  test "planning an installment reserves its payment from the selected plan" do
    liability = Financial::Liability.create!(account: @account, name: "Reserved installment debt", liability_type: "personal_credit", status: "active")
    asset = Financial::Asset.create!(account: @account, name: "Reserved installment cash", account_type: "checking", status: "active")
    plan = Financial::Plan.create!(account: @account, name: "Reserved installment plan", planned_for: Date.current, expected_amount: 1)
    loan = Financial::Loan.create!(account: @account, name: "Reserved installment loan", principal_amount: 500, liability: liability, destination_asset: asset, lifecycle_status: "active")
    installment = Financial::Loan::Installment.create!(account: @account, financial_loan: loan, installment_number: 1, due_date: Date.current, expected_amount: 250, expected_principal: 250, expected_interest: 0)

    post finance_loan_installment_plan_path(loan, installment), params: { plan_id: plan.id, financial_account_id: asset.id }

    assert_redirected_to finance_loan_path(loan)
    transaction = installment.reload.planned_transaction
    assert_equal "liability_payment", transaction.kind
    assert transaction.commits_plan_funds?
    assert_equal 250.to_d, Financial::Plans::Overview.for(Financial::Plan.where(id: plan.id)).planned_consumption
  end

  test "creates a schedule with a different beginning payment" do
    loan = Financial::Loan.create!(
      account: @account,
      name: "Beginning scheduled loan",
      principal_amount: 1_000,
      repayment_basis: "payment_amounts",
      interest_rate: 0,
      number_of_payments: 3,
      payment_frequency: "monthly",
      payment_amount: 400,
      different_payment_amount: 350,
      different_payment_position: "beginning"
    )

    post finance_loan_schedule_path(loan), params: { start_date: "2026-08-01" }

    assert_redirected_to finance_loan_path(loan)
    assert_equal [ 350.to_d, 400.to_d, 400.to_d ], loan.installments.order(:installment_number).pluck(:expected_amount)
  end

  test "shows the different payment position on the loan page" do
    loan = Financial::Loan.create!(
      account: @account,
      name: "Position display loan",
      principal_amount: 1_000,
      repayment_basis: "payment_amounts",
      interest_rate: 0,
      number_of_payments: 3,
      payment_frequency: "monthly",
      payment_amount: 400,
      different_payment_amount: 350,
      different_payment_position: "beginning"
    )

    get finance_loan_path(loan)

    assert_response :success
    assert_select "body", text: /Different payment: \$350\.00 at the beginning position/
  end

  test "deletes a pending planned installment from the loan page" do
    liability = Financial::Liability.create!(account: @account, name: "Replanned loan debt", liability_type: "personal_credit", status: "active", opening_balance: 500)
    asset = Financial::Asset.create!(account: @account, name: "Replanned loan cash", account_type: "checking", status: "active", opening_balance: 500)
    plan = Financial::Plan.create!(account: @account, name: "Wrong loan plan", planned_for: Date.current, expected_amount: 1)
    loan = Financial::Loan.create!(account: @account, name: "Miscalculated loan", principal_amount: 500, liability: liability, destination_asset: asset, lifecycle_status: "active")
    transaction = Financial::PlannedTransaction.create!(account: @account, plan: plan, description: "Wrong installment", amount: 500, kind: "liability_payment", status: "pending_to_pay", financial_account: asset, financial_liability: liability)
    installment = Financial::Loan::Installment.create!(account: @account, financial_loan: loan, planned_transaction: transaction, installment_number: 1, due_date: Date.current, expected_amount: 500, expected_principal: 500, expected_interest: 0)

    get finance_loan_path(loan)

    assert_select "a[href='#{finance_loan_installment_plan_path(loan, installment)}'][aria-label='Delete planned installment']"

    assert_difference("Financial::PlannedTransaction.count", -1) do
      delete finance_loan_installment_plan_path(loan, installment)
    end

    assert_redirected_to finance_loan_path(loan)
    assert_nil installment.reload.planned_transaction
  end

  test "deletes paid records while preserving the installment for replanning" do
    liability = Financial::Liability.create!(account: @account, name: "Mistaken loan debt", liability_type: "personal_credit", status: "active", opening_balance: 0)
    asset = Financial::Asset.create!(account: @account, name: "Mistaken loan cash", account_type: "checking", status: "active", opening_balance: 2_000)
    category = Category.create!(account: @account, name: "Mistaken loan interest")
    plan = Financial::Plan.create!(account: @account, name: "Mistaken loan plan", planned_for: Date.current, expected_amount: 1)
    loan = Financial::Loan.create!(account: @account, liability: liability, destination_asset: asset, interest_category: category, name: "Mistaken loan", principal_amount: 1_000)
    Financial::Loans::ActivateService.call(loan: loan, plan: plan)
    installment = Financial::Loan::Installment.create!(account: @account, financial_loan: loan, installment_number: 1, due_date: Date.current, expected_amount: 550, expected_principal: 500, expected_interest: 50)
    planned = Financial::Loans::PlanInstallmentService.call(installment: installment, plan: plan, source_account: asset).planned_transaction
    Financial::Loans::ApplyInstallmentPayment.call(installment: installment, total: 550, interest: 50, entry_date: Date.current)
    Financial::Loan::Installment.create!(account: @account, financial_loan: loan, installment_number: 2, due_date: Date.current + 1.month, expected_amount: 500, expected_principal: 500, expected_interest: 0)

    get finance_loan_path(loan)
    assert_select "button[aria-label='Delete payment records'][data-action='dialog#open']", count: 1
    assert_select "button[aria-label='Delete installment']", count: 0
    assert_select "dialog#delete-installment-#{installment.id}" do
      assert_select "form[action='#{history_finance_loan_installment_path(loan, installment)}']"
      assert_select "p", text: /installment remains available to plan again/i
    end
    assert_select "a[href='#{disbursement_finance_loan_path(loan)}'][data-turbo-confirm*='actual payout and any associated fee or borrowed funding source']"

    assert_no_difference("Financial::Plan::FundingSource.count") do
      delete disbursement_finance_loan_path(loan)
    end
    assert_match(/undo installment payments/i, flash[:alert])

    assert_difference("Financial::Entry.count", -2) do
      assert_difference("Financial::PlannedTransaction.count", -1) do
        assert_no_difference("Financial::Loan::Installment.count") do
          delete history_finance_loan_installment_path(loan, installment)
        end
      end
    end
    assert_redirected_to finance_loan_path(loan)
    assert_not Financial::PlannedTransaction.exists?(planned.id)
    assert_equal "scheduled", installment.reload.resolution
    assert_nil installment.payment_entry
    assert_nil installment.interest_entry
    assert_nil installment.planned_transaction

    replanned = Financial::Loans::PlanInstallmentService.call(installment: installment, plan: plan, source_account: asset)
    assert replanned.success?
    delete finance_loan_installment_plan_path(loan, installment)

    assert_difference("Financial::Entry.count", -1) do
      assert_difference("Financial::Plan::FundingSource.count", -1) do
        delete disbursement_finance_loan_path(loan)
      end
    end
    assert_equal "simulated", loan.reload.lifecycle_status

    get finance_loan_path(loan)
    assert_select "a[href='#{finance_loan_path(loan)}'][data-turbo-confirm*='Delete this loan']"

    assert_difference("Financial::Loan.count", -1) do
      delete finance_loan_path(loan)
    end
    assert_redirected_to finance_loans_path
  end

  test "records a categorized installment payment through the nested payment resource" do
    interest_category = Category.create!(account: @account, name: "Loan interest request")
    liability = Financial::Liability.create!(account: @account, name: "Request loan", liability_type: "personal_credit", status: "active", opening_balance: 2_000)
    asset = Financial::Asset.create!(account: @account, name: "Request checking", account_type: "checking", status: "active", opening_balance: 2_000)
    plan = Financial::Plan.create!(account: @account, name: "Request payment plan", planned_for: Date.current, expected_amount: 1)
    loan = Financial::Loan.create!(account: @account, name: "Request loan", principal_amount: 2_000, liability: liability, destination_asset: asset, interest_category: interest_category, lifecycle_status: "active")
    transaction = Financial::PlannedTransaction.create!(account: @account, plan: plan, description: "Request installment", amount: 1_165, kind: "liability_payment", status: "pending_to_pay", financial_account: asset, financial_liability: liability)
    installment = Financial::Loan::Installment.create!(account: @account, financial_loan: loan, planned_transaction: transaction, installment_number: 1, due_date: Date.current, expected_amount: 1_165, expected_principal: 1_000, expected_interest: 165)

    post finance_loan_installment_payment_path(loan, installment), params: {
      installment_payment: { total: "1165", interest: "165", entry_date: Date.current }
    }

    assert_redirected_to finance_loan_path(loan)
    assert_equal "paid", installment.reload.resolution
    assert_equal 165.to_d, installment.interest_entry.amount
    assert_equal 1_165.to_d, installment.payment_entry.amount
  end

  test "allows correcting a paid contractual due date while preserving the actual payment" do
    category = Category.create!(account: @account, name: "Paid correction category")
    liability = Financial::Liability.create!(account: @account, name: "Paid correction loan", liability_type: "personal_credit", status: "active", opening_balance: 0)
    asset = Financial::Asset.create!(account: @account, name: "Paid correction checking", account_type: "checking", status: "active", opening_balance: 1_000)
    plan = Financial::Plan.create!(account: @account, name: "Paid correction plan", planned_for: Date.new(2026, 9, 1), expected_amount: 100)
    loan = Financial::Loan.create!(account: @account, liability: liability, destination_asset: asset, name: "Paid correction loan", principal_amount: 100, lifecycle_status: "active")
    planned = Financial::PlannedTransaction.create!(account: @account, plan: plan, category: category, financial_account: asset, description: "Paid correction installment", amount: 100, planned_for: Date.new(2026, 9, 15), due_date: Date.new(2026, 9, 15), kind: "liability_payment", importance: "essential", execution_status: "pending", status: "pending_to_pay")
    installment = Financial::Loan::Installment.create!(account: @account, financial_loan: loan, installment_number: 1, due_date: Date.new(2026, 9, 15), expected_amount: 100, expected_principal: 100, expected_interest: 0, planned_transaction: planned)
    payment = Financial::Loans::ApplyInstallmentPayment.call(installment: installment, total: 100, interest: 0, entry_date: Date.new(2026, 9, 10)).entry

    get finance_loan_path(loan)

    assert_response :success
    assert_select "form[action='#{finance_loan_installment_path(loan, installment)}']"
    assert_select "input[name='installment[due_date]'][value='2026-09-15']"
    assert_select "form[data-turbo-confirm*='impact summary']"
    assert_select "body", text: /Paid installment: this changes only the contractual due date.*actual payment\/application date \(2026-09-10\).*accounting history remain unchanged/

    patch finance_loan_installment_path(loan, installment), params: {
      installment: { due_date: "2026-09-20" }
    }

    assert_redirected_to finance_loan_path(loan)
    assert_equal "Installment due date updated", flash[:notice]
    assert_equal Date.new(2026, 9, 20), installment.reload.due_date
    assert_equal Date.new(2026, 9, 10), payment.reload.entry_date
    assert_equal 100.to_d, payment.amount
    assert_equal "applied", planned.reload.execution_status
    assert_equal Date.new(2026, 9, 15), planned.due_date
  end
end
