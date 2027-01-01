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

    assert_fits_viewport(title, edit, delete)

    edit.click
    assert_current_path edit_project_path(project)
  end

  test "long project names and summaries wrap without horizontal scrolling" do
    name = "X" * 100
    summary = "Y" * 100
    project = create_project(name, summary: summary)

    resize_browser_to(390, 844)
    sign_in(project.user)
    visit projects_path

    [ 390, 1400 ].each do |width|
      resize_browser_to(width, 844)
      title = find_link(name, href: project_path(project))
      description = find("main p", text: summary, exact_text: true)

      assert_fits_viewport(title, description)
      [ title, description ].each do |element|
        assert page.evaluate_script("arguments[0].scrollWidth <= arguments[0].clientWidth + 1", element),
          "Project text should wrap rather than overflow its container"
      end
    end
  end

  private

  def assert_fits_viewport(*elements)
    elements.each do |element|
      assert page.evaluate_script(<<~JS, element), "Project content should fit within the viewport"
        (() => {
          const rect = arguments[0].getBoundingClientRect()
          return rect.left >= 0 && rect.right <= document.documentElement.clientWidth + 1
        })()
      JS
    end
    assert_operator page.evaluate_script("document.querySelector('main').scrollWidth"), :<=,
      page.evaluate_script("document.querySelector('main').clientWidth"), "Projects should not scroll horizontally"
  end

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
