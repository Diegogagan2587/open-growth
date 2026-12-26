# Bank reconciliation

1. Cortana reads household accounts, categories and posted entries, with exact amounts and enough routing information to recognize transfers and card payments.
2. Cortana submits normalized MXN statement rows for one instrument and cut. An immutable submission can propose a link, creation or specific correction. Repeating it returns the original draft. No full statements are accepted.
3. The household owner reviews each row against the statement, can correct the transcription and proposal, and independently approves or rejects it. The review shows the exact bank, before and after values. Correcting a row leaves it pending.
4. A stale review conflicts. A repeated approval does not write twice. Bank references identify rows within an instrument. Same date and amount are only duplicate signals. A transfer or card payment has a single ledger entry, created from its originating side.
5. The audit retains the original proposal, correction, decision maker, timestamp, before/after and affected entry. Existing loan and plan entries can be linked, with corrections handled manually.

Success requires a 20-row draft where approving or correcting one row leaves the others pending, household isolation on both surfaces, and no balance effects until approval.
