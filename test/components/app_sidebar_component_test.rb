# frozen_string_literal: true

require "test_helper"

class AppSidebarComponentTest < ViewComponent::TestCase
  def test_finance_menu_links_to_plans_without_the_legacy_income_link
    rendered = render_inline(AppSidebarComponent.new(current_controller: "financial/plans", route_params: {}))

    [ "aside nav", "[data-slot='sidebar-mobile'] nav" ].each do |menu|
      assert_equal 1, rendered.css("#{menu} a[href='/finance/plans']").size
      assert_empty rendered.css("#{menu} a[href='/income_events']")
    end
  end

  def test_direct_and_nested_routes_mark_the_owning_destination
    [
      [ "finance", {}, "/finance" ],
      [ "financial/direct_expenses", {}, "/finance/plans" ],
      [ "financial/planned_transactions", { plan_id: "1" }, "/finance/plans" ],
      [ "financial/planned_transactions", {}, "/finance/planned_transactions" ],
      [ "reports/ai/conversations", {}, "/reports" ],
      [ "task/recurring_tasks", {}, "/task" ],
      [ "task/areas", {}, "/task/areas" ],
      [ "projects/docs", { project_id: "1" }, "/projects" ],
      [ "projects/links", { project_id: "1" }, "/projects" ],
      [ "projects/links", {}, "/links" ],
      [ "projects/standalone_docs", {}, "/docs" ],
      [ "shopping_items", {}, "/shopping_items" ],
      [ "inventory_items", {}, "/inventory_items" ],
      [ "habit_level_goals", {}, "/habit_skills" ],
      [ "career/dashboard", {}, "/career" ],
      [ "career/profiles", {}, "/career/profile" ]
    ].each do |controller, params, path|
      rendered = render_inline(AppSidebarComponent.new(current_controller: controller, route_params: params))

      assert_equal [ path ], rendered.css("aside nav [data-sidebar-menu]:not([hidden]) a[aria-current='page']").map { |link| link["href"] }, controller
      assert_equal [ path ], rendered.css("[data-slot='sidebar-mobile'] nav [data-sidebar-menu]:not([hidden]) a[aria-current='page']").map { |link| link["href"] }, controller
    end
  end
end
