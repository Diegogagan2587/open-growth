require "test_helper"

module Settings
  module Career
    class McpAccessTokensControllerTest < ActionDispatch::IntegrationTest
      PATH = "/settings/career/mcp_access_tokens"

      test "requires authentication to manage MCP access tokens" do
        get PATH

        assert_redirected_to new_session_path
      end

      test "shows the local ChatGPT endpoint and an account-scoped token form" do
        sign_in_as(users(:one), accounts(:one))

        get PATH

        assert_response :success
        assert_includes response.body, "Local Host Open Growth"
        assert_includes response.body, OpenGrowthMcp::Configuration.resource
        assert_select "form[action='#{PATH}'][method='post']"
        assert_select "input[name='career_mcp_access_token[scopes][]'][value='career:read']"
        assert_select "input[name='career_mcp_access_token[scopes][]'][value='career:write']"
        assert_select "nav[aria-label='Settings sections'] a[href='#{PATH}']"
      end

      test "creates a household-scoped token and displays its secret only in the response" do
        sign_in_as(users(:one), accounts(:one))
        params = {
          career_mcp_access_token: {
            name: "ChatGPT Desktop",
            scopes: [ "career:read", "career:write" ]
          }
        }

        assert_difference "::Career::McpAccessToken.count", 1 do
          assert_no_difference "Doorkeeper::Application.count" do
            post PATH, params: params
          end
        end

        assert_response :created
        assert_includes response.headers["Cache-Control"], "no-store"
        credential = ::Career::McpAccessToken.order(:id).last
        plaintext_token = css_select("code[data-testid='mcp-access-token']").first.text
        assert_equal account_memberships(:one), credential.account_membership
        assert_equal [ "career:read", "career:write" ], credential.scopes
        assert_equal credential.token_digest, Digest::SHA256.hexdigest(plaintext_token)
        assert_includes response.body, plaintext_token
      end

      test "defaults to read-only access and rejects unknown scopes" do
        sign_in_as(users(:one), accounts(:one))

        post PATH, params: { career_mcp_access_token: { name: "Read access", scopes: [ "career:read" ] } }

        assert_response :created
        credential = ::Career::McpAccessToken.order(:id).last
        assert_equal [ "career:read" ], credential.scopes

        assert_no_difference "::Career::McpAccessToken.count" do
          post PATH, params: { career_mcp_access_token: { name: "Invalid", scopes: [ "career:read", "admin" ] } }
        end

        assert_response :unprocessable_entity
      end

      test "only owners can issue Finance tokens, and proposals require Finance read" do
        sign_in_as(users(:one), accounts(:one))
        assert_no_difference "::Career::McpAccessToken.count" do
          post PATH, params: { career_mcp_access_token: { name: "Invalid proposal", scopes: [ "finance:reconciliation:propose" ] } }
        end
        assert_response :unprocessable_entity

        AccountMembership.create!(account: accounts(:one), user: users(:two), role: "member")
        sign_in_as(users(:two), accounts(:one))
        assert_no_difference "::Career::McpAccessToken.count" do
          post PATH, params: { career_mcp_access_token: { name: "Unauthorized finance", scopes: [ "finance:read" ] } }
        end
        assert_response :unprocessable_entity
        assert_select "input[value='finance:read']", count: 0
      end

      test "revokes credentials belonging to the selected household" do
        sign_in_as(users(:one), accounts(:one))
        credential = ::Career::McpAccessToken.issue!(
          account_membership: account_memberships(:one), name: "Desktop", scopes: [ "career:read" ],
          audience: "http://localhost:3000/mcp/career"
        )

        delete "#{PATH}/#{credential.id}"

        assert_redirected_to PATH
        assert credential.reload.revoked?
      end

      test "cannot revoke another household's credential" do
        sign_in_as(users(:one), accounts(:one))
        credential = ::Career::McpAccessToken.issue!(
          account_membership: account_memberships(:two), name: "Other desktop", scopes: [ "career:read" ],
          audience: "http://localhost:3000/mcp/career"
        )

        delete "#{PATH}/#{credential.id}"

        assert_response :not_found
        assert_not credential.reload.revoked?
      end
    end
  end
end
