# Career tracker MCP implementation

Use the official Ruby MCP SDK with stateless Streamable HTTP. Keep Doorkeeper authorization code with S256 PKCE for OAuth clients, and add a Rails-native bearer credential for ChatGPT Desktop's local Streamable HTTP connection. The credential is a domain model owned by an account membership: generate the secret once, persist only its digest, bind it to the MCP resource and allowed scopes, expire it, and allow revocation. Provide create/list/revoke controls in Settings, with the model owning token behavior and the controller handling HTTP. The existing browser login and selected household remain the OAuth consent path. Deploy through the existing Rails HTTPS service.

Start with OAuth discovery and authenticated read tools using the tracker filters. Add write tools through the existing career create and status services. Serialize posting saves per account and submission per record. Keep status, dates, and events atomic. Add reversible OAuth migrations without rewriting tracker records.

Drive changes with Rails model and controller tests. Verify discovery, membership and scope checks for both credential types, account isolation, token expiry/revocation, retries, status validation and event rollback. Run applicable CI checks and document ChatGPT Desktop bearer-token setup alongside OAuth clients. Verify the public endpoint with a read-only connection after deployment.

Use `Career::JobApplication#update_status!` for status changes from both Rails forms and MCP. Store the optional note in the existing event metadata inside the current transaction. Let `Career::Event` validate string notes and remove blank values for both status events and manual events. The existing JSONB field requires no migration.

Share posting field definitions between the save and edit tools, and resolve the editable application through the authenticated household. Apply edits through the same Rails model workflow as the Edit form and resolve company names inside the write transaction. The tool accepts posting details only, so status and submission continue through their dedicated tools. No database migration is needed.
