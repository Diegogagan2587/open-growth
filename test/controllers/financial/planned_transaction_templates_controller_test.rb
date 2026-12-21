require "test_helper"

class Financial::PlannedTransactionTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @plan = Financial::Plan.create!(account: @account, name: "Next quincena", planned_for: Date.new(2026, 12, 31), expected_amount: 100)
    @source = Financial::Account.create!(account: @account, name: "Template checking", account_type: "checking", account_group: "asset", opening_balance: 500)
    @destination = Financial::Account.create!(account: @account, name: "Template savings", account_type: "savings", account_group: "asset", opening_balance: 0)
    sign_in_as users(:one), @account
  end

  test "creates and edits a transfer template without a frequency and protects household ownership" do
    assert_difference "Financial::PlannedTransaction::Template.count" do
      post finance_planned_transaction_templates_path, params: { planned_transaction: transfer_fields }
    end
    assert_redirected_to finance_planned_transaction_templates_path
    template = Financial::PlannedTransaction::Template.for_account(@account).sole
    assert_equal "transfer", template.kind
    assert_equal @destination.id, template.counterparty_financial_account_id

    patch finance_planned_transaction_template_path(template), params: { planned_transaction: transfer_fields.merge(amount: "26.15") }
    assert_redirected_to finance_planned_transaction_templates_path
    assert_equal 26.15.to_d, template.reload.amount

    sign_in_as users(:two), accounts(:two)
    get edit_finance_planned_transaction_template_path(template)
    assert_response :not_found
  end

  test "reviews and confirms a template as a pending movement exactly once per submission" do
    template = create_template
    get finance_plan_path(@plan)
    assert_select "a", text: "Use template", count: 0
    assert_select "a", text: "Add planned transaction"
    get new_finance_plan_planned_transaction_path(@plan, from: "template")
    assert_select "a", text: "Use template"
    assert_no_difference [ "Financial::PlannedTransaction.count", "Financial::Entry.count" ] do
      get new_finance_plan_planned_transaction_path(@plan, template_id: template.id)
      assert_response :success
    end
    assert_select "input[name='planned_transaction[due_date]'][value='2026-12-31']"
    token = css_select("input[name='template_confirmation_key']").sole["value"]
    assert_difference "Financial::PlannedTransaction.count", 1 do
      assert_no_difference "Financial::Entry.count" do
        2.times do
          post finance_plan_planned_transactions_path(@plan), params: {
            template_id: template.id, template_confirmation_key: token,
            planned_transaction: transfer_fields.merge(amount: "31.20", due_date: "2027-01-02")
          }
          assert_redirected_to finance_plan_path(@plan, anchor: "plan-templates")
        end
      end
    end
    transaction = @plan.planned_transactions.sole
    assert_equal template.id, transaction.planned_transaction_template_id
    assert_equal 31.20.to_d, transaction.amount
    assert_equal "pending", transaction.execution_status
    assert_equal 25.50.to_d, template.reload.amount
    get new_finance_plan_planned_transaction_path(@plan, from: "template")
    assert_select "a", text: "Add another"

    delete finance_planned_transaction_template_path(template)
    assert_redirected_to finance_planned_transaction_templates_path
    assert_nil transaction.reload.planned_transaction_template_id
    assert_equal 31.20.to_d, transaction.amount
  end

  test "starts a template from an existing planned transaction with the same values" do
    transaction = @plan.planned_transactions.create!(account: @account, description: "Move funds", amount: 41,
      financial_account_id: @source.id, counterparty_financial_account_id: @destination.id, status: "pending_to_pay")

    @plan.update!(lifecycle_status: "closed")
    get finance_plan_path(@plan)
    assert_select "a", text: "Save as template"

    get new_finance_planned_transaction_template_path(source_transaction_id: transaction.id, plan_id: @plan.id)
    assert_response :success
    assert_select "input[name='planned_transaction[description]'][value='Move funds']"
    assert_select "select[name='planned_transaction[destination_selection]'] option[selected][value='asset:#{@destination.id}']"
  end

  test "copies all four transaction routes and projects only expenses and reserved funds" do
    category = categories(:one)
    liability = Financial::Account.create!(account: @account, name: "Template card", account_type: "credit_card", account_group: "liability", opening_balance: 50)
    routes = {
      "outflow" => [ "expense", "asset:#{@source.id}", nil, category.id, "0" ],
      "liability_charge" => [ "expense", "liability:#{liability.id}", nil, category.id, "0" ],
      "transfer" => [ "transfer", "asset:#{@source.id}", "asset:#{@destination.id}", nil, "0" ],
      "liability_payment" => [ "transfer", "asset:#{@source.id}", "liability:#{liability.id}", nil, "1" ]
    }

    assert_no_difference "Financial::Entry.count" do
      routes.each do |kind, (type, source, destination, category_id, reserve)|
        fields = { description: kind, amount: "20.00", transaction_type: type, source_selection: source,
          destination_selection: destination, category_id: category_id, commits_plan_funds: reserve }
        post finance_planned_transaction_templates_path, params: { planned_transaction: fields }
        assert_redirected_to finance_planned_transaction_templates_path
        template = Financial::PlannedTransaction::Template.for_account(@account).find_by!(description: kind)
        assert_equal kind, template.kind

        confirm_template(template, fields)
        assert_redirected_to finance_plan_path(@plan, anchor: "plan-templates")
        assert_equal kind, @plan.planned_transactions.find_by!(planned_transaction_template: template).kind
      end
    end
    assert_equal 60.to_d, Financial::Plan::Projection.for(@plan.reload).planned_consumption
  end

  test "shows templates in successive plans and tracks movement rather than template usage history" do
    template = create_template
    next_plan = Financial::Plan.create!(account: @account, name: "Following quincena", planned_for: @plan.planned_for + 15.days, expected_amount: 100)
    assert_no_difference "Financial::PlannedTransaction.count" do
      [ @plan, next_plan ].each do |plan|
        get new_finance_plan_planned_transaction_path(plan, from: "template")
        assert_select "a", text: "Use template"
      end
    end

    confirm_template(template, transfer_fields)
    confirm_template(template, transfer_fields)
    assert_equal 2, @plan.planned_transactions.count
    assert_equal 0, next_plan.planned_transactions.count

    @plan.planned_transactions.each do |transaction|
      patch move_finance_planned_transaction_path(transaction), params: { target_plan_id: next_plan.id }
      assert_response :redirect
    end
    get new_finance_plan_planned_transaction_path(@plan, from: "template")
    assert_select "a", text: "Use template"
    get new_finance_plan_planned_transaction_path(next_plan, from: "template")
    assert_select "a", text: "Add another"
  end

  test "requires replacing an unavailable route and refuses confirmation after a plan is finalized" do
    template = create_template
    @destination.update!(status: "archived")
    get new_finance_plan_planned_transaction_path(@plan, template_id: template.id)
    assert_response :success
    assert_select "[role=alert]", text: /Choose an active destination account/
    assert_select "input[name='planned_transaction[description]'][value='Move money']"

    assert_no_difference "Financial::PlannedTransaction.count" do
      confirm_template(template, transfer_fields.merge(description: "Keep my edit"))
      assert_response :unprocessable_entity
      assert_select "input[name='planned_transaction[description]'][value='Keep my edit']"
      assert_select "[role=alert]", text: /Choose an active destination account/

      @destination.update!(status: "active")
      @plan.update!(lifecycle_status: "closed")
      confirm_template(template, transfer_fields)
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /Plan must be active/
      get finance_plan_path(@plan)
      assert_select "#plan-templates", count: 0
    end
  end

  test "refuses foreign templates and category references" do
    template = create_template
    sign_in_as users(:two), accounts(:two)
    foreign_plan = Financial::Plan.create!(account: accounts(:two), name: "Other household", planned_for: @plan.planned_for, expected_amount: 100)
    get new_finance_plan_planned_transaction_path(foreign_plan, template_id: template.id)
    assert_response :not_found
    assert_no_difference "Financial::PlannedTransaction.count" do
      post finance_plan_planned_transactions_path(foreign_plan), params: {
        template_id: template.id, template_confirmation_key: SecureRandom.uuid, planned_transaction: transfer_fields
      }
      assert_response :not_found
    end

    sign_in_as users(:one), @account
    foreign_category = Category.create!(account: accounts(:two), name: "Other household category")
    assert_no_difference "Financial::PlannedTransaction::Template.count" do
      post finance_planned_transaction_templates_path, params: { planned_transaction: transfer_fields.merge(
        transaction_type: "expense", category_id: foreign_category.id
      ) }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /Category must belong to the current account/
    end
  end

  test "searches only household template descriptions when the picker is opened" do
    template = create_template
    post finance_planned_transaction_templates_path, params: { planned_transaction: transfer_fields.merge(description: "Utility reserve") }

    get new_finance_plan_planned_transaction_path(@plan, from: "template", q: "MOVE")
    assert_response :success
    assert_select "ul[aria-label='Transaction templates'] li", count: 1, text: /#{template.description}/
    get new_finance_plan_planned_transaction_path(@plan, from: "template", q: "%")
    assert_select "p", text: "No templates match your search."
  end

  private

  def transfer_fields
    { description: "Move money", amount: "25.50", transaction_type: "transfer",
      source_selection: "asset:#{@source.id}", destination_selection: "asset:#{@destination.id}", commits_plan_funds: "1" }
  end

  def confirm_template(template, fields)
    post finance_plan_planned_transactions_path(@plan), params: {
      template_id: template.id, template_confirmation_key: SecureRandom.uuid, planned_transaction: fields
    }
  end

  def create_template
    post finance_planned_transaction_templates_path, params: { planned_transaction: transfer_fields }
    Financial::PlannedTransaction::Template.for_account(@account).sole
  end
end
