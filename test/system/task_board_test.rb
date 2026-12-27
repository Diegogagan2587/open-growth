require "application_system_test_case"

class TaskBoardTest < ApplicationSystemTestCase
  test "a vertical swipe on a mobile status column scrolls to its last task" do
    user = users(:one)
    account = user.accounts.first
    tasks = Array.new(12) do |index|
      Projects::Task.create!(
        account: account, user: user, title: "Board task #{index + 1}", status: "blocked", priority: "medium"
      )
    end

    sign_in_on_mobile(user)
    visit task_root_path(sort: "newest")

    wait_for_board
    last_card = find("[data-task-id='#{tasks.first.id}']")
    assert page.evaluate_script("arguments[0].getBoundingClientRect().top > innerHeight", last_card)

    3.times do
      swipe = page.driver.browser.action
      finger = swipe.add_pointer_input(:touch, "finger")
      swipe.move_to_location(180, 560, device: "finger")
        .pointer_down(device: "finger")
        .move_to_location(180, 180, device: "finger", duration: 0.5)
        .pause(device: finger, duration: 0.2)
        .pointer_up(device: "finger")
        .perform
      break if page.evaluate_script("arguments[0].getBoundingClientRect().bottom <= innerHeight", last_card)
    end

    assert_operator page.evaluate_script("window.scrollY"), :>, 0, "A vertical swipe on the board should scroll the page"
    assert page.evaluate_script(<<~JS, last_card), "The final task should be in the viewport"
      (() => {
        const card = arguments[0].getBoundingClientRect()
        return card.top >= document.querySelector("header.sticky").getBoundingClientRect().bottom &&
          card.bottom <= innerHeight && card.left >= 0 && card.right <= innerWidth
      })()
    JS
  end

  test "holding a dragged task at either edge reveals the adjacent status column" do
    user = users(:one)
    task = Projects::Task.create!(
      account: user.accounts.first, user: user, title: "Move between columns", status: "blocked", priority: "medium"
    )

    sign_in_on_mobile(user)
    visit task_root_path

    { right: "backlog", left: "blocked" }.each do |edge, status|
      column = "[data-kanban-target='column'][data-column-key='#{status}']"
      drag_task_to(task, column, edge: edge)
      assert_selector "#{column} [data-task-id='#{task.id}']"
      Selenium::WebDriver::Wait.new(timeout: 3).until { task.reload.status == status }
    end
  end

  test "holding a dragged task at the bottom or top scrolls to tasks outside the viewport" do
    user = users(:one)
    tasks = Array.new(12) do |index|
      Projects::Task.create!(
        account: user.accounts.first, user: user, title: "Board task #{index + 1}", status: "blocked", priority: "medium"
      )
    end
    task = tasks.last

    sign_in_on_mobile(user)
    visit task_root_path(sort: "newest")

    drag_task_to(task, "[data-task-id='#{tasks.first.id}']", edge: :bottom)
    assert_selector "[data-kanban-cards] [data-task-id='#{task.id}']:last-child"

    drag_task_to(task, "[data-task-id='#{tasks[-2].id}']", edge: :top)
    assert_selector "[data-kanban-cards] [data-task-id='#{task.id}']:first-child"
  end

  test "the project board can drag a task into an empty column on mobile" do
    user = users(:one)
    account = user.accounts.first
    project = Projects::Project.create!(account: account, user: user, name: "Mobile board", status: "active", priority: "medium")
    task = project.tasks.create!(account: account, user: user, title: "Move this project task", status: "blocked", priority: "medium")
    unassigned_task = Projects::Task.create!(account: account, user: user, title: "Not on this project", status: "blocked", priority: "medium")

    sign_in_on_mobile(user)
    visit project_path(project)

    assert_no_selector "[data-task-id='#{unassigned_task.id}']"
    page.execute_script("arguments[0].scrollIntoView({ block: 'start' })", find("[data-controller='kanban']"))

    column = "[data-kanban-target='column'][data-column-key='backlog']"
    drag_task_to(task, column, edge: :right)
    assert_selector "#{column} [data-task-id='#{task.id}']"
    Selenium::WebDriver::Wait.new(timeout: 3).until { task.reload.status == "backlog" }
  end

  test "a desktop drag on the project board persists after reloading" do
    user = users(:one)
    account = user.accounts.first
    project = Projects::Project.create!(account: account, user: user, name: "Desktop board", status: "active", priority: "medium")
    task = project.tasks.create!(account: account, user: user, title: "Move with a mouse", status: "blocked", priority: "medium")

    resize_browser_to(1400, 1400)
    sign_in(user)

    visit project_path(project)
    wait_for_board
    column = "[data-kanban-target='column'][data-column-key='backlog']"
    card = find("[data-task-id='#{task.id}']")
    assert_equal task_task_path(task), card["data-task-url"]
    destination = find(column)
    card.drag_to(destination)
    assert_selector "#{column} [data-task-id='#{task.id}']"
    Selenium::WebDriver::Wait.new(timeout: 3).until { task.reload.status == "backlog" }

    visit project_path(project)
    assert_selector "#{column} [data-task-id='#{task.id}']"
  end

  test "dragging on a custom project board changes the column but not the task status" do
    user = users(:one)
    account = user.accounts.first
    project = Projects::Project.create!(account: account, user: user, name: "Experiment board", status: "active", priority: "medium")
    task = project.tasks.create!(account: account, user: user, title: "Test an idea", status: "backlog", priority: "medium")

    resize_browser_to(1400, 1400)
    sign_in(user)
    visit project_path(project)
    click_link I18n.t("projects.board_columns.title")
    fill_in I18n.t("projects.board_columns.name"), with: "Experiment"
    click_button I18n.t("projects.board_columns.add")
    assert_field I18n.t("projects.board_columns.name"), with: "Experiment"
    experiment = project.board_columns.find_by!(name: "Experiment")

    visit project_path(project)
    wait_for_board

    card = "[data-task-id='#{task.id}']"
    experiment_column = "[data-kanban-target='column'][data-column-key='#{experiment.id}']"
    assert_selector "[data-column-key='unassigned'] #{card}"
    find(card).drag_to(find(experiment_column))
    Selenium::WebDriver::Wait.new(timeout: 3).until { task.reload.board_column_id == experiment.id }

    visit project_path(project)
    assert_selector "#{experiment_column} #{card}"
    assert_equal "backlog", task.reload.status
  end

  private

  def sign_in_on_mobile(user)
    resize_browser_to(390, 844)
    sign_in(user)
  end

  def sign_in(user)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
  end

  def wait_for_board
    board = find("[data-controller='kanban']")
    Selenium::WebDriver::Wait.new(timeout: 3).until do
      page.evaluate_script("Boolean(window.Stimulus?.getControllerForElementAndIdentifier(arguments[0], 'kanban'))", board)
    end
  end

  def drag_task_to(task, destination, edge:)
    wait_for_board
    card = find("[data-task-id='#{task.id}']")
    reached = using_wait_time(4) do
      page.evaluate_async_script(<<~JS, card, destination, edge.to_s)
        const [card, destination, edge, done] = arguments
        const board = card.closest('[data-controller="kanban"]')
        const bounds = board.getBoundingClientRect()
        const dataTransfer = new DataTransfer()
        const vertical = edge === "top" || edge === "bottom"
        const centerX = bounds.left + bounds.width / 2
        const x = vertical ? centerX : edge === "right" ? bounds.right - 2 : bounds.left + 2
        const y = vertical ? (edge === "top" ? 5 : innerHeight - 5) : bounds.top + 85
        const dispatch = (element, type, clientX, clientY) =>
          element.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, clientX, clientY, dataTransfer }))
        const deadline = performance.now() + 2500

        dispatch(card, "dragstart", centerX, card.getBoundingClientRect().top)

        function holdAtEdge() {
          const target = document.elementFromPoint(x, y)
          dispatch(target, "dragover", x, y)
          const destinationBounds = document.querySelector(destination).getBoundingClientRect()
          const reached = vertical
            ? destinationBounds.top >= 90 && destinationBounds.bottom <= innerHeight - 25
            : Boolean(target.closest(destination))
          if (!reached && performance.now() < deadline) {
            requestAnimationFrame(holdAtEdge)
            return
          }
          if (reached) {
            const dropY = vertical
              ? destinationBounds.top + destinationBounds.height * (edge === "top" ? 0.25 : 0.75)
              : y
            const dropTarget = document.elementFromPoint(x, dropY)
            dispatch(dropTarget, "dragover", x, dropY)
            dispatch(dropTarget, "drop", x, dropY)
          }
          dispatch(card, "dragend", x, y)
          done(reached)
        }
        holdAtEdge()
      JS
    end
    assert reached, "Dragging at the #{edge} edge should reveal #{destination}"
  end
end
