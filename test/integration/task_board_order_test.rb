require "test_helper"

class TaskBoardOrderTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @owner = users(:one)
    sign_in_as(@owner, @account)
  end

  test "my order persists placement in a lane and does not change other sorts" do
    later = create_task("Do later", created_at: 2.days.ago)
    earlier = create_task("Do first", created_at: 1.day.ago)
    moving = create_task("Moved from review", status: "in_review")

    patch task_board_order_path, params: { task_id: moving.id, column_key: "backlog", before_id: later.id }, as: :json
    assert_response :no_content
    assert_equal "backlog", moving.reload.status

    get task_root_path, params: { sort: "my_order" }
    assert_equal [ earlier.id, moving.id, later.id ], backlog_ids
    get task_root_path, params: { sort: "newest" }
    assert_equal [ moving.id, earlier.id, later.id ], backlog_ids
  end

  test "moving relative to a card outside the destination is rejected atomically" do
    moving = create_task("Do not move")
    wrong_lane = create_task("Wrong lane", status: "done")
    patch task_board_order_path, params: { task_id: moving.id, column_key: "in_progress", before_id: wrong_lane.id }, as: :json
    assert_response :unprocessable_entity
    assert_equal "backlog", moving.reload.status
    assert_nil moving.task_board_position
  end

  test "project ordering is independent and custom lanes do not change status" do
    project = Projects::Project.create!(account: @account, user: @owner, name: "Experiments")
    stage = project.board_columns.create!(name: "Observations")
    other = project.board_columns.create!(name: "Experiments")
    first = create_task("First", project: project, board_column: stage)
    second = create_task("Second", project: project, board_column: other)
    patch task_board_order_path, params: { task_id: first.id, column_key: "backlog", before_id: second.id }, as: :json
    assert_response :no_content

    patch project_board_order_path(project), params: { task_id: second.id, column_key: stage.id.to_s, before_id: first.id }, as: :json
    assert_response :no_content
    assert_equal stage.id, second.reload.board_column_id
    assert_equal "backlog", second.status
    assert_equal 1, second.task_board_position

    get project_path(project), params: { sort: "my_order" }
    assert_equal [ second.id, first.id ], css_select("[data-column-key='#{stage.id}'] [data-task-id]").map { |node| node["data-task-id"].to_i }
    get task_root_path, params: { sort: "my_order" }
    assert_equal [ first.id, second.id ], backlog_ids
  end

  private

  def create_task(title, **options)
    Projects::Task.create!(account: @account, user: @owner, title: title, status: "backlog", priority: "medium", **options)
  end

  def backlog_ids
    css_select("[data-column-key='backlog'] [data-task-id]").map { |node| node["data-task-id"].to_i }
  end
end
