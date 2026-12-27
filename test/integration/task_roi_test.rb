require "test_helper"

class TaskRoiTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @user = users(:one)
    @project = Projects::Project.create!(account: @account, user: @user, name: "Priority experiment", status: "active", priority: "medium")
    sign_in_as(@user, @account)
  end

  test "create a scored project task, update it through the shared task resource, and clear an estimate" do
    get new_project_task_path(@project)
    assert_select "select[name='task[expected_benefit]'] option", text: "13"
    assert_select "select[name='task[estimated_effort]'] option", text: "5"

    post project_tasks_path(@project), params: { task: { title: "Improve onboarding", status: "backlog", priority: "medium", expected_benefit: "13", estimated_effort: "5" } }
    task = @project.tasks.find_by!(title: "Improve onboarding")
    assert_redirected_to project_task_path(@project, task)
    assert_in_delta 2.6, task.roi_score

    get task_task_path(task)
    assert_select "dd", text: "2.60"

    patch task_task_path(task), params: { task: { estimated_effort: "0" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal 5, task.reload.estimated_effort

    patch task_task_path(task), params: { task: { estimated_effort: "" } }, as: :json
    assert_response :success
    assert_nil task.reload.roi_score
    assert_equal 13, task.expected_benefit
    assert_equal "medium", task.priority
  end

  test "ROI sorting ranks scored tasks inside their lane and leaves unscored tasks last" do
    common = { account: @account, user: @user, status: "backlog", priority: "medium" }
    high = @project.tasks.create!(**common, title: "High return", expected_benefit: 8, estimated_effort: 13, created_at: 2.days.ago)
    low = @project.tasks.create!(**common, title: "Low return", expected_benefit: 3, estimated_effort: 5, created_at: 1.day.ago)
    unscored = @project.tasks.create!(**common, title: "Not scored")

    get project_path(@project)
    assert_equal [ unscored.id, low.id, high.id ], backlog_task_ids

    [ project_path(@project), task_root_path(project_id: @project.id) ].each do |path|
      get path, params: { sort: "roi" }
      assert_equal [ high.id, low.id, unscored.id ], backlog_task_ids
      assert_select "[data-task-id=?]", high.id.to_s, text: /ROI score: 0.62/
    end
  end

  private

  def backlog_task_ids
    css_select("[data-column-key='backlog'] [data-task-id]").map { |card| card["data-task-id"].to_i }
  end
end
