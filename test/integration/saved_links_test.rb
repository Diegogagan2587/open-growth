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

  test "creating a link from a standalone document returns to that document" do
    doc = Projects::Doc.create!(account: @account, title: "Reference notes", doc_type: "note")
    get doc_path(doc)
    assert_select "a[href=?]", new_link_path(return_to_doc_id: doc.id)

    get new_link_path(return_to_doc_id: doc.id)
    assert_select "input[name='link[return_to_doc_id]'][value=?]", doc.id.to_s

    assert_difference("Projects::Link.count") do
      post links_path, params: { link: {
        title: "Document reference", url: "https://example.com/reference", link_type: "reference", return_to_doc_id: doc.id
      } }
    end
    assert_redirected_to doc_path(doc)
    follow_redirect!
    assert_response :success
    assert_select "main h3", text: "Document reference"
  end

  test "creating a link from a project document returns to that project document" do
    project = Projects::Project.create!(account: @account, user: @user, name: "Project reference", status: "active", priority: "medium")
    doc = project.docs.create!(account: @account, title: "Project notes", doc_type: "note")

    post links_path, params: { link: {
      title: "Project reference", url: "https://example.com/project", link_type: "reference",
      return_to_doc_id: doc.id, return_to_project_id: project.id
    } }

    assert_redirected_to project_doc_path(project, doc)
    follow_redirect!
    assert_response :success
    assert_select "main h3", text: "Project reference"
  end

  test "attaching an existing link returns to the standalone document" do
    doc = Projects::Doc.create!(account: @account, title: "Standalone reference", doc_type: "note")
    link = Projects::Link.create!(account: @account, title: "Existing reference", url: "https://example.com/reference", link_type: "reference")

    assert_no_difference("Projects::Link.count") do
      post doc_doc_links_path(doc), params: { link_id: link.id }
    end
    assert_redirected_to doc_path(doc)
    follow_redirect!
    assert_response :success
    assert_select "main h3", text: link.title
  end

  test "removing a link from a standalone document keeps it in Saved Links" do
    doc = Projects::Doc.create!(account: @account, title: "Standalone reference", doc_type: "note")
    link = Projects::Link.create!(account: @account, title: "Existing reference", url: "https://example.com/reference", link_type: "reference")
    doc.links << link

    assert_no_difference("Projects::Link.count") do
      delete doc_doc_link_path(doc, link)
    end
    assert_redirected_to doc_path(doc)
    follow_redirect!
    assert_response :success
    assert_select "main h3", text: link.title, count: 0
    assert Projects::Link.exists?(link.id)
  end

  test "attaching and removing links returns to the document view that submitted the form" do
    project = Projects::Project.create!(account: @account, user: @user, name: "Reference project", status: "active", priority: "medium")
    doc = project.docs.create!(account: @account, title: "Project reference", doc_type: "note")
    link = Projects::Link.create!(account: @account, title: "Existing reference", url: "https://example.com/reference", link_type: "reference")

    { doc_path(doc) => {}, project_doc_path(project, doc) => { project_id: project.id } }.each do |document_path, context|
      attach_path = doc_doc_links_path(doc, **context)
      remove_path = doc_doc_link_path(doc, link, **context)

      get document_path
      assert_select "main form[action=?]", attach_path
      post attach_path, params: { link_id: link.id }
      assert_redirected_to document_path
      follow_redirect!
      assert_select "main form[action=?]", remove_path

      delete remove_path
      assert_redirected_to document_path
      assert_not doc.links.exists?(link.id)
    end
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
