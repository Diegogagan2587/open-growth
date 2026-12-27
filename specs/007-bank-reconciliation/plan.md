# Implementation plan

- Finance MCP uses its own resource audience and read/propose scopes on the existing Doorkeeper authorization service. Career tools stay on the Career audience. Financial lists use keyset pagination.
- Persist drafts and rows with reversible migrations. The draft coordinates decisions and opens the transaction. Rows retain normalized evidence and the editable proposal. Use Financial::Entry for actual ledger validation and persistence.
- Use Rails resource endpoints for review, row editing, approval and rejection. Reuse existing components. A signed review binds the owner, row revision and effective ledger preview. Lock and revalidate before applying.
- Test with synthetic statements locally before any connector cutover. Use the existing deployment pipeline, verifying OAuth and tool discovery in the deployed environment.
