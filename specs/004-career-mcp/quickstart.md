# Connect to the career tracker

The production endpoint is `https://dashboard.dvloper-z.com/mcp/career`. It uses Streamable HTTP and OAuth 2.0 authorization code with S256 PKCE. Sign in to Open Budget and approve the household shown on the consent page.

## Deploy and register the clients

Merging into `main` triggers the GitHub webhook for the existing Coolify application. Confirm the deployment for that commit succeeds using the repository Dockerfile. The Rails container entrypoint runs `db:prepare` against the configured databases. The OAuth tables are added to the primary database, and the queue and other database containers keep their existing configuration. The public domain must forward the `Authorization` header and serve `/mcp/career`, `/oauth/*`, and the OAuth metadata under `/.well-known/` over HTTPS. The app uses the production origin above by default. Set `OPEN_BUDGET_MCP_ORIGIN` to the scheme and host, with no trailing slash, for any deployment using a different origin.

Register each OAuth client with its exact callback in a private production Rails console. These registrations enable both reading and writing. To provision read-only access, use `scopes: "career:read"`.

```ruby
chatgpt = Doorkeeper::Application.create!(
  name: "ChatGPT",
  redirect_uri: "<exact HTTPS redirect URI shown in ChatGPT>",
  scopes: "career:read career:write",
  confidential: true
)
claude = Doorkeeper::Application.create!(
  name: "Claude Code",
  redirect_uri: "http://localhost:8765/callback",
  scopes: "career:read career:write",
  confidential: false
)
```

The client IDs are `chatgpt.uid` and `claude.uid`. Copy `chatgpt.plaintext_secret` from the creation session directly into the client's secret field or your secret manager. The database stores hashes. To disconnect a client for one household, revoke the grants and tokens for that registration and membership. Removing an account membership also removes its grants and tokens.

## ChatGPT Desktop on the local development server

Start the local Rails app with `OPEN_BUDGET_MCP_ORIGIN=http://localhost:3000 bin/dev`. In Open Budget, open **Settings → MCP access** for the household you want to connect, then generate a token. Read access is always included; enable write access only when ChatGPT should save postings or change application status. The token is shown once, expires after 90 days, and can be revoked from the same page.

In ChatGPT Desktop on that computer, add a server with **Type** set to **Streamable HTTP** and the endpoint shown on the Rails page. Leave **Bearer token env var** empty unless you configured that environment variable for ChatGPT. Under **Headers**, use `Authorization` as the key and `Bearer <copied token>` as the value. ChatGPT Desktop stores this header in its local MCP configuration; do not paste the token into chat or commit it. The Settings page is household-scoped, so a token created while another household is selected has access only to that household.

After saving and restarting the desktop MCP connection, authenticate is not required for this bearer token. Ask ChatGPT to list the career tools, call `list_job_applications` with `{"limit":1}`, then call `get_job_application` with the returned ID. This first check is read-only.

## ChatGPT web

Open **Plugins → Add custom MCP server** in a workspace that allows custom MCP servers. Enter the endpoint, choose OAuth authentication, and configure the registered ChatGPT client ID and secret. Use the exact production callback shown in the server's management page when registering the client. Install the plugin, open it in a conversation, and authorize it through the Open Budget sign-in and consent screens. [ChatGPT documentation](https://developers.openai.com/api/docs/guides/custom-mcp-server) · [OAuth callback documentation](https://developers.openai.com/plugins/build/auth#redirect-url)

## Claude Code

```bash
claude mcp add --transport http --client-id <CLAUDE_CLIENT_ID> --callback-port 8765 open-budget-career https://dashboard.dvloper-z.com/mcp/career
```

Run `/mcp` in Claude Code to sign in and approve the household. Use the same callback port in the command and the server registration. [Claude Code documentation](https://code.claude.com/docs/en/mcp#use-pre-configured-oauth-credentials)

## First connection check

After deployment, the public OAuth metadata route at `/.well-known/oauth-protected-resource/mcp/career` should return HTTP 200. An MCP request without an access token should return HTTP 401 with a `WWW-Authenticate` header.

Connect an authorized client and discover the tools, then call `list_job_applications` with `{"limit":1}`. Pass the returned ID to `get_job_application`. A suitable prompt is “List the Open Budget career tools, then show one posting already in my tracker. Use read-only tools.” If the household has zero records, the list returns empty.

- `list_job_applications` and `get_job_application` read existing records.
- `save_job_posting`, `update_job_application`, `record_job_application_submission`, and `update_job_application_status` write to the tracker.

When saving a new posting, you can include an integer `fit_score` from 0 to 100. To edit an existing posting, call `update_job_application` with its ID and the fields to change, for example `{"id":13,"fit_score":85,"job_description":"Build and maintain Rails services."}`. Fetch the same ID with `get_job_application` to verify the edit.

Tool calls are limited to 120 per minute per household membership.

Posting retries match normalized URLs within the household. Hash routes such as `#/jobs/42` are part of the posting URL. Recording a submission moves a saved or researching posting to Applied and preserves a status it has already reached later in the workflow. Submission retries return the original date and timestamp, along with the current status.

On a test record, call `update_job_application_status` with its `id`, a different `status`, and an optional `comment` string. Open the returned tracker URL and check that the note appears on the timestamped status event. Repeat the call and confirm the event still appears only once. You can also add the note using either Rails status form.

ChatGPT and Claude Code store their OAuth tokens through their normal sign-in flows. For an OpenAI Responses API integration, authorize an OAuth client separately and load its short-lived access token from a secret manager into `OPEN_BUDGET_MCP_ACCESS_TOKEN`. Pass that variable's value as the MCP tool's `authorization` field on each request and refresh through OAuth when it expires. [Responses API documentation](https://developers.openai.com/api/docs/guides/tools-connectors-mcp#authorizing-a-connector)
