require "test_helper"

class OpenGrowthMcp::ServerControllerTest < ActionDispatch::IntegrationTest
  PATH = "/mcp"
  SETTINGS_PATH = "/settings/career/mcp_access_tokens"
  HOST = "dashboard.dvloper-z.com"

  setup { host! HOST }

  test "one endpoint advertises only the tools granted to each token" do
    finance = issue_token("finance:read")
    finance_tools = tool_names(finance)
    assert_equal %w[get_financial_transaction list_financial_accounts list_financial_categories list_financial_transactions], finance_tools
    assert rpc("tools/call", { name: "list_job_applications", arguments: {} }, finance).key?("error")
    assert rpc("tools/call", { name: "create_reconciliation_draft", arguments: {} }, finance).key?("error")

    mixed = issue_token("career:read finance:read finance:reconciliation:propose")
    assert_includes tool_names(mixed), "list_job_applications"
    assert_includes tool_names(mixed), "create_reconciliation_draft"
    assert_not_includes tool_names(mixed), "save_job_posting"
    assert tool_names(mixed).none? { |name| name.match?(/approve|apply|delete/) }
  end

  test "an existing Career token keeps its audience and permissions" do
    legacy = Career::McpAccessToken.issue!(account_membership: account_memberships(:one), name: "Existing", scopes: [ "career:read" ],
      audience: Career::McpConfiguration.resource)
    rpc("tools/list", {}, legacy.plaintext_token, path: PATH)
    assert_response :unauthorized
    assert_includes rpc("tools/list", {}, legacy.plaintext_token, path: "/mcp/career").dig("result", "tools").pluck("name"), "list_job_applications"
    assert_equal [ "career:read" ], legacy.reload.scopes
  end

  test "Finance access reads the selected household and submits a draft through the same endpoint" do
    account = accounts(:one)
    instrument = Financial::Asset.create!(account: account, name: "Synthetic checking", account_type: "checking")
    Financial::Asset.create!(account: accounts(:two), name: "Other household", account_type: "checking")
    token = issue_token("finance:read finance:reconciliation:propose")
    accounts = rpc("tools/call", { name: "list_financial_accounts", arguments: {} }, token)
    assert_equal [ instrument.id ], accounts.dig("result", "structuredContent", "accounts").pluck("id")

    assert_no_difference("Financial::Entry.count") do
      assert_difference("Financial::ReconciliationDraft.count", 1) do
        draft = rpc("tools/call", {
          name: "create_reconciliation_draft",
          arguments: { instrument_id: instrument.id, from: "2026-12-01", to: "2026-12-31", currency: "MXN",
            idempotency_key: "unified-test", rows: [ {
              bank: { date: "2026-12-04", description: "Synthetic deposit", amount: "12.45", direction: "credit", kind: "ordinary" },
              proposal: { action: "create", changes: { entry_date: "2026-12-04", description: "Synthetic deposit",
                amount: "12.45", entry_type: "inflow", financial_account_id: instrument.id } }
            } ] }
        }, token).dig("result", "structuredContent")
        assert_includes draft.fetch("review_url"), "/finance/reconciliations/"
        assert_equal [ "pending" ], draft.fetch("rows").pluck("status")
      end
    end
  end

  test "publishes one canonical OAuth resource and challenges unauthenticated requests" do
    get "/.well-known/oauth-protected-resource/mcp"
    assert_response :success
    assert_equal "https://#{HOST}/mcp", response.parsed_body.fetch("resource")
    assert_includes response.parsed_body.fetch("scopes_supported"), "finance:read"

    rpc("tools/list", {}, nil)
    assert_response :unauthorized
    assert_includes response.headers["WWW-Authenticate"], "/.well-known/oauth-protected-resource/mcp"
  end

  test "registered OAuth clients can authorize the unified resource" do
    sign_in_as(users(:one), accounts(:one))
    callback = "http://localhost:8765/callback"
    client = Doorkeeper::Application.create!(name: "Synthetic Cortana", redirect_uri: callback,
      confidential: false, scopes: "finance:read")
    verifier = "a" * 43
    resource = "https://#{HOST}#{PATH}"
    get "/oauth/authorize", params: { client_id: client.uid, redirect_uri: callback, resource: resource,
      response_type: "code", scope: "finance:read", code_challenge_method: "S256",
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }
    assert_response :success
    post "/oauth/authorize", params: { consent: css_select("input[name=consent]").first["value"] }
    assert_response :redirect
    code = URI.decode_www_form(URI.parse(response.location).query).to_h.fetch("code")
    post "/oauth/token", params: { grant_type: "authorization_code", client_id: client.uid, code: code,
      redirect_uri: callback, code_verifier: verifier, resource: resource }
    assert_response :success
    assert_includes tool_names(response.parsed_body.fetch("access_token")), "list_financial_accounts"
  end

  private

  def issue_token(scopes)
    sign_in_as(users(:one), accounts(:one))
    post SETTINGS_PATH, params: { career_mcp_access_token: { name: "Synthetic token", scopes: scopes.split } }
    assert_response :created
    css_select("code[data-testid='mcp-access-token']").sole.text
  end

  def tool_names(token)
    rpc("tools/list", {}, token).dig("result", "tools").pluck("name").sort
  end

  def rpc(method, arguments, token, path: PATH)
    post path, params: { jsonrpc: "2.0", id: 1, method: method, params: arguments }.to_json,
      headers: { "Content-Type" => "application/json", "Authorization" => ("Bearer #{token}" if token),
        "Accept" => "application/json, text/event-stream", "MCP-Protocol-Version" => "2025-11-25" }.compact
    response.parsed_body
  end
end
