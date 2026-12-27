# Open Growth MCP access

An owner can configure Cortana using one Streamable HTTP URL, `/mcp`, and a token created in the existing MCP access settings. The form offers independent Career and Finance permissions. Finance read and Finance draft permissions are owner-only. A Finance token can be issued without any Career access. The server advertises and resolves only tools allowed by the presented credential. Financial approval remains in the web app.

Existing tokens keep their audience and scopes. The settings page displays their endpoint and permits revocation. A new set of permissions requires issuing a new credential. In development, the server defaults to the local Rails port for both the endpoint and OAuth discovery.
