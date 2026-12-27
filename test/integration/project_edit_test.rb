require "test_helper"

class ProjectEditTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @owner = users(:one)
    @project = Projects::Project.create!(
      account: @account, user: @owner, name: "Original project", status: "active", priority: "medium"
    )
  end

  test "the project owner can open Edit and rename the project" do
    sign_in_as(@owner, @account)

    get project_path(@project)
    assert_select "a[href=?]", edit_project_path(@project), text: "Edit"
    get edit_project_path(@project)
    assert_response :success
    assert_select "input[name='project[name]'][value=?]", @project.name

    patch project_path(@project), params: { project: { name: "Renamed project" } }
    assert_redirected_to project_path(@project)
    follow_redirect!
    assert_select "main h1", text: "Renamed project"
  end

  test "another household member sees why they cannot edit the project" do
    member = users(:two)
    @account.account_memberships.create!(user: member, role: "member")
    sign_in_as(member, @account)

    get project_path(@project)
    assert_response :success
    assert_select "a[href=?]", edit_project_path(@project), count: 0
    assert_select "main", text: /Only the project owner can edit or delete this project/

    get projects_path
    assert_select "a[href=?]", edit_project_path(@project), count: 0

    get edit_project_path(@project)
    assert_redirected_to project_path(@project)
    assert_equal I18n.t("projects.owner_only"), flash[:alert]

    patch project_path(@project), params: { project: { name: "Unauthorized rename" } }
    assert_redirected_to project_path(@project)
    assert_equal "Original project", @project.reload.name
  end
end
