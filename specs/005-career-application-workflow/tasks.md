# Tasks

- [x] T001 Verify complete profile reads and cross-account isolation in test/controllers/career/mcp_controller_test.rb.
- [x] T002 Expose the complete profile through app/models/career/profile.rb and keep compensation collapsed in app/views/career/profiles/_application_fields.html.erb.
- [x] T003 Remove versioned résumé and draft features, preserving the existing job operations in app/mcp/career/mcp_tools.rb.
- [x] T004 Rerun the profile-only migration and verify the Rails and template checks.
- [x] T005 Test profile write grants, partial updates, retries and atomic account isolation in test/controllers/career/mcp_controller_test.rb.
- [x] T006 Add the profile write operation and consent controls in app/models/career/profile.rb, app/mcp/career/mcp_tools.rb and the existing OAuth and personal token flows.
- [x] T007 Run affected Rails and template checks and document the write contract in specs/005-career-application-workflow/quickstart.md.
