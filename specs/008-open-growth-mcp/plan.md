# Implementation plan

Reuse the existing credential table, household memberships, OAuth provider, and MCP tools. Introduce a canonical resource audience and scope-based tool discovery. Keep legacy routes for their existing audiences. Use the current settings URL to list, issue, and revoke credentials. Extend model validation to reject changes to authorization attributes and validate permission dependencies server-side.
