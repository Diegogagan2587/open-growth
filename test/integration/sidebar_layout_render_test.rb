require "test_helper"

class SidebarLayoutRenderTest < ActionDispatch::IntegrationTest
  def setup
    @user = users(:one)
    @account = accounts(:one)
  end

  test "dashboard sidebar lists work areas and links to their existing landing pages" do
    sign_in_as(@user, @account)
    get root_path

    assert_response :success
    assert_select "aside nav" do
      [ root_path, finance_path, task_root_path, shopping_items_path, habits_path, career_root_path ].each do |path|
        assert_select "a[href=?]", path, count: 1
      end
      assert_select "a[href=?]", finance_entries_path, count: 0
      assert_select "a[href=?][aria-current=page]", root_path, count: 1
    end
  end

  test "authenticated finance page renders sidebar layout" do
    sign_in_as(@user, @account)

    get finance_path

    assert_response :success
    assert_select "div[data-controller='sidebar']", count: 1
    assert_select "aside[data-slot='sidebar']", count: 1
    assert_select "div[data-sidebar-target='panel']", count: 1
    [ "aside nav", "[data-slot='sidebar-mobile'] nav" ].each do |menu|
      assert_select menu do
        assert_select "button", text: I18n.t("nav.all_areas"), count: 1
        assert_select "a[href=?][aria-current=page]", finance_path, count: 1
        assert_select "[data-sidebar-menu=context] h3" do |headings|
          assert_equal %w[finance money planning review_and_setup].map { |key| I18n.t("nav.#{key}") }, headings.map { |heading| heading.text.strip }
        end
        [ finance_plans_path, finance_entries_path, reports_path, finance_category_budgets_path ].each do |path|
          assert_select "[data-sidebar-menu]:not([hidden]) a[href=?]", path, count: 1
        end
      end
    end
  end

  test "area landing pages and a direct edit link select the section that owns the page" do
    sign_in_as(@user, @account)

    {
      task_root_path => task_root_path,
      shopping_items_path => shopping_items_path,
      career_root_path => career_root_path,
      edit_finance_category_path(categories(:one)) => finance_categories_path
    }.each do |requested_path, section_path|
      get requested_path

      assert_response :success
      assert_select "aside [data-sidebar-menu]:not([hidden]) a[aria-current=page]", count: 1
      assert_select "aside [data-sidebar-menu]:not([hidden]) a[aria-current=page][href=?]", section_path, count: 1
    end
  end

  test "habits and habit skills have a personal menu separate from household" do
    sign_in_as(@user, @account)
    get shopping_items_path

    assert_response :success
    assert_select "aside [data-sidebar-menu=context]" do
      assert_select "a[href=?]", inventory_items_path, count: 1
      assert_select "a[href=?]", habits_path, count: 0
      assert_select "a[href=?]", habit_skills_path, count: 0
    end

    get habit_skills_path

    assert_response :success
    assert_select "aside [data-sidebar-menu=context]" do
      assert_select "h3", text: I18n.t("nav.personal")
      assert_select "a[href=?]", habits_path, count: 1
      assert_select "a[href=?][aria-current=page]", habit_skills_path, count: 1
      assert_select "a[href=?]", inventory_items_path, count: 0
    end
  end

  test "the user menu offers account settings and restricts AI Operations to system admins" do
    sign_in_as(@user, @account)
    get finance_path

    assert_select "aside [data-slot='sidebar-footer'] details" do
      assert_select "a[href=?]", accounts_path, text: I18n.t("nav.household_accounts"), count: 1
      assert_select "a[href=?]", edit_settings_path, count: 1
      assert_select "a[href=?]", admin_ai_configuration_path, count: 0
    end

    @user.update!(system_admin: true)
    get root_path

    assert_select "aside [data-slot='sidebar-footer'] details a[href=?]", admin_ai_configuration_path,
      text: I18n.t("nav.ai_operations"), count: 1
  end
end
