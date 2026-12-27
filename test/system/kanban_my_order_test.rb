require "application_system_test_case"

class KanbanMyOrderTest < ApplicationSystemTestCase
  test "manual mouse and keyboard ordering survives reload without affecting newest sort" do
    user = users(:one)
    account = accounts(:one)
    project = Projects::Project.create!(account: account, user: user, name: "Plan the order")
    common = { account: account, user: user, status: "backlog", priority: "medium" }
    oldest = project.tasks.create!(**common, title: "Start here", created_at: 3.days.ago)
    middle = project.tasks.create!(**common, title: "Second step", created_at: 2.days.ago)
    newest = project.tasks.create!(**common, title: "Last step", created_at: 1.day.ago)

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    find_button(I18n.t("sessions.submit")).send_keys(:enter)
    assert_no_current_path new_session_path

    visit project_path(project)
    select "My order", from: "Sort cards by"
    assert_current_path project_path(project, sort: "my_order")

    card = find("[data-task-id='#{oldest.id}']")
    target = find("[data-task-id='#{newest.id}']")
    page.driver.browser.action.move_to(card.native).click_and_hold.move_to(target.native, 0, -20).pause(duration: 0.2).release.perform
    Selenium::WebDriver::Wait.new(timeout: 4).until { oldest.reload.project_board_position == 0 }

    within "[data-task-id='#{middle.id}']" do
      find("button[aria-label='Move up']").send_keys(:enter)
    end
    Selenium::WebDriver::Wait.new(timeout: 4).until { middle.reload.project_board_position == 1 }

    visit project_path(project, sort: "my_order")
    assert_equal [ oldest.id, middle.id, newest.id ], board_ids
    select "Newest", from: "Sort cards by"
    assert_current_path project_path(project, sort: "newest")
    assert_equal [ newest.id, middle.id, oldest.id ], board_ids
  end

  private

  def board_ids
    all("[data-column-key='backlog'] [data-task-id]").map { |node| node["data-task-id"].to_i }
  end
end
