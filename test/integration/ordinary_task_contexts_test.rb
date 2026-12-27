require "test_helper"

class OrdinaryTaskContextsTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @user = users(:one)
    @project = Projects::Project.create!(account: @account, user: @user, name: "Weekend errands")
    sign_in_as(@user, @account)
  end

  test "ordinary task forms save multiple contexts, suggest reusable names, and allow clearing" do
    get new_project_task_path(@project)
    assert_select "input[name='task[contexts_text]']"

    post project_tasks_path(@project), params: { task: { title: "Bring the drill", status: "backlog", priority: "medium", contexts_text: " Home, zona-casa-hermano, HOME ,, " } }
    task = @project.tasks.find_by!(title: "Bring the drill")
    assert_redirected_to project_task_path(@project, task)
    assert_equal [ "home", "zona-casa-hermano" ], task.contexts

    get task_task_path(task)
    assert_select "dd", text: "home, zona-casa-hermano"

    Projects::Task.create!(account: accounts(:two), user: users(:two), title: "Outside task", status: "backlog", priority: "medium", contexts_text: "outside-only")
    get edit_task_task_path(task)
    assert_select "select option", text: "zona-casa-hermano"
    assert_select "select option", text: "outside-only", count: 0

    patch task_task_path(task), params: { task: { contexts_text: "" } }, as: :json
    assert_response :success
    assert_empty task.reload.contexts
  end

  test "both boards filter by any context without changing the task's lane" do
    shared = { account: @account, user: @user, status: "backlog", priority: "medium" }
    drill = @project.tasks.create!(**shared, title: "Bring the drill", contexts_text: "home, zona-casa-hermano", expected_benefit: 5, estimated_effort: 3)
    gas = @project.tasks.create!(**shared, title: "Get gas", contexts_text: "zona-casa-hermano", expected_benefit: 8, estimated_effort: 2)
    unrelated = @project.tasks.create!(**shared, title: "Print a return label", contexts_text: "printer")

    [ project_path(@project), task_root_path(project_id: @project.id) ].each do |path|
      get path, params: { context: "zona-casa-hermano", sort: "roi" }
      assert_equal [ gas.id, drill.id ], css_select("[data-column-key='backlog'] [data-task-id]").map { |card| card["data-task-id"].to_i }
      assert_select "[data-task-id=?]", unrelated.id.to_s, count: 0
      assert_select "select[name='context'] option[selected]", text: "zona-casa-hermano"
    end
  end
end
