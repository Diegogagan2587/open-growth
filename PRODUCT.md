# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

Open Growth is for people who want to make progress in their finances, career, household life, and habits. They use it to plan what they intend to do and review what happened.

## Product Purpose

Open Growth helps users make a plan, record what actually happens, and evaluate the results against that plan. Success means seeing where plans held up, where results differed, and what to adjust next.

## Positioning

Open Growth applies the same planning and review workflow across four areas of personal progress. Users evaluate results with records specific to each area, such as transactions, application updates, completed household tasks, and habit check-ins.

## Operating Context

- **Money.** Plan around expected funding, allocate spending, record actual transactions, and inspect projected balances before committing to expenses.
- **Career.** Track companies and job applications, maintain a career profile, and organize follow-up tasks and documents alongside applications.
- **Household.** Manage shopping, inventory, recurring tasks, projects, and reference documents. Low stock can become a shopping item, and a shopping item can become planned or actual spending.
- **Habits.** Track repeated actions through check-ins and organize progress around skills and level goals.

## Capabilities and Constraints

- A household is the sharing and data-isolation boundary. In finance, a financial account is a separate concept, such as a bank account or credit card used to fund or record a transaction.
- A financial plan distinguishes expected funding, planned spending, and actual ledger entries. The running forecast includes plans outside the current filter. Balance checkpoints correct the forecast from a chosen plan onward while preserving actual ledger entries.
- The web app supports English and Spanish.

## Brand Commitments

Open Growth is the intended product name. Existing repository documentation and app screens may still use Open Budget.

## Evidence on Hand

- [Feature decisions](docs/FEATURES.md) describe current financial plan behavior.
- [Application routes](config/routes.rb) identify the available workflows across money, career, household life, and habits.
- [Vision and roadmap](VISION_AND_ROADMAP.md) records the original motivation for cash-flow visibility and reducing household mental load.
- [Project constitution](.specify/memory/constitution.md) defines financial integrity, data protection, and accessibility requirements.

## Product Principles

1. Make the next action clear in each area.
2. Bring upcoming obligations into view early enough for users to act.
3. Keep plans, forecasts, and actual records distinct so users can compare what they expected with what happened.
4. Reduce repeat work by carrying context across related actions.

## Accessibility & Inclusion

Support keyboard navigation, clear labels, semantic markup, meaningful status indicators, readable contrast, responsive layouts, and accessible interaction states.
