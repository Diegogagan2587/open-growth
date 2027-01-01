require "application_system_test_case"

class ProjectIndexTest < ApplicationSystemTestCase
  test "project details and owner actions fit on a phone" do
    project = create_project("Plan the household repairs", summary: "Investigate and repair the roof before the rainy season.")

    resize_browser_to(390, 844)
    sign_in(project.user)
    visit projects_path

    assert_selector "main h1", text: "Projects"
    title = find_link(project.name, href: project_path(project))
    edit = find_link("Edit", href: edit_project_path(project))
    delete = find_link("Delete", href: project_path(project))
    assert_text "Completion: 0%"
    assert_text "Start: Jan 01, 2027"

    [ title, edit, delete ].each do |element|
      assert page.evaluate_script(<<~JS, element), "Project content should fit within the viewport"
        (() => {
          const rect = arguments[0].getBoundingClientRect()
          return rect.left >= 0 && rect.right <= document.documentElement.clientWidth + 1
        })()
      JS
    end
    assert_operator page.evaluate_script("document.querySelector('main').scrollWidth"), :<=,
      page.evaluate_script("document.querySelector('main').clientWidth"), "Projects should not scroll horizontally"

    edit.click
    assert_current_path edit_project_path(project)
  end

  private

  def create_project(name, summary:)
    user = users(:one)
    Projects::Project.create!(
      account: accounts(:one), user: user, name: name, summary: summary,
      status: "active", priority: "medium", start_date: Date.new(2027, 1, 1)
    )
  end

  def sign_in(user)
    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
  end
end
