require "application_system_test_case"

class OrdinaryTaskContextFilterTest < ApplicationSystemTestCase
  test "reuse a saved context and batch tasks on the board" do
    account = accounts(:one)
    user = users(:one)
    common = { account: account, user: user, status: "backlog", priority: "medium" }
    drill = Projects::Task.create!(**common, title: "Bring the drill", contexts_text: "home, zona-casa-hermano")
    gas = Projects::Task.create!(**common, title: "Get gas when nearby")
    printer = Projects::Task.create!(**common, title: "Print receipts", contexts_text: "printer")

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    find_button(I18n.t("sessions.submit")).send_keys(:enter)
    assert_no_current_path new_session_path

    visit task_root_path
    find_link(gas.title).send_keys(:enter)
    within "dialog[open]" do
      find_button("Edit").send_keys(:enter)
    end
    fill_in "Contexts", with: "errands"
    find("select[aria-label='Add an existing context']").select("zona-casa-hermano")
    assert_field "Contexts", with: "errands, zona-casa-hermano"
    find_button("Update Task").send_keys(:enter)
    assert_selector "[data-task-id='#{gas.id}']", text: "errands, zona-casa-hermano"

    select "zona-casa-hermano", from: "Context", exact: true
    assert_no_selector "[data-task-id='#{printer.id}']"
    assert_selector "[data-task-id='#{drill.id}']"
    assert_selector "[data-task-id='#{gas.id}']"

    select "All contexts", from: "Context", exact: true
    assert_selector "[data-task-id='#{printer.id}']"
  end
end
