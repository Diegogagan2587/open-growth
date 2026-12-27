# Plan

- Add a nested project-document linking resource. Reuse the existing project_docs join and its unique index, account scopes, and searchable Select component.
- Change nested document removal to unlink instead of deleting the shared record. Leave library deletion and document creation unchanged.
- Verify the project page in a browser and exercise account isolation, idempotence, and unlinking in integration tests.
