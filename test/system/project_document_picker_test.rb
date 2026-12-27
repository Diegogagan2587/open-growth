require "application_system_test_case"

class ProjectDocumentPickerTest < ApplicationSystemTestCase
  test "find an existing document from an empty project and safely unlink it" do
    account = accounts(:one)
    user = users(:one)
    project = Projects::Project.create!(account: account, user: user, name: "Project for references")
    doc = Projects::Doc.create!(account: account, title: "Retrospective notes", doc_type: "note", content: "Keep the original")
    Projects::Doc.create!(account: account, title: "Architecture decisions", doc_type: "note")

    visit new_session_path
    fill_in "email_address", with: user.email_address
    fill_in "password", with: "password"
    click_button I18n.t("sessions.submit")
    assert_no_current_path new_session_path

    visit project_path(project)
    find_link("Link existing document").send_keys(:enter)
    assert_current_path new_project_document_link_path(project)
    search = find("[role='combobox'][aria-label='Document']")
    search.set("Retro")
    assert_selector "[role='option']", text: "Retrospective notes"
    assert_no_selector "[role='option']", text: "Architecture decisions"
    search.send_keys(:down, :enter)
    find_button("Link document").send_keys(:enter)

    assert_current_path project_path(project)
    find_link(doc.title).send_keys(:enter)
    assert_selector "h1", text: doc.title
    find_link("Unlink from project").send_keys(:enter)
    assert_current_path project_docs_path(project)
    assert_no_link doc.title

    visit doc_path(doc)
    assert_text "Keep the original"
  end
end
