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
end
