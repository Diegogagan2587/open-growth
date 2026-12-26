# frozen_string_literal: true

require "test_helper"

class AppSidebarComponentTest < ViewComponent::TestCase
  def test_finance_menu_does_not_link_to_retired_budget_periods
    rendered = render_inline(AppSidebarComponent.new(current_controller: "financial/plans", route_params: {}))

    assert_empty rendered.css("a[href='/budget_periods']")
    assert_equal 2, rendered.css("a[href='/finance/category_budgets']").size
  end

  def test_direct_and_nested_routes_mark_the_owning_destination
    [
      [ "finance", {}, "/finance" ],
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
