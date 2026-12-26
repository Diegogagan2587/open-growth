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

  private

  def sign_in_on_mobile(user)
    page.current_window.resize_to(390, 844)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
  end
end
