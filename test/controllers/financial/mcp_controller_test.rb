require "test_helper"

class Financial::McpControllerTest < ActionDispatch::IntegrationTest
  RESOURCE = "https://dashboard.dvloper-z.com/mcp/finance"
  CALLBACK = "http://localhost:8765/callback"

  setup do
    host! "dashboard.dvloper-z.com"
    @client = Doorkeeper::Application.create!(name: "Synthetic Cortana", redirect_uri: CALLBACK, confidential: false,
      scopes: "finance:read finance:reconciliation:propose")
    @instrument = Financial::Asset.create!(account: accounts(:one), name: "Synthetic bank", account_type: "checking")
    @card = Financial::Liability.create!(account: accounts(:one), name: "Synthetic card", account_type: "credit_card")
    @entry = Financial::Entry.create!(account: accounts(:one), entry_type: "liability_payment", financial_account: @instrument,
      financial_liability: @card, entry_date: "2026-12-02", description: "Synthetic payment", amount: "600.25")
  end

  test "Finance OAuth exposes scoped reads and reads both sides as one payment" do
    token = connect
    tools = rpc("tools/list", {}, token).dig("result", "tools")
    assert_equal %w[get_financial_transaction list_financial_accounts list_financial_categories list_financial_transactions], tools.pluck("name").sort

    [ @instrument, @card ].each do |instrument|
      result = tool("list_financial_transactions", { instrument_id: instrument.id, from: "2026-12-02", to: "2026-12-02" }, token)
      payment = result.dig("structuredContent", "transactions").sole
      assert_equal @entry.id, payment.fetch("id")
      assert_equal "600.25", payment.fetch("amount")
      assert_equal @entry.updated_at.utc.iso8601(6), payment.fetch("version")
    end
    rpc("tools/list", {}, token, path: "/mcp/career")
    assert_response :unauthorized
  end

  private

  def connect(user: users(:one), account: accounts(:one), scope: "finance:read finance:reconciliation:propose")
    sign_in_as(user, account)
    verifier = "a" * 43
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    get "/oauth/authorize", params: { client_id: @client.uid, redirect_uri: CALLBACK, resource: RESOURCE,
      response_type: "code", scope: scope, code_challenge: challenge, code_challenge_method: "S256" }
    assert_response :success
    post "/oauth/authorize", params: { consent: css_select("input[name=consent]").first["value"] }
    assert_response :redirect
    code = URI.decode_www_form(URI.parse(response.location).query).to_h.fetch("code")
    post "/oauth/token", params: { grant_type: "authorization_code", client_id: @client.uid, code: code,
      redirect_uri: CALLBACK, code_verifier: verifier, resource: RESOURCE }
    assert_response :success
    response.parsed_body.fetch("access_token")
  end

  def tool(name, arguments, token)
    result = rpc("tools/call", { name: name, arguments: arguments }, token)
    assert result.key?("result") || result.dig("error", "code") == -32602, result.inspect
    result["result"] || { "isError" => true }
  end

  def rpc(method, args, token, path: "/mcp/finance")
    post path, params: { jsonrpc: "2.0", id: 1, method: method, params: args }.to_json,
      headers: { "Content-Type" => "application/json", "Authorization" => "Bearer #{token}", "Accept" => "application/json, text/event-stream",
        "MCP-Protocol-Version" => "2025-11-25" }
    response.parsed_body
  end
end
