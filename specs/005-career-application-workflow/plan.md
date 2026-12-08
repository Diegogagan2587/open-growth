# Implementation plan

Use the existing account-scoped Career profile and optional MCP scopes. Whitelist profile fields, custom links, and CARL stories in the profile response. Keep the Applicant name first and put compensation in a collapsed form section below experience. Preserve the existing job tool interfaces.

Fold the profile additions into the unreleased Career migration. Preserve any saved profile values when rerunning it locally and make a private local backup of data from the retired résumé and draft feature.

## Profile editing

Add an owner-only `career:application:write` grant alongside profile read access and expose `update_career_application_profile`. Whitelist the existing profile and child record fields. Save each update in one transaction against the token account. An explicitly supplied experience list replaces the existing list. Update related records by ID, and reuse identical additions on retries. Cover partial updates, validation errors, grants, and account isolation through MCP.
