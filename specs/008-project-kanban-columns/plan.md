# Plan

1. Add ordered project-owned column records and a nested Rails settings page. Preserve the account boundary and existing project owner authorization.
2. Store optional project column placement on each task. Use the shared board and its existing task update route; choose the update field by board mode. A task moved to a different project returns to Unassigned unless explicitly placed in a valid column there.

Both migrations are additive. No existing statuses or records are rewritten. Verify owner/member access, unrelated projects, empty-column removal, invalid destinations, and native browser drag with a reload.
