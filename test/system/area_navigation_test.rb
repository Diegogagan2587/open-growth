require "application_system_test_case"

class AreaNavigationTest < ApplicationSystemTestCase
  setup do
    visit new_session_path
    fill_in "email_address", with: users(:one).email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path
  end

  test "switching areas keeps the current report and restores context on browser Back" do
    report_path = reports_by_date_path(from: "2026-01-01", to: "2026-02-01")
    visit report_path

    within "aside[data-slot='sidebar']" do
      # The trigger starts with aria-expanded="false" until Stimulus connects.
      find("[data-trigger-variant='collapse'][aria-expanded='true']").click
      assert_selector "[data-trigger-variant='collapse'][aria-expanded='false']"
      find_button(I18n.t("nav.all_areas")).send_keys(:enter)
      assert_selector "a:focus[aria-current='location']"
      find_link(I18n.t("nav.finance")).send_keys(:enter)
      assert_selector "button:focus[aria-label='#{I18n.t("nav.all_areas")}']"
      assert_selector "a[aria-current='page'][href='#{reports_path}']"
      assert_current_path report_path

      click_button I18n.t("nav.all_areas")
      click_link I18n.t("nav.household")
    end

    assert_current_path shopping_items_path
    go_back
    assert_current_path report_path
    assert_selector "aside a[aria-current='page'][href='#{reports_path}']"
  end

  test "the mobile drawer exposes the same area menus and closes on navigation" do
    page.current_window.resize_to(390, 844)
    visit finance_path

    assert_selector "header [data-trigger-variant='menu']"
    click_button I18n.t("nav.menu_open")
    within "[data-sidebar-target='panel']" do
      click_button I18n.t("nav.all_areas")
      click_link I18n.t("nav.tasks_and_projects")
    end

    assert_current_path task_root_path
    assert_selector "[data-sidebar-target='panel'][inert]", visible: :all
    click_button I18n.t("nav.menu_open")
    within "[data-sidebar-target='panel']" do
      assert_link I18n.t("nav.task_areas"), href: task_areas_path
      assert_selector "a[aria-current='page'][href='#{task_root_path}']"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
