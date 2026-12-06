# Career tracker MCP tasks

- [X] T001 Specify the workflow and plan the OAuth, read, and write slices.
- [X] T002 Test and implement OAuth discovery, consent, token issuance, and account-scoped authorization.
- [X] T003 Test and implement MCP initialization, discovery, filtering, and detail reads.
- [X] T004 Test and implement idempotent save, submission, and normal status updates.
- [X] T005 Run verification and document client setup and credential handling.
- [ ] T006 Deploy and verify read-only discovery and a real posting from both target clients.
- [X] T007 Test token issuance, digest-only persistence, scope/expiry validation, revocation, and membership isolation.
- [X] T008 Implement the membership-owned MCP access-token model and migration; make MCP authentication accept it while preserving OAuth.
- [X] T009 Test the Settings page, token creation, one-time display, revocation, and selected-household isolation.
- [X] T010 Implement the Settings UI and RESTful token create/revoke resources; include ChatGPT Desktop configuration instructions.

## Status update notes

- [X] T011 [US5] Add failing request and model tests for status notes, retries, and rollback in `test/controllers/career/` and `test/models/career/job_application_writes_test.rb`.
- [X] T012 [US5] Implement shared validation and persistence in `app/models/career/` and wire both Rails forms and `app/mcp/career/mcp_tools.rb` to the existing status workflow.
- [X] T013 [US5] Run the Career tests and applicable lint checks. Document the optional tool input in `specs/004-career-mcp/quickstart.md`.

## Edit posting details

- [X] T014 [US6] Test schema discovery, optional fit score on create, partial edits, atomic validation, and account isolation in `test/controllers/career/mcp_controller_test.rb`.
- [X] T015 [US6] Implement the edit tool in `app/mcp/career/mcp_tools.rb` using the existing Career model update workflow.
- [X] T016 [US6] Verify the Career tests and document editing in `specs/004-career-mcp/quickstart.md`.
