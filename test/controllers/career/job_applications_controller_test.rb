require "test_helper"

class Career::JobApplicationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @account = accounts(:one)
    sign_in_as(@user, @account)

    @company = Career::Company.create!(account: @account, name: "Acme Corp")
    @job_application = Career::JobApplication.create!(
      account: @account,
      company: @company,
      role_title: "Rails Engineer",
      status: "saved"
    )
  end

  test "should get index" do
    get career_job_applications_path
    assert_response :success
    assert_select "h1", "Career applications"
  end

  test "should create job application" do
    get new_career_job_application_path
    assert_response :success
    assert_select "textarea[name='career_job_application[comment]']", count: 0

    assert_difference("Career::JobApplication.count", 1) do
      post career_job_applications_path, params: {
        career_job_application: {
          company_name: "New Co",
          role_title: "Backend",
          status: "saved"
        }
      }
    end

    assert_redirected_to career_job_application_path(Career::JobApplication.last)
  end

  test "should update status" do
    patch career_job_application_path(@job_application), params: {
      career_job_application: {
        status: "applied"
      }
    }

    assert_redirected_to career_job_application_path(@job_application)
    assert_equal "applied", @job_application.reload.status
  end

  test "both status forms offer a note that appears on the status event" do
    forms = [
      [ career_job_application_path(@job_application), "interviewing", "The recruiter invited me to interview." ],
      [ edit_career_job_application_path(@job_application), "withdrawn", "I am pursuing another role." ]
    ]
    forms.each do |path, status, note|
      get path
      assert_response :success
      assert_select "textarea[name='career_job_application[comment]']:not([required])", count: 1

      assert_difference -> { @job_application.events.count }, 1 do
        patch career_job_application_path(@job_application), params: { career_job_application: { status: status, comment: note } }
      end

      event = @job_application.events.order(:id).last
      assert_equal status, @job_application.reload.status
      assert_equal note, event.metadata.fetch("note")
      follow_redirect!
      assert_select "[id='#{ActionView::RecordIdentifier.dom_id(event)}']" do
        assert_select "p", text: event.event_type.humanize
        assert_select "p", text: event.occurred_at.strftime("%Y-%m-%d %H:%M")
        assert_select "p", text: /#{Regexp.escape(note)}/
      end
    end
  end

  test "rejects a non-string status note without changing the application" do
    assert_no_difference -> { @job_application.events.count } do
      patch career_job_application_path(@job_application), params: {
        career_job_application: { status: "withdrawn", comment: { text: "Reason" } }
      }
    end

    assert_response :unprocessable_entity
    assert_equal "saved", @job_application.reload.status
  end

  test "manual timeline events use the shared note rules" do
    path = create_event_career_job_application_path(@job_application)
    get career_job_application_path(@job_application)
    assert_select "input[name='career_event[metadata][note]']:not([required])", count: 1

    assert_difference -> { @job_application.events.count }, 1 do
      post path, params: { career_event: { event_type: "note", metadata: { note: "Discussed next steps." } } }
    end
    assert_equal "Discussed next steps.", @job_application.events.order(:id).last.metadata.fetch("note")

    assert_difference -> { @job_application.events.count }, 1 do
      post path, params: { career_event: { event_type: "note", metadata: { note: " \t ", title: "Follow up" } } }
    end
    assert_equal({ "title" => "Follow up" }, @job_application.events.order(:id).last.metadata)

    assert_no_difference -> { @job_application.events.count } do
      post path, params: { career_event: { event_type: "note", metadata: { note: 42 } } }, as: :json
    end
    assert_equal "saved", @job_application.reload.status
  end

  test "should filter by needs action" do
    Projects::Task.create!(
      account: @account,
      user: @user,
      title: "Follow up",
      status: "backlog",
      priority: "medium",
      taskable: @job_application
    )

    get career_job_applications_path, params: { needs_action: "1" }
    assert_response :success
    assert_select "h2", text: /Rails Engineer/
  end

  test "should create suggested task" do
    assert_difference("Projects::Task.count", 1) do
      post create_suggested_task_career_job_application_path(@job_application), params: { template_key: "research_company" }
    end

    assert_redirected_to career_job_application_path(@job_application)
    task = Projects::Task.order(:created_at).last
    assert_equal @job_application, task.taskable
    assert_equal "career_template", task.metadata["source"]
    assert_equal "research_company", task.metadata["template_key"]
  end

  test "should prevent duplicate pending suggested task" do
    Projects::Task.create!(
      account: @account,
      user: @user,
      taskable: @job_application,
      title: "Research company",
      status: "backlog",
      priority: "medium",
      metadata: { source: "career_template", template_key: "research_company" }
    )

    assert_no_difference("Projects::Task.count") do
      post create_suggested_task_career_job_application_path(@job_application), params: { template_key: "research_company" }
    end

    assert_redirected_to career_job_application_path(@job_application)
  end

  test "show links documents to career doc panel" do
    doc = Projects::Doc.create!(
      account: @account,
      documentable: @job_application,
      title: "Interview notes",
      doc_type: "note",
      content: "Bring up **Rails** work."
    )

    get career_job_application_path(@job_application)

    assert_response :success
    assert_select "a[data-turbo-frame='career_doc_panel'][href='#{doc_path(doc)}']", text: "Interview notes"
  end

  test "career doc panel renders document content" do
    doc = Projects::Doc.create!(
      account: @account,
      documentable: @job_application,
      title: "Interview notes",
      doc_type: "note",
      content: "Bring up **Rails** work."
    )

    get doc_path(doc), headers: { "Turbo-Frame" => "career_doc_panel" }

    assert_response :success
    assert_select "turbo-frame#career_doc_panel"
    assert_select "h2", "Interview notes"
    assert_select "a[href='#{edit_doc_path(doc)}']", "Edit"
    assert_select ".markdown-content strong", "Rails"
  end
end
