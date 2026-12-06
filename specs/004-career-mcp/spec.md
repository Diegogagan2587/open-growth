# Career tracker MCP

## User scenarios

1. Connect from ChatGPT web or Claude Code using the existing Rails login, approve one household, discover the tools, and read an existing posting.
2. Save a discovered posting and repeat the request safely. Later record submission on the same tracker record and inspect or update its status.
3. A credential for one household can only discover and execute career tools within that household. Revoked credentials and removed memberships lose access.
4. From Settings, create a named bearer credential for the selected household, copy it once for a local MCP client, and revoke it later without using the Rails console.
5. Optionally explain a status change from either Rails status form or MCP and see the reason on that change’s timeline entry.
6. From MCP, save a new posting with an optional fit score or edit selected details on a posting already in the tracker.

## Requirements

- Serve MCP Streamable HTTP at `https://dashboard.dvloper-z.com/mcp/career`.
- Provide OAuth discovery and require an authenticated, scoped connection for tracker data.
- Keep OAuth support and also accept account-membership-scoped MCP bearer credentials issued from the authenticated Settings UI. Store only a digest, show the raw value once, enforce its scopes and expiry, and support revocation.
- Let a signed-in member create and revoke MCP bearer credentials for the selected household from Settings. Every credential must be tied to that membership and must lose access when revoked, expired, or when the membership is removed.
- Describe input schemas and read/write behavior for the list, detail, save, submit, and status tools.
- Describe the optional 0–100 fit score when saving a posting. Provide a writable `update_job_application` tool that accepts a tracker ID and the fields to change, including fit score and job description. Preserve omitted fields, application status, submission history, and timeline events.
- Reuse the tracker filters, validations, statuses, and events. Preserve undisclosed posting information as empty where the tracker supports it.
- Let `update_job_application_status` accept an optional string `comment` alongside the required `id` and `status`. Save nonblank comments on the same timestamped event as the transition. Save the status and event together and keep repeat requests for the current status idempotent.
- Apply the same note validation and blank handling to the two Rails status forms, MCP, and the existing Timeline Add event form.
- Use normalized posting URLs for account-scoped retry matching. Keep one tracker record through discovery and application.
- Return the record identifier, status, and tracker URL after each successful write.
- Use a read-only first connection check in each target client.
