require "test_helper"

class SavedLinksTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @user = users(:one)
    sign_in_as(@user, @account)
  end

  test "saved links opens from the sidebar and supports viewing and editing links" do
    link = Projects::Link.create!(account: @account, title: "Reference", url: "https://example.com", link_type: "reference")
    Projects::Link.create!(account: accounts(:two), title: "Other household", url: "https://example.org", link_type: "reference")

    get task_root_path
    assert_select "aside nav a[href=?]", links_path, text: I18n.t("nav.saved_links")

    get links_path
    assert_response :success
    assert_select "h1", I18n.t("nav.saved_links")
    assert_select "main a[href=?]", new_link_path
    assert_select "main a[href=?]", link_path(link), text: link.title
    assert_select "main", text: /Other household/, count: 0

    get link_path(link)
    assert_response :success
    assert_select "main a[href=?]", edit_link_path(link)
    assert_select "main a[href=?][data-turbo-method=delete]", link_path(link)
    assert_select "main a[href=?]", links_path

    get edit_link_path(link)
    assert_response :success
    assert_select "main form[action=?]", link_path(link)
    assert_select "main input[name='link[title]'][value=?]", link.title

    patch link_path(link), params: { link: { title: "Updated reference" } }
    assert_redirected_to link_path(link)
  end

  test "project links keep their project routes" do
    project = Projects::Project.create!(account: @account, user: @user, name: "Kitchen", status: "active", priority: "medium")
    link = Projects::Link.create!(account: @account, title: "Reference", url: "https://example.com", link_type: "reference")
    project.links << link

    get project_links_path(project)
    assert_response :success
    assert_select "main h1 a[href=?]", project_path(project), text: project.name
    assert_select "main a[href=?]", new_project_link_path(project)
    assert_select "main a[href=?]", project_link_path(project, link), text: link.title

    get project_link_path(project, link)
    assert_response :success
    assert_select "main a[href=?]", edit_project_link_path(project, link)

    get edit_project_link_path(project, link)
    assert_response :success
    assert_select "main form[action=?]", project_link_path(project, link)
  end
end
