require "test_helper"

class Career::JobApplicationWritesTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @account = Account.create!(name: "Career write test")
    @user = users(:one)
  end

  teardown do
    @account.destroy!
  end

  test "concurrent posting and submission retries preserve one record and one event per action" do
    params = { company_name: "Acme", role_title: "Engineer", job_url: "https://example.org/role/5" }

    ids = concurrently do
      posting = Career::JobApplication.save_discovered_posting(account: Account.find(@account.id), user: @user, params: params)
      posting.id
    end
    assert_equal 1, ids.uniq.size
    assert_equal 1, @account.career_job_applications.count
    assert_equal 1, @account.career_events.where(event_type: "found").count

    submissions = concurrently do
      application = @account.career_job_applications.find(ids.first)
      application.record_submission!(actor: @user)
      application.id
    end
    assert_equal ids, submissions
    assert_equal 1, @account.career_events.where(event_type: "applied").count
  end

  test "rolls back the application status and date when writing the event fails" do
    result = Career::JobApplications::CreateService.call(
      account: @account, user: @user, params: { company_name: "Acme", role_title: "Engineer" }
    )
    application = result.job_application
    reject_event = ->(event) do
      if event.job_application == application && event.event_type == "applied"
        event.errors.add(:base, "Could not save application event")
        raise ActiveRecord::RecordInvalid, event
      end
    end

    Career::Event.set_callback(:create, :before, reject_event)
    assert_raises(ActiveRecord::RecordInvalid) do
      application.record_submission!(actor: @user)
    end
    assert_raises(ActiveRecord::RecordInvalid) do
      application.reload.update_status!({ status: "applied" }, actor: @user, comment: "Application sent.")
    end
    assert_equal "saved", application.reload.status
    assert_nil application.applied_on
    assert_equal [ "found" ], application.events.pluck(:event_type)
  ensure
    Career::Event.skip_callback(:create, :before, reject_event) if reject_event
  end

  private

  def concurrently
    ready = Queue.new
    start = Queue.new
    workers = Array.new(2) do
      Thread.new do
        Rails.application.executor.wrap do
          ready << true
          start.pop
          yield
        end
      end
    end
    workers.size.times { ready.pop }
    workers.size.times { start << true }
    workers.map(&:value)
  end
end
