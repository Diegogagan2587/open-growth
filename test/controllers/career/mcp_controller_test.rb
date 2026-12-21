require "test_helper"

class Career::McpControllerTest < ActionDispatch::IntegrationTest
  ENDPOINT = "/mcp/career"
  RESOURCE = "https://dashboard.dvloper-z.com#{ENDPOINT}"
  REDIRECT_URI = "http://localhost:8765/callback"
  VERIFIER = "a" * 43
  PROTOCOL = "2025-11-25"

  setup do
    host! "dashboard.dvloper-z.com"
    @client = Doorkeeper::Application.create!(
      name: "Test MCP client", redirect_uri: REDIRECT_URI, confidential: false, scopes: "career:read career:write"
    )
    @posting = create_posting(accounts(:one), "Rails Engineer")
    @other_posting = create_posting(accounts(:two), "Private opportunity")
  end

  test "routes MCP requests to the career MCP controller" do
    { post: "create", get: "show", delete: "destroy" }.each do |method, action|
      assert_recognizes({ controller: "career/mcp", action: action }, { path: ENDPOINT, method: method })
    end
  end

  test "publishes resource and authorization metadata and challenges unauthenticated callers" do
    get "/.well-known/oauth-protected-resource/mcp/career"
    assert_response :success
    assert_equal RESOURCE, response.parsed_body.fetch("resource")

    get "/.well-known/oauth-authorization-server"
    assert_response :success
    assert_equal [ "S256" ], response.parsed_body.fetch("code_challenge_methods_supported")

    rpc("initialize", {}, token: nil)
    assert_response :unauthorized
    assert_match %r{resource_metadata="https://dashboard.dvloper-z.com/\.well-known/}, response.headers["WWW-Authenticate"]
  end

  test "uses Rails login and binds consent to the approved household" do
    get "/oauth/authorize", params: authorization_params
    assert_redirected_to new_session_path

    second_membership = AccountMembership.create!(user: users(:one), account: accounts(:two), role: "member")
    sign_in_as(users(:one), accounts(:one))
    get "/oauth/authorize", params: authorization_params
    assert_response :success
    assert_select "main", text: /Test Account 1/
    consent = css_select("input[name=consent]").first["value"]

    post account_switch_path, params: { account_id: second_membership.account_id }
    post "/oauth/authorize", params: { consent: consent }
    assert_response :forbidden

    token = connect(scopes: "career:read", account: accounts(:two))
    assert_equal @other_posting.id, call_tool("get_job_application", { id: @other_posting.id }, token: token).dig("structuredContent", "id")
    assert call_tool("get_job_application", { id: @posting.id }, token: token).fetch("isError")

    second_membership.destroy!
    rpc("tools/list", {}, token: token)
    assert_response :unauthorized
  end

  test "rejects an unregistered callback and invalid resource or PKCE method" do
    sign_in_as(users(:one), accounts(:one))

    get "/oauth/authorize", params: authorization_params.merge(redirect_uri: "http://localhost:8766/callback")
    assert_response :bad_request

    get "/oauth/authorize", params: authorization_params.merge(resource: "https://example.org")
    assert_response :bad_request

    get "/oauth/authorize", params: authorization_params.merge(code_challenge_method: "plain")
    assert_response :bad_request
  end

  test "exchanges a code once with PKCE and refreshes and revokes the scoped credential" do
    code = authorize_code
    exchange_code(code, code_verifier: "b" * 43)
    assert_response :bad_request
    exchange_code(code, resource: "https://example.org")
    assert_response :bad_request

    exchange_code(code)
    assert_response :success
    credentials = response.parsed_body

    exchange_code(code)
    assert_response :bad_request

    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: credentials.fetch("refresh_token"), client_id: @client.uid, resource: RESOURCE }
    assert_response :success
    refreshed = response.parsed_body.fetch("access_token")
    rpc("tools/list", {}, token: refreshed)
    assert_response :success

    post "/oauth/revoke", params: { token: refreshed, client_id: @client.uid }
    assert_response :success
    rpc("tools/list", {}, token: refreshed)
    assert_response :unauthorized
  end

  test "negotiates MCP, lists tool schemas, and reads an existing posting without creating anything" do
    token = connect
    assert_no_difference [ "Career::JobApplication.count", "Career::Event.count" ] do
      result = rpc("initialize", { protocolVersion: PROTOCOL, capabilities: {}, clientInfo: { name: "integration", version: "1" } }, token: token)
      assert_equal PROTOCOL, result.dig("result", "protocolVersion")

      rpc("notifications/initialized", {}, token: token, id: nil)
      assert_response :accepted

      tools = rpc("tools/list", {}, token: token).dig("result", "tools")
      assert_equal 10, tools.size
      assert tools.all? { |tool| tool["description"].present? && tool.dig("inputSchema", "type") == "object" }
      assert_equal %w[get_career_application_profile get_financial_transaction get_job_application list_financial_transactions list_job_applications], tools.select { |tool| tool.dig("annotations", "readOnlyHint") }.pluck("name").sort
      status_schema = tools.find { |tool| tool.fetch("name") == "update_job_application_status" }.fetch("inputSchema")
      assert_equal %w[id status], status_schema.fetch("required").sort
      assert_equal "string", status_schema.dig("properties", "comment", "type")
      save_tool = tools.find { |tool| tool.fetch("name") == "save_job_posting" }
      assert_includes save_tool.fetch("description"), "fit score"
      assert_not_includes save_tool.dig("inputSchema", "required"), "fit_score"
      edit_schema = tools.find { |tool| tool.fetch("name") == "update_job_application" }.fetch("inputSchema")
      assert_equal [ "id" ], edit_schema.fetch("required")
      assert_equal save_tool.dig("inputSchema", "properties", "fit_score"), edit_schema.dig("properties", "fit_score")
      assert_not edit_schema.fetch("properties").key?("status")

      list = call_tool("list_job_applications", { status: "saved", limit: 1 }, token: token)
      assert_equal [ @posting.id ], list.dig("structuredContent", "job_applications").pluck("id")
      detail = call_tool("get_job_application", { id: @posting.id }, token: token)
      assert_equal @posting.id, detail.dig("structuredContent", "id")
      assert_equal "https://dashboard.dvloper-z.com/career/job_applications/#{@posting.id}", detail.dig("structuredContent", "record_url")
    end
  end

  test "authenticates a read-only token issued from settings and scopes it to one household" do
    credential = Career::McpAccessToken.issue!(
      account_membership: account_memberships(:one),
      name: "ChatGPT Desktop",
      scopes: [ "career:read" ],
      audience: RESOURCE
    )

    assert_no_difference [ "Career::JobApplication.count", "Career::Event.count" ] do
      listing = call_tool("list_job_applications", {}, token: credential.plaintext_token)
      assert_equal [ @posting.id ], listing.dig("structuredContent", "job_applications").pluck("id")

      other_household = call_tool("get_job_application", { id: @other_posting.id }, token: credential.plaintext_token)
      assert other_household.fetch("isError")

      denied_write = call_tool("save_job_posting", {
        company_name: "Acme", role_title: "Engineer", job_url: "https://example.org/new"
      }, token: credential.plaintext_token)
      assert denied_write.fetch("isError")
    end
  end

  test "denies browser origin, cookie-only, insufficient scope, and cross-account writes" do
    token = connect(scopes: "career:read")
    rpc("tools/list", {}, token: token, headers: { "Origin" => "https://other.example" })
    assert_response :forbidden
    rpc("tools/list", {}, token: nil)
    assert_response :unauthorized

    rejected = call_tool("save_job_posting", { company_name: "Acme", role_title: "Engineer", job_url: "https://example.org/new" }, token: token)
    assert rejected.fetch("isError")
    assert rejected.dig("_meta", "mcp/www_authenticate").present?

    assert_no_difference -> { @posting.events.count } do
      assert call_tool("update_job_application_status", { id: @posting.id, status: "withdrawn", comment: "Private" }, token: token).fetch("isError")
    end
    assert_equal "saved", @posting.reload.status

    full_token = connect
    assert call_tool("record_job_application_submission", { id: @other_posting.id }, token: full_token).fetch("isError")
    assert_no_difference -> { @other_posting.events.count } do
      assert call_tool("update_job_application_status", { id: @other_posting.id, status: "interviewing", comment: "Private" }, token: full_token).fetch("isError")
    end
    assert_equal "saved", @other_posting.reload.status
  end

  test "edits only supplied posting details and preserves the application history" do
    token = connect
    @posting.update!(status: "applied", applied_on: Date.new(2026, 10, 3), notes: "Keep these notes.")
    @posting.events.create!(account: @posting.account, event_type: "applied", occurred_at: Time.current)
    attributes = { id: @posting.id, fit_score: 87, job_description: "Build Rails services.", company_name: "acme", found_on: "2026-10-02" }
    company_id = @posting.career_company_id

    assert_no_difference [ "Career::JobApplication.count", "Career::Company.count", "Career::Event.count" ] do
      2.times do
        result = call_tool("update_job_application", attributes, token: token).fetch("structuredContent")
        assert_equal @posting.id, result.fetch("id")
        assert_equal "applied", result.fetch("status")
      end
    end

    detail = call_tool("get_job_application", { id: @posting.id }, token: token).fetch("structuredContent")
    assert_equal [ 87, "Build Rails services.", "Keep these notes.", "2026-10-02", "2026-10-03" ],
      detail.values_at("fit_score", "job_description", "notes", "found_on", "applied_on")
    assert_equal company_id, @posting.reload.career_company_id
  end

  test "rejects invalid edits atomically and restricts edits to authorized household records" do
    read_token = connect(scopes: "career:read")
    token = connect

    assert_no_difference [ "Career::Company.count", "Career::Event.count" ] do
      assert call_tool("update_job_application", { id: @posting.id, fit_score: 80 }, token: read_token).fetch("isError")
      assert call_tool("update_job_application", { id: @other_posting.id, fit_score: 80 }, token: token).fetch("isError")
      assert call_tool("update_job_application", { id: @posting.id, role_title: "   ", company_name: "Uncommitted Co", fit_score: 80 }, token: token).fetch("isError")
      assert call_tool("update_job_application", { id: @posting.id, job_url: "file:///tmp/posting", fit_score: 80 }, token: token).fetch("isError")
      assert call_tool("update_job_application", { id: @posting.id, fit_score: 101 }, token: token).fetch("isError")
      assert call_tool("update_job_application", { id: @posting.id, status: "withdrawn" }, token: token).fetch("isError")
    end
    assert_nil @posting.reload.fit_score
    assert_nil @other_posting.reload.fit_score
    assert_equal "saved", @posting.status
  end

  test "status comment appears on the timestamped timeline event and retries preserve it" do
    token = connect
    note = "I’m focusing on the Mid-Level Rails role (#12)."
    arguments = { id: @posting.id, status: "withdrawn", comment: note }

    freeze_time do
      assert_difference -> { @posting.events.count }, 1 do
        result = call_tool("update_job_application_status", arguments, token: token)
        assert_equal "withdrawn", result.dig("structuredContent", "status")
      end
      assert_no_difference -> { @posting.events.count } do
        [ arguments, arguments.merge(comment: "Different reason") ].each do |retry_arguments|
          result = call_tool("update_job_application_status", retry_arguments, token: token)
          assert_equal "withdrawn", result.dig("structuredContent", "status")
        end
      end

      event = @posting.events.find_by!(event_type: "withdrawn")
      assert_equal Time.current, event.occurred_at
      assert_equal({ "from" => "saved", "to" => "withdrawn", "updated_by_id" => users(:one).id, "note" => note }, event.metadata)

      get career_job_application_path(@posting)
      assert_response :success
      assert_select "[id='#{ActionView::RecordIdentifier.dom_id(event)}']" do
        assert_select "p", text: "Withdrawn"
        assert_select "p", text: event.occurred_at.strftime("%Y-%m-%d %H:%M")
        assert_select "p", text: /#{Regexp.escape(note)}/
      end
    end
  end

  test "status updates accept omitted and blank comments and reject non-string comments" do
    token = connect
    arguments = { id: @posting.id, status: "interviewing" }

    assert_no_difference -> { @posting.events.count } do
      response = rpc("tools/call", { name: "update_job_application_status", arguments: arguments.merge(comment: 42) }, token: token)
      assert response.dig("result", "isError") || response.key?("error")
    end
    assert_equal "saved", @posting.reload.status

    [ arguments, arguments.merge(status: "offer", comment: " \t ") ].each do |status_arguments|
      assert_difference -> { @posting.events.count }, 1 do
        result = call_tool("update_job_application_status", status_arguments, token: token)
        assert_equal status_arguments.fetch(:status), result.dig("structuredContent", "status")
      end
      assert_not @posting.events.order(:id).last.metadata.key?("note")
    end
  end

  test "does not expose associations with another household on a legacy posting" do
    @posting.update_column(:career_company_id, @other_posting.career_company_id)
    token = connect

    listing = call_tool("list_job_applications", {}, token: token).dig("structuredContent", "job_applications")
    assert_nil listing.first.fetch("company_name")
    detail = call_tool("get_job_application", { id: @posting.id }, token: token).fetch("structuredContent")
    assert_nil detail.fetch("company_name")
  end

  test "reuses existing URLs and preserves date-only legacy submissions" do
    @posting.update!(status: "interviewing", applied_on: Date.new(2026, 10, 3))
    token = connect

    assert_no_difference [ "Career::JobApplication.count", "Career::Event.count" ] do
      saved = call_tool("save_job_posting", {
        company_name: "Acme", role_title: "Engineer", job_url: "https://EXAMPLE.org:443/existing#details"
      }, token: token).fetch("structuredContent")
      assert_equal @posting.id, saved.fetch("id")

      submission = call_tool("record_job_application_submission", { id: @posting.id }, token: token).fetch("structuredContent")
      assert_equal "interviewing", submission.fetch("status")
      assert_equal "2026-10-03", submission.fetch("applied_on")
      assert_nil submission.fetch("submitted_at")
    end
  end

  test "rejects invalid posting and submission dates before writing" do
    token = connect

    assert_no_difference [ "Career::JobApplication.count", "Career::Event.count" ] do
      posting = call_tool("save_job_posting", {
        company_name: "Acme", role_title: "Engineer", job_url: "https://example.org/new", found_on: "2026-02-30"
      }, token: token)
      assert posting.fetch("isError")

      %w[2026-10-03T12:30:00 2026-02-30T12:30:00Z 2026-10-03T12:30:00+25:00].each do |invalid_timestamp|
        submission = call_tool("record_job_application_submission", {
          id: @posting.id, submitted_at: invalid_timestamp
        }, token: token)
        assert submission.fetch("isError")
      end
    end

    assert_equal "saved", @posting.reload.status
    assert_nil @posting.applied_on
  end

  test "limits tool calls for a household membership" do
    token = connect
    previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new

    freeze_time do
      120.times { call_tool("list_job_applications", { limit: 1 }, token: token) }
      limited = call_tool("list_job_applications", { limit: 1 }, token: token)

      assert limited.fetch("isError")
      assert_match(/Too many career tool calls/, limited.dig("content", 0, "text"))
    end
  ensure
    Rails.cache = previous_cache if previous_cache
  end

  test "saves and submits idempotently and uses normal status validation" do
    token = connect
    params = { company_name: "Example", role_title: "Platform Engineer", job_url: "https://EXAMPLE.org:443/roles/1?job=42#description", fit_score: 90 }
    first = nil
    assert_difference [ "Career::JobApplication.count", "Career::Event.count" ], 1 do
      first = call_tool("save_job_posting", params, token: token).fetch("structuredContent")
      retry_result = call_tool("save_job_posting", params.merge(job_url: "https://example.org/roles/1?job=42", notes: "retry"), token: token)
      assert_equal first, retry_result.fetch("structuredContent")
    end
    assert_equal "saved", first.fetch("status")
    record = Career::JobApplication.find(first.fetch("id"))
    assert_equal 90, record.fit_score
    assert_nil record.applied_on
    assert_nil record.notes

    assert_difference "Career::Event.where(event_type: 'applied').count", 1 do
      submission = call_tool("record_job_application_submission", { id: record.id, submitted_at: "2026-10-03T12:30:00-06:00" }, token: token).fetch("structuredContent")
      assert_equal record.id, submission.fetch("id")
      assert_equal "applied", submission.fetch("status")
      assert_equal "2026-10-03T18:30:00Z", submission.fetch("submitted_at")

      invalid = call_tool("update_job_application_status", { id: record.id, status: "unsupported" }, token: token)
      assert invalid.fetch("isError")
      assert_equal "applied", record.reload.status

      call_tool("update_job_application_status", { id: record.id, status: "interviewing" }, token: token)
      repeat = call_tool("record_job_application_submission", { id: record.id }, token: token).fetch("structuredContent")
      assert_equal "interviewing", repeat.fetch("status")
      assert_equal submission.fetch("submitted_at"), repeat.fetch("submitted_at")
    end
  end

  test "application profile requires owner opt-in and returns both salary preferences" do
    profile = accounts(:one).create_career_profile!(
      applicant_name: "Alex Developer", email: "alex@example.test",
      salary_ask_amount: "6432.50", salary_ask_currency: "USD", salary_ask_period: "month",
      salary_floor_amount: "5100", salary_floor_currency: "USD", salary_floor_period: "month",
      experience: { "production_jobs" => [], "paid_rails_roles" => [
        { "role" => "Developer", "employer" => "Example", "started_on" => "2025-04" }
      ] }
    )
    assert call_tool("get_career_application_profile", {}, token: connect).fetch("isError")
    token = personal_token(accounts(:one), "career:read career:application")
    data = call_tool("get_career_application_profile", {
      job_id: @posting.id, fact_keys: [ "production_jobs", "paid_rails_roles", "Accessibility research" ]
    }, token: token).fetch("structuredContent")
    assert_equal profile.applicant_name, data.dig("contact", "applicant_name")
    assert_equal "6432.50", data.dig("salary_ask", "amount")
    assert_includes data.fetch("experience"), { "topic" => "Production jobs", "detail" => "No experience reported." }
    role = data.fetch("experience").find { |entry| entry["engagement"] == "paid" }
    assert_equal "Developer", role.fetch("detail")
    assert_equal "Example", role.fetch("context")
    assert_equal "2025-04", role.fetch("started_on")
    assert_nil role["ended_on"]
    assert_includes data.fetch("missing_facts"), "Accessibility research"
    assert_not_includes data.fetch("missing_facts"), "paid_rails_roles"
    assert_equal({ "amount" => "5100.00", "currency" => "USD", "period" => "month" }, data.fetch("private_minimum"))
    assert call_tool("get_career_application_profile", { job_id: @other_posting.id }, token: token).fetch("isError")
    memberships = users(:one).account_memberships
    memberships.find_by!(account: accounts(:one)).update!(role: "member")
    assert call_tool("get_career_application_profile", {}, token: token).fetch("isError")
  end

  test "owners can save and retrieve experience from any profession" do
    account = accounts(:one)
    sign_in_as(users(:one), account)
    get career_profile_path
    assert_response :success
    assert_select "h2", text: "Experience"
    assert_select "details:not([open]) > summary", text: "Compensation preferences"
    assert_select "label[for='career_profile_applicant_name']", text: "Applicant name"
    assert_equal "career_profile[applicant_name]", css_select("form[action='/career/profile'] input[type='text']").first["name"]
    assert_select "summary", { text: "Paid Rails roles", count: 0 }

    entry = {
      topic: "Wayfinding design", context: "Public library renovation",
      detail: "Designed accessible signs and tested them with visitors.", engagement: "paid",
      started_on: "2024-07", ended_on: "2025-02"
    }
    patch career_profile_path, params: { career_profile: { applicant_name: "Alex" }, experience: { "0" => entry } }
    assert_redirected_to career_profile_path
    follow_redirect!
    assert_select "input[value='Wayfinding design']"

    token = personal_token(account, "career:read career:application")
    data = call_tool("get_career_application_profile", {
      job_id: @posting.id, fact_keys: [ "wayfinding design", "Exhibition lighting" ]
    }, token: token).fetch("structuredContent")
    assert_equal [ entry.stringify_keys ], data.fetch("experience")
    assert_includes data.fetch("missing_facts"), "Exhibition lighting"
    assert_not_includes data.fetch("missing_facts"), "wayfinding design"
    assert_not_includes data.fetch("missing_facts"), "paid_rails_roles"
  end

  test "profile editing uses the role in the selected account" do
    account = accounts(:two)
    AccountMembership.create!(account: account, user: users(:one), role: "member")
    profile = account.create_career_profile!(applicant_name: "Account owner")
    sign_in_as(users(:one), account)

    get career_profile_path
    assert_response :success
    assert_select "input[name='career_profile[applicant_name]']", count: 0

    patch career_profile_path, params: {
      career_profile: { applicant_name: "Attempted edit", notes: "Shared notes" },
      experience: { "0" => { topic: "Attempted entry" } }
    }
    assert_redirected_to career_profile_path
    assert_equal "Account owner", profile.reload.applicant_name
    assert_equal "Shared notes", profile.notes
    assert_empty profile.experience_entries
  end

  test "profile access includes every reusable field and record shown in Career" do
    account = accounts(:one)
    profile = account.create_career_profile!(
      applicant_name: "Alex", email: "alex@example.test", phone: "+15550100", location: "Mexico",
      linkedin_url: "https://example.test/linkedin", github_url: "https://example.test/github",
      website_url: "https://example.test/portfolio", resume_url: "https://example.test/resume",
      headline: "Designer", bio: "I design for public spaces.", elevator_pitch: "Accessible design",
      unique_selling_point: "User observation", cover_letter_snippet: "I enjoy civic work.",
      salary_preferences: "Open to a contract", notes: "Available in January"
    )
    link = profile.links.create!(name: "Case study", url: "https://example.test/case-study")
    story = profile.carl_stories.create!(
      behavioral_question: "Tell us about a project.", context: "Library", action: "Interviewed visitors",
      result: "Clearer signs", learning: "Observe navigation early"
    )
    token = personal_token(account, "career:read career:application")
    data = call_tool("get_career_application_profile", {}, token: token).fetch("structuredContent")
    assert_equal profile.slice(:applicant_name, :email, :phone, :location, :linkedin_url, :github_url), data.fetch("contact")
    assert_equal profile.slice(:website_url, :resume_url, :headline, :bio, :elevator_pitch, :unique_selling_point,
      :cover_letter_snippet, :salary_preferences, :notes), data.slice(
        "website_url", "resume_url", "headline", "bio", "elevator_pitch", "unique_selling_point",
        "cover_letter_snippet", "salary_preferences", "notes"
      )
    assert_equal [ link.slice(:id, :name, :url) ], data.fetch("links")
    assert_equal [ story.slice(:id, :behavioral_question, :context, :action, :result, :learning) ], data.fetch("carl_stories")

    other_token = personal_token(accounts(:two), "career:read career:application")
    other = call_tool("get_career_application_profile", {}, token: other_token).fetch("structuredContent")
    assert_nil other.fetch("notes")
    assert_empty other.fetch("links")
    assert_empty other.fetch("carl_stories")
  end

  test "OAuth profile access returns compensation without an extra scope" do
    @client.update!(scopes: "career:read career:write career:application")
    accounts(:one).create_career_profile!(salary_floor_amount: "60000", salary_floor_currency: "USD", salary_floor_period: "year")

    token = connect(scopes: "career:read career:application")
    data = call_tool("get_career_application_profile", {}, token: token).fetch("structuredContent")
    assert_equal "60000.00", data.dig("private_minimum", "amount")
  end

  test "profile edits require a separate grant and return the saved profile" do
    token = personal_token(accounts(:one), "career:read career:write career:application")
    arguments = { changes: { contact: { applicant_name: "Alex" } } }
    assert call_tool("update_career_application_profile", arguments, token: token).fetch("isError")
    assert_nil accounts(:one).career_profile

    editor = personal_token(accounts(:one), "career:read career:application career:application:write")
    arguments[:changes].merge!(
      bio: "Designs civic spaces", notes: "Available soon",
      salary_ask: { amount: "90000.50", currency: "USD", period: "year" },
      experience: [ { topic: "Accessibility", detail: "Tested library signs." } ],
      links: [ { name: "Case study", url: "https://example.test/library" } ],
      carl_stories: [ { behavioral_question: "How did you test it?", action: "Interviewed visitors" } ]
    )
    first = call_tool("update_career_application_profile", arguments, token: editor).fetch("structuredContent")
    retry_result = call_tool("update_career_application_profile", arguments, token: editor).fetch("structuredContent")
    assert_equal first, retry_result
    assert_equal "Alex", first.dig("contact", "applicant_name")
    assert_equal "90000.50", first.dig("salary_ask", "amount")
    assert_equal [ "Accessibility" ], first.fetch("experience").pluck("topic")
    assert_equal 1, first.fetch("links").size
    assert_equal 1, first.fetch("carl_stories").size

    edited = call_tool("update_career_application_profile", {
      changes: {
        contact: { phone: "5550100" }, salary_ask: { amount: "95000.00" }, notes: nil,
        links: [ { id: first.fetch("links").sole.fetch("id"), name: "Portfolio" } ],
        carl_stories: [ { id: first.fetch("carl_stories").sole.fetch("id"), result: "Clearer signs" } ]
      }
    }, token: editor).fetch("structuredContent")
    assert_equal "Alex", edited.dig("contact", "applicant_name")
    assert_equal "5550100", edited.dig("contact", "phone")
    assert_equal "Designs civic spaces", edited.fetch("bio")
    assert_nil edited.fetch("notes")
    assert_equal({ "amount" => "95000.00", "currency" => "USD", "period" => "year" }, edited.fetch("salary_ask"))
    assert_equal "Portfolio", edited.fetch("links").sole.fetch("name")
    assert_equal "https://example.test/library", edited.fetch("links").sole.fetch("url")
    assert_equal "Clearer signs", edited.fetch("carl_stories").sole.fetch("result")
    assert_equal first.fetch("experience"), edited.fetch("experience")
  end

  test "profile edits roll back across account boundaries and after invalid values" do
    account = accounts(:one)
    profile = account.create_career_profile!(headline: "Designer")
    other_profile = accounts(:two).create_career_profile!
    other_link = other_profile.links.create!(name: "Private", url: "https://example.test/private")
    token = personal_token(account, "career:read career:application career:application:write")

    foreign_edit = call_tool("update_career_application_profile", {
      changes: { headline: "Attempted edit", links: [ { name: "Example", url: "https://example.test" }, { id: other_link.id, name: "Attempted edit" } ] }
    }, token: token)
    assert foreign_edit.fetch("isError")
    assert_equal "Designer", profile.reload.headline
    assert_equal "Private", other_link.reload.name
    assert_empty profile.links

    invalid_edit = call_tool("update_career_application_profile", {
      changes: { headline: "Attempted edit", private_minimum: { amount: "500" } }
    }, token: token)
    assert invalid_edit.fetch("isError")
    assert_equal "Designer", profile.reload.headline
    assert_nil profile.salary_floor_amount

    account.account_memberships.find_by!(user: users(:one)).update!(role: "member")
    denied = call_tool("update_career_application_profile", { changes: { headline: "Attempted edit" } }, token: token)
    assert denied.fetch("isError")
    assert_equal "Designer", profile.reload.headline
  end

  test "OAuth owner can grant profile edits without granting job writes" do
    @client.update!(scopes: "career:read career:application career:application:write")
    token = connect(scopes: "career:read career:application career:application:write")

    result = call_tool("update_career_application_profile", { changes: { headline: "Designer" } }, token: token)
    assert_equal "Designer", result.dig("structuredContent", "headline")
    assert call_tool("update_job_application", { id: @posting.id, notes: "Attempted edit" }, token: token).fetch("isError")
  end

  private

  def personal_token(account, scopes)
    Career::McpAccessToken.issue!(
      account_membership: account.account_memberships.first!, name: "Integration", scopes: scopes, audience: RESOURCE
    ).plaintext_token
  end

  def create_posting(account, title)
    company = Career::Company.create!(account: account, name: "Acme")
    Career::JobApplication.create!(account: account, company: company, role_title: title, job_url: "https://example.org/existing")
  end

  def authorization_params
    {
      client_id: @client.uid, redirect_uri: REDIRECT_URI, response_type: "code",
      resource: RESOURCE, scope: "career:read career:write", state: "client-state",
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false), code_challenge_method: "S256"
    }
  end

  def authorize_code(scopes: "career:read career:write", account: accounts(:one))
    sign_in_as(users(:one), account)
    get "/oauth/authorize", params: authorization_params.merge(scope: scopes)
    assert_response :success
    consent = css_select("input[name=consent]").first["value"]
    post "/oauth/authorize", params: { consent: consent }
    assert_response :redirect
    callback = URI.parse(response.location)
    assert_equal REDIRECT_URI, callback.dup.tap { |uri| uri.query = nil }.to_s
    query = Rack::Utils.parse_query(callback.query)
    assert_equal "client-state", query.fetch("state")
    query.fetch("code")
  end

  def connect(**options)
    exchange_code(authorize_code(**options))
    assert_response :success
    response.parsed_body.fetch("access_token")
  end

  def exchange_code(code, **options)
    post "/oauth/token", params: {
      grant_type: "authorization_code", client_id: @client.uid, redirect_uri: REDIRECT_URI,
      code: code, code_verifier: VERIFIER, resource: RESOURCE
    }.merge(options)
  end

  def call_tool(name, arguments, token:)
    rpc("tools/call", { name: name, arguments: arguments }, token: token).fetch("result")
  end

  def rpc(method, params, token:, id: 1, headers: {})
    payload = { jsonrpc: "2.0", method: method, params: params }
    payload[:id] = id if id
    post ENDPOINT, params: payload.to_json, headers: {
      "Authorization" => ("Bearer #{token}" if token),
      "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream",
      "MCP-Protocol-Version" => PROTOCOL
    }.compact.merge(headers)
    response.parsed_body
  end
end
