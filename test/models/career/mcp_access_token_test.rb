require "test_helper"

class Career::McpAccessTokenTest < ActiveSupport::TestCase
  RESOURCE = "http://localhost:3000/mcp/career"

  setup do
    @membership = account_memberships(:one)
  end

  test "issues a one-time bearer value and authenticates it only for its resource and membership" do
    token = nil
    freeze_time do
      token = Career::McpAccessToken.issue!(
        account_membership: @membership,
        name: "ChatGPT Desktop",
        scopes: [ "career:read", "career:write" ],
        audience: RESOURCE
      )

      assert_match(/\Aob_mcp_[A-Za-z0-9_-]+\z/, token.plaintext_token)
      assert_equal Digest::SHA256.hexdigest(token.plaintext_token), token.token_digest
      assert_equal 90.days.from_now, token.expires_at
      assert_equal [ "career:read", "career:write" ], token.scopes
      assert_equal @membership.id, token.resource_owner_id
      assert_nil token.attributes.values.find { |value| value == token.plaintext_token }

      assert_equal token, Career::McpAccessToken.authenticate(token.plaintext_token, resource: RESOURCE)
      assert_nil Career::McpAccessToken.authenticate(token.plaintext_token, resource: "https://other.example/mcp/career")
    end
  end

  test "rejects invalid, expired, and revoked credentials" do
    token = issue_token
    token.update!(expires_at: 1.second.ago)
    assert_nil Career::McpAccessToken.authenticate(token.plaintext_token, resource: RESOURCE)

    token = issue_token
    token.revoke!
    assert_nil Career::McpAccessToken.authenticate(token.plaintext_token, resource: RESOURCE)
    assert_nil Career::McpAccessToken.authenticate("not-a-token", resource: RESOURCE)
  end

  test "requires read scope and rejects scopes the MCP server does not expose" do
    [ [ "career:write" ], [ "career:read", "admin" ], %w[career:read career:application:write] ].each do |scopes|
      assert_raises(ActiveRecord::RecordInvalid) do
        Career::McpAccessToken.issue!(
          account_membership: @membership, name: "Invalid", scopes: scopes, audience: RESOURCE
        )
      end
    end
  end

  test "issued permission sets and audiences cannot be changed" do
    token = issue_token
    assert_raises(ActiveRecord::ReadonlyAttributeError) { token.update!(scopes: "career:read career:write") }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { token.update!(audience: OpenGrowthMcp::Configuration.resource) }
    assert_equal [ "career:read" ], token.reload.scopes
  end

  test "credentials with the retired salary scope can still be revoked" do
    token = issue_token
    Career::McpAccessToken.where(id: token.id).update_all(scopes: "career:read career:application career:salary-floor")
    token.reload

    token.revoke!

    assert token.reload.revoked?
    assert_nil Career::McpAccessToken.authenticate(token.plaintext_token, resource: RESOURCE)
  end

  test "deletes credentials when their account membership is removed" do
    token = issue_token

    assert_difference "Career::McpAccessToken.count", -1 do
      @membership.destroy!
    end

    assert_nil Career::McpAccessToken.authenticate(token.plaintext_token, resource: RESOURCE)
  end

  private

  def issue_token
    Career::McpAccessToken.issue!(
      account_membership: @membership,
      name: "ChatGPT Desktop",
      scopes: [ "career:read" ],
      audience: RESOURCE
    )
  end
end
