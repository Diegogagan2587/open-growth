# Career tracker MCP implementation

Use the official Ruby MCP SDK with stateless Streamable HTTP and Doorkeeper with authorization code and S256 PKCE. Use the existing browser login and selected household for consent. Authorize the resource and scopes using an OAuth grant bound to the account membership. Deploy through the existing Rails HTTPS service.

Start with OAuth discovery and authenticated read tools using the tracker filters. Add write tools through the existing career create and status services. Serialize posting saves per account and submission per record. Keep status, dates, and events atomic. Add reversible OAuth migrations without rewriting tracker records.

Drive changes with Rails integration and service tests. Verify discovery, membership and scope checks, account isolation, retries, status validation and event rollback. Run applicable CI checks and document ChatGPT web and Claude Code setup. Verify the public endpoint with a read-only connection from both clients.
