require "test_helper"

class ProjectBoardColumnsTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @owner = users(:one)
    @project = Projects::Project.create!(account: @account, user: @owner, name: "Productivity experiments", status: "active", priority: "medium")
    sign_in_as(@owner, @account)
  end

  test "the project owner can define, rename, reorder, and remove columns" do
    get project_board_columns_path(@project)
    assert_response :success

    post project_board_columns_path(@project), params: { board_column: { name: "Experiment" } }
    assert_redirected_to project_board_columns_path(@project)
    post project_board_columns_path(@project), params: { board_column: { name: "Observation", position: 2 } }
    assert_redirected_to project_board_columns_path(@project)
    experiment = @project.board_columns.find_by!(name: "Experiment")
    observation = @project.board_columns.find_by!(name: "Observation")

    patch project_board_column_path(@project, observation), params: { board_column: { name: "Ideas", position: 1 } }
    patch project_board_column_path(@project, experiment), params: { board_column: { name: "Testing", position: 2 } }
    assert_equal [ "Ideas", "Testing" ], @project.board_columns.pluck(:name)

    delete project_board_column_path(@project, experiment)
    assert_redirected_to project_board_columns_path(@project)
    assert_equal [ "Ideas" ], @project.board_columns.pluck(:name)
  end

  test "a household member cannot change another owner's workflow" do
    member = users(:two)
    @account.account_memberships.create!(user: member, role: "member")
    sign_in_as(member, @account)

    assert_no_difference("Projects::BoardColumn.count") do
      post project_board_columns_path(@project), params: { board_column: { name: "Unauthorized stage" } }
    end
    assert_response :forbidden
  end

  test "project stages do not replace the status used by the main task board" do
    experiment = @project.board_columns.create!(name: "Experiment")
    task = @project.tasks.create!(account: @account, user: @owner, title: "Measure focus time", status: "backlog", priority: "medium")

    patch task_task_path(task), params: { task: { board_column_id: experiment.id } }, as: :json
    assert_response :success
    assert_equal experiment.id, task.reload.board_column_id
    assert_equal "backlog", task.status
    assert_nil task.completed_at

    get project_path(@project)
    assert_select "[data-column-key=?] [data-task-id=?]", experiment.id.to_s, task.id.to_s
    get task_root_path
    assert_select "[data-column-key='backlog'] [data-task-id=?]", task.id.to_s
    assert_select "[data-column-key=?]", experiment.id.to_s, count: 0

    delete project_board_column_path(@project, experiment)
    assert_redirected_to project_board_columns_path(@project)
    assert Projects::BoardColumn.exists?(experiment.id)

    patch task_task_path(task), params: { task: { board_column_id: nil } }, as: :json
    assert_response :success
    assert_nil task.reload.board_column_id
    delete project_board_column_path(@project, experiment)
    assert_not Projects::BoardColumn.exists?(experiment.id)
    assert Projects::Task.exists?(task.id)
  end

  test "a task cannot use another project's column and does not keep an old column when moved" do
    column = @project.board_columns.create!(name: "Hypothesis")
    other_project = Projects::Project.create!(account: @account, user: @owner, name: "Another project", status: "active", priority: "medium")
    other_column = other_project.board_columns.create!(name: "Other stage")
    outside_project = Projects::Project.create!(account: accounts(:two), user: users(:two), name: "Outside project", status: "active", priority: "medium")
    outside_column = outside_project.board_columns.create!(name: "Outside stage")
    task = @project.tasks.create!(account: @account, user: @owner, title: "Test an idea", status: "backlog", priority: "medium")

    [ other_column, outside_column ].each do |invalid_column|
      patch task_task_path(task), params: { task: { board_column_id: invalid_column.id } }, as: :json
      assert_response :unprocessable_entity
      assert_nil task.reload.board_column_id
    end

    patch task_task_path(task), params: { task: { board_column_id: column.id } }, as: :json
    assert_response :success
    patch task_task_path(task), params: { task: { project_id: other_project.id } }, as: :json
    assert_response :success
    assert_equal other_project.id, task.reload.project_id
    assert_nil task.board_column_id
  end
end
