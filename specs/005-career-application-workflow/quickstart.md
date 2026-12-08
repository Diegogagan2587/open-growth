# Read the Career profile from MCP

1. As an account owner, authorize the connected agent with `career:read career:application`. Add `career:write` if it also needs the existing job tracking writes.
2. Call `get_career_application_profile`. The response includes the contact fields, profile text, links, CARL stories, compensation preferences (including the target and private minimum), and experience shown in Career. Optionally pass `job_id` and `fact_keys` to check for experience topics against a tracked job.
3. After an application is sent, use the existing `update_job_application_status` tool with `status: "applied"` and an optional `comment` describing what was sent.

Run `bin/rails test test/controllers/career/mcp_controller_test.rb` against a test database to exercise profile reads, scope enforcement, account isolation, and the existing job tools.

## Edit the profile

Authorize `career:read career:application career:application:write`. The profile edit grant is independent of the existing job-tracking write grant.

Call `update_career_application_profile` with a `changes` object, for example:

```json
{
  "changes": {
    "contact": { "location": "Mexico City" },
    "headline": "Product designer",
    "salary_ask": { "amount": "90000.00", "currency": "USD", "period": "year" }
  }
}
```

Omitted fields and records keep their values. Compensation amounts are decimal strings. Use `null` to clear optional contact or profile text fields, or an entire compensation preference. Read the profile before supplying the full `experience` list to replace it. For `links` and `carl_stories`, include an existing ID to edit that record or omit the ID to add one. An identical addition reuses the saved record.
