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
end
