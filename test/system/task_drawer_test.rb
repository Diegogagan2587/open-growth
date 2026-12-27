require "application_system_test_case"

class TaskDrawerTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
  end

  test "dashboard task details accept keyboard focus and return it on Escape or Close" do
    task = Projects::Task::Recurring.create!(
      account: @user.accounts.first, name: "Review the electric bill", recurrence: "once", next_due_date: Date.current
    )
    sign_in
    visit root_path
    assert_selector "h1", text: I18n.t("dashboard.next_steps_title")

    assert_selector "turbo-frame#task_detail_panel:defined", visible: :all

    opener = "a[href='#{task_recurring_task_path(task, return_to: "dashboard")}']"
    find(opener).send_keys(:enter)
    assert_selector "dialog[open] :focus", text: I18n.t("task.recurring_tasks.show.close_panel")
    find("dialog[open] :focus").send_keys(:escape)
    assert_no_selector "dialog[open]"
    assert_selector "#{opener}:focus"

    find(opener).send_keys(:enter)
    within "dialog[open]" do
      find("a:focus").send_keys(:enter)
    end
    assert_no_selector "dialog[open]"
    assert_selector "#{opener}:focus"
  end

  test "a project Kanban task opens and closes in a drawer without leaving the project" do
    account = @user.accounts.first
    project = Projects::Project.create!(account: account, user: @user, name: "Project with a task", status: "active", priority: "medium")
    task = project.tasks.create!(account: account, user: @user, title: "Review project milestones", status: "backlog", priority: "medium")

    sign_in
    visit project_path(project)
    assert_selector "turbo-frame#task_detail_panel:defined", visible: :all

    within "[data-controller='kanban']" do
      click_link task.title
    end

    within "dialog[open]" do
      assert_selector "h2", text: task.title
      find("a[autofocus]").click
    end

    assert_no_selector "dialog[open]"
    assert_current_path project_path(project)
  end

  test "task drawer fills the mobile viewport after scrolling" do
    resize_browser_to(390, 844)
    sign_in
    visit root_path
    assert_selector "h1", text: I18n.t("dashboard.next_steps_title")
    assert_selector "[data-drawer-target='panel']", visible: :all

    page.execute_script(<<~JAVASCRIPT)
      document.body.insertAdjacentHTML(
        "beforeend",
        '<div id="task-drawer-test-spacer" style="height: 1200px"></div>'
      )
      window.scrollTo(0, document.body.scrollHeight)
    JAVASCRIPT
    assert_operator page.evaluate_script("window.scrollY"), :>, 0
    panel = find("[data-drawer-target='panel']", visible: :all)
    page.execute_script("arguments[0].classList.remove('hidden')", panel)
    rectangle = page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", panel)
    viewport_height = page.evaluate_script("window.innerHeight")
    viewport_width = page.evaluate_script("document.documentElement.clientWidth")

    assert_in_delta 0, rectangle.fetch("top"), 1
    assert_in_delta viewport_height, rectangle.fetch("height"), 1
    assert_in_delta viewport_width, page.evaluate_script("document.querySelector('main').getBoundingClientRect().width"), 1
  end

  private

  def sign_in
    visit new_session_path
    fill_in "email_address", with: @user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
  end
end
