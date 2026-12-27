require "application_system_test_case"

class TaskRoiPreviewTest < ApplicationSystemTestCase
  test "preview the score when editing a task from the project board" do
    user = users(:one)
    account = accounts(:one)
    project = Projects::Project.create!(account: account, user: user, name: "Try ROI", status: "active", priority: "medium")
    task = project.tasks.create!(account: account, user: user, title: "Improve search", status: "backlog", priority: "medium")

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path

    visit project_path(project)
    click_link task.title
    within "dialog[open]" do
      click_button "Edit"
    end
    within "[data-controller='task-roi']" do
      select "8", from: "Expected benefit"
      assert_selector "output", exact_text: "—"
      select "3", from: "Estimated effort"
      assert_selector "output", exact_text: "2.67"
      select "Not estimated", from: "Estimated effort"
      assert_selector "output", exact_text: "—"
      select "3", from: "Estimated effort"
    end
    click_button "Update Task"
    assert_selector "[data-task-id='#{task.id}']", text: "ROI score: 2.67"
    assert_current_path project_path(project)
    assert_in_delta 8.0 / 3, task.reload.roi_score

    select "ROI score", from: "Sort cards by"
    assert_current_path project_path(project, sort: "roi")
  end
end
