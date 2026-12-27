require "test_helper"

class ProjectDocumentLinksTest < ActionDispatch::IntegrationTest
  setup do
    @account = accounts(:one)
    @user = users(:one)
    @project = Projects::Project.create!(account: @account, user: @user, name: "Reference project")
    @other_project = Projects::Project.create!(account: @account, user: @user, name: "Original project")
    @doc = Projects::Doc.create!(account: @account, title: "Document to reuse", doc_type: "note", content: "Original text")
    @other_project.docs << @doc
    sign_in_as(@user, @account)
  end

  test "the project page links one existing document without duplicating or moving it" do
    get project_path(@project)
    assert_select "a[href=?]", new_project_document_link_path(@project), text: "Link existing document"
    assert_select "a[href=?]", new_project_doc_path(@project), text: "New Document"

    assert_no_difference("Projects::Doc.count") do
      2.times do
        post project_document_links_path(@project), params: { doc_id: @doc.id }
        assert_redirected_to project_path(@project)
      end
    end

    assert_equal [ @doc.id ], @project.docs.ids
    assert_equal [ @doc.id ], @other_project.docs.ids

    follow_redirect!
    assert_select "a[href=?]", project_doc_path(@project, @doc), text: @doc.title
    get new_project_document_link_path(@project)
    assert_select "[role='option']", text: @doc.title, count: 0
  end

  test "another account's document is unavailable in the picker and cannot be linked" do
    outside_doc = Projects::Doc.create!(account: accounts(:two), title: "Outside document", doc_type: "note")
    get new_project_document_link_path(@project)
    assert_select "[role='option']", text: @doc.title
    assert_select "[role='option']", text: outside_doc.title, count: 0

    assert_no_difference("Projects::ProjectDoc.count") do
      post project_document_links_path(@project), params: { doc_id: outside_doc.id }
    end
    assert_redirected_to new_project_document_link_path(@project)
  end

  test "removing a document from a project keeps the original and other links" do
    @project.docs << @doc

    assert_no_difference("Projects::Doc.count") do
      delete project_doc_path(@project, @doc)
    end
    assert_redirected_to project_docs_path(@project)
    assert_empty @project.docs.reload
    assert_equal [ @doc.id ], @other_project.docs.ids
    assert_equal "Original text", @doc.reload.content
  end
end
