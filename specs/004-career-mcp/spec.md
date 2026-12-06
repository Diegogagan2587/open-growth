# Career tracker MCP

## User scenarios

1. Connect from ChatGPT web or Claude Code using the existing Rails login, approve one household, discover the tools, and read an existing posting.
2. Save a discovered posting and repeat the request safely. Later record submission on the same tracker record and inspect or update its status.
3. A credential for one household can only discover and execute career tools within that household. Revoked credentials and removed memberships lose access.

## Requirements

- Serve MCP Streamable HTTP at `https://dashboard.dvloper-z.com/mcp/career`.
- Provide OAuth discovery and require an authenticated, scoped connection for tracker data.
- Describe input schemas and read/write behavior for the list, detail, save, submit, and status tools.
- Reuse the tracker filters, validations, statuses, and events. Preserve undisclosed posting information as empty where the tracker supports it.
- Use normalized posting URLs for account-scoped retry matching. Keep one tracker record through discovery and application.
- Return the record identifier, status, and tracker URL after each successful write.
- Use a read-only first connection check in each target client.
