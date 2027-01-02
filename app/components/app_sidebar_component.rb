# frozen_string_literal: true

class AppSidebarComponent < ViewComponent::Base
  AREAS = {
    dashboard: { nil => { dashboard: [ :root_path, "dashboard" ] } },
    finance: {
      nil => { overview: [ :finance_path, "finance", "finance/finance" ] },
      money: {
        expenses: [ :finance_entries_path, "financial/entries" ],
        financial_accounts: [ :finance_financial_accounts_path, "financial/accounts" ],
        liabilities: [ :finance_financial_liabilities_path, "financial/liabilities" ],
        loans: [ :finance_loans_path, "financial/loans" ]
      },
      planning: {
        plans: [ :finance_plans_path, "financial/plans", "income_events", "planned_expenses", "financial/direct_expenses" ],
        planned_transactions: [ :finance_planned_transactions_path, "financial/planned_transactions" ],
        pending_expectations: [ :finance_pending_expectations_path, "finance/pending_expectations" ],
        budget_periods: [ :budget_periods_path, "financial/budget_periods", "financial/budget_line_items" ],
        category_budget: [ :finance_category_budgets_path, "financial/category_budgets" ]
      },
      review_and_setup: {
        reports: [ :reports_path, "reports" ],
        reconciliation: [ :finance_reconciliations_path, "finance/reconciliations", "finance/reconciliations/rows" ],
        categories: [ :finance_categories_path, "financial/categories" ],
        expense_templates: [ :expense_templates_path, "expense_templates" ]
      }
    },
    tasks_and_projects: {
      nil => {
        tasks: [ :task_root_path, "task/recurring_tasks", "task/tasks", "task/task_comments" ],
        projects: [ :projects_path, "projects/projects", "projects/tasks", "projects/docs", "projects/board_columns" ],
        documents: [ :docs_path, "projects/standalone_docs", "projects/doc_links" ],
        saved_links: [ :links_path, "projects/links" ],
        task_areas: [ :task_areas_path, "task/areas" ]
      }
    },
    household: {
      nil => {
        shopping_list: [ :shopping_items_path, "shopping_items" ],
        inventory: [ :inventory_items_path, "inventory_items" ]
      }
    },
    personal: {
      nil => {
        habits: [ :habits_path, "habits", "habit_check_ins" ],
        habit_skills: [ :habit_skills_path, "habit_skills", "habit_level_goals" ]
      }
    },
    career: {
      nil => {
        overview: [ :career_root_path, "career/dashboard" ],
        applications: [ :career_job_applications_path, "career/job_applications" ],
        companies: [ :career_companies_path, "career/companies" ],
        profile: [ :career_profile_path, "career/profiles", "career/profile_links", "career/carl_stories" ]
      }
    }
  }.freeze

  ICONS = {
    all_areas: "m15 5-7 7 7 7",
    dashboard: "M3 10.5L12 3l9 7.5M5.25 9.75V21h13.5V9.75",
    finance: "M4 8V7a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v1M4 8h15a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8m17 4h-4a2 2 0 0 0 0 4h4m-4-2h.01",
    tasks_and_projects: "M9 11l3 3L22 4M18 12v7a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h12",
    household: "M3 4h2l2 11h12l2-8H6m3 13h.01M18 20h.01",
    personal: "M16 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0zM4 21v-2a8 8 0 0 1 16 0v2",
    career: "M4 20h16M6 16l4-4 3 3 5-6",
    overview: "M3 3h7v7H3zm11 0h7v7h-7zM3 14h7v7H3zm11 0h7v7h-7z",
    plans: "M8 4h10v17H6V6m2-2v4h6V4M9 12h6m-6 4h6",
    planned_transactions: "M4 8h15l-3-3m4 11H5l3 3",
    pending_expectations: "M12 8v4l3 2M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0z",
    budget_periods: "M4 5h16v15H4zM4 9h16M8 3v4m8-4v4",
    category_budget: "M4 19V5m0 14h16M7 15v-4m5 4V8m5 7V5",
    expenses: "M5 3l2 2 3-2 2 2 3-2 2 2 2-2v18l-2-2-3 2-2-2-3 2-2-2-2 2zM8 10h8m-8 4h8",
    financial_accounts: "M3 9l9-5 9 5H3zm2 3v5m5-5v5m4-5v5m5-5v5M3 20h18",
    liabilities: "M3 6h18v12H3zM3 10h18m-14 4h4",
    loans: "M3 11h18M3 16h18M12 3v18m-3-3 3 3 3-3",
    reports: "M5 19V9m7 10V5m7 14v-7M3 21h18",
    reconciliation: "M7 3h10l3 3v15H4V3h3m1 9 3 3 5-5",
    categories: "M3 4h8l10 10-7 7L3 10zM7 8h.01",
    expense_templates: "M8 3h8l4 4v14H8zM4 7v14m7-10h6m-6 4h6",
    tasks: "M4 6l2 2 3-4m3 2h8M4 13l2 2 3-4m3 2h8m-8 7h8",
    task_areas: "M3 6h7l2 3h9v11H3z",
    projects: "M4 7h16M4 12h10M4 17h16",
    documents: "M7 3h7l5 5v13H7zm3 9h6m-6 4h6",
    saved_links: "m10 13 4-4m-5 7-2 2a3 3 0 0 1-4-4l4-4a3 3 0 0 1 4 0m2-2 2-2a3 3 0 0 1 4 4l-4 4a3 3 0 0 1-4 0",
    shopping_list: "M3 4h2l2 11h12l2-8H6m3 13h.01M18 20h.01",
    inventory: "M3 7l9-4 9 4v10l-9 4-9-4zm0 0 9 4 9-4m-9 4v10",
    habits: "m6 12 4 4 8-8M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0z",
    habit_skills: "m12 3 2.8 5.7 6.2.9-4.5 4.4 1.1 6.2-5.6-2.9-5.6 2.9 1.1-6.2L3 9.6l6.2-.9z",
    applications: "M3 7h18v13H3zM8 7V4h8v3M3 12h18",
    companies: "M4 21V7h8v14m0 0V3h8v18M8 11h.01M8 15h.01M16 7h.01M16 11h.01M16 15h.01",
    profile: "M16 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0zM4 21v-2a8 8 0 0 1 16 0v2"
  }.freeze

  def initialize(current_controller: "dashboard", route_params: nil)
    @current_controller = current_controller.to_s
    @route_params = route_params
  end

  def before_render
    @current_area, @current_destination = resolve_destination(@route_params || request.path_parameters)
  end

  attr_reader :current_area, :current_destination

  def area_menu?
    current_area.present? && current_area != :dashboard
  end

  def all_areas_groups
    { nil => AREAS.transform_values { |groups| groups.values.first.values.first } }
  end

  def current_area_groups
    AREAS.fetch(current_area)
  end

  private

  def resolve_destination(route_params)
    if @current_controller == "financial/planned_transactions" && route_params[:plan_id].present?
      return [ :finance, :plans ]
    end

    if @current_controller == "projects/links" && route_params[:project_id].present?
      return [ :tasks_and_projects, :projects ]
    end

    AREAS.each do |area, groups|
      groups.each_value do |destinations|
        destinations.each do |destination, (_route, *controllers)|
          if controllers.any? { |path| @current_controller == path || @current_controller.start_with?("#{path}/") }
            return [ area, destination ]
          end
        end
      end
    end

    [ nil, nil ]
  end
end
