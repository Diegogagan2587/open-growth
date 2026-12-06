require "test_helper"

class Career::JobApplicationTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:one)
    @user = users(:one)
    @company = Career::Company.create!(account: @account, name: "Acme")
  end

  test "validates status inclusion" do
    job_application = Career::JobApplication.new(
      account: @account,
      company: @company,
      role_title: "Rails Engineer",
      status: "invalid"
    )

    assert_not job_application.valid?
    assert_includes job_application.errors[:status], "is not included in the list"
  end

  test "saving a discovered posting with salary requires a disclosed currency" do
    params = { company_name: "Acme", role_title: "Engineer", job_url: "https://example.org/role", salary_min: 50_000 }

    error = assert_raises(ArgumentError) do
      Career::JobApplication.save_discovered_posting(account: @account, user: @user, params: params)
    end
    assert_match(/disclosed currency/, error.message)

    posting = Career::JobApplication.save_discovered_posting(
      account: @account, user: @user, params: params.merge(currency: "MXN")
    )
    assert_equal "MXN", posting.salary_currency
  end

  test "recording submission applies the posting and records when it was submitted" do
    posting = Career::JobApplication.create!(account: @account, company: @company, role_title: "Engineer")
    submitted_at = Time.iso8601("2026-11-09T19:30:00-06:00")

    posting.record_submission!(actor: @user, submitted_at: submitted_at)

    assert_equal "applied", posting.reload.status
    assert_equal Date.new(2026, 11, 9), posting.applied_on
    assert_equal submitted_at, posting.submission_event.occurred_at
  end

  test "preserves hash-routed posting identities on save retries" do
    params = { company_name: "Acme", role_title: "Engineer" }

    first = Career::JobApplication.save_discovered_posting(
      account: @account, user: @user, params: params.merge(job_url: "https://example.org/#/jobs/42")
    )
    second = Career::JobApplication.save_discovered_posting(
      account: @account, user: @user, params: params.merge(job_url: "https://example.org/#/jobs/43")
    )
    repeated = Career::JobApplication.save_discovered_posting(
      account: @account, user: @user, params: params.merge(job_url: "https://EXAMPLE.org:443/#/jobs/42")
    )

    assert_not_equal first.id, second.id
    assert_equal first.id, repeated.id
  end

  test "recording a missing submission preserves a later status and its timestamp on retry" do
    posting = Career::JobApplication.create!(
      account: @account, company: @company, role_title: "Engineer", status: "interviewing"
    )
    timestamp = Time.iso8601("2026-11-09T19:30:00-06:00")

    posting.record_submission!(actor: @user, submitted_at: timestamp)

    assert_equal "interviewing", posting.reload.status
    assert_equal Date.new(2026, 11, 9), posting.applied_on
    original = posting.submission_event
    assert_equal timestamp, original.occurred_at

    posting.events.create!(account: @account, event_type: "applied", occurred_at: timestamp - 1.day)
    posting.record_submission!(actor: @user, submitted_at: timestamp + 1.day)

    assert_equal original, posting.submission_event
    assert_equal "interviewing", posting.reload.status
    assert_equal 2, posting.events.where(event_type: "applied").count
  end

  test "has polymorphic associations" do
    job_application = Career::JobApplication.create!(
      account: @account,
      company: @company,
      role_title: "Ruby Developer",
      status: "saved"
    )

    task = Projects::Task.create!(
      account: @account,
      user: @user,
      title: "Follow up",
      status: "backlog",
      priority: "medium",
      taskable: job_application
    )

    assert_equal job_application, task.taskable
    assert_includes job_application.tasks, task
  end
end
