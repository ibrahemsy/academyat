# Course checkout and payment settlement contract

## Scope of this change

The migration `20261212_course_checkout_foundation.sql` introduces durable records for course orders, order-line price snapshots, payment attempts, manual-payment review, append-only payment events, and the link between a paid order line and its resulting enrollment.

It deliberately does **not** enable a payment provider, create a checkout endpoint, or change the existing enrollment endpoint. No provider has been configured or verified for a launch country. Existing enrollment behavior therefore remains a known launch blocker for paid courses; do not expose paid courses for sale until the API enforcement described below is implemented and tested.

## Trust boundaries

- The server resolves the learner identity from the authenticated principal. Never accept a learner ID as authority from the client.
- The order schema enforces a composite foreign key from `(academy_id, learner_user_id)` to `academy_memberships(academy_id, user_id)`. The checkout service must additionally require an active `student` membership; referential membership alone is not authorization.
- Database constraints also bind each payment attempt's amount and currency to its immutable order total, and bind a manual-payment submission to the learner who owns that order. Paid checkout orders must have a positive payable amount; zero-price courses use the explicit free-enrollment path instead.
- The server reads the current course price, currency, discount eligibility, academy policy, and creator/platform commission policy. Client-submitted totals are never authoritative.
- Each order stores an immutable course/title/price snapshot so later catalogue edits cannot rewrite an existing purchase.
- The idempotency key is scoped to one logical checkout request and must be persisted before any provider call. Reusing it with different learner, course, amount, or currency must return a conflict.
- A browser/mobile client cannot set an order, payment attempt, or enrollment to `paid`/ `captured`.

## Payment methods and state transitions

| Method | Initial state | Who can settle it |
|---|---|---|
| Hosted provider | `pending_payment` | Verified, signed provider webhook or server-side provider reconciliation |
| Wallet | `pending_payment` | Atomic server-side wallet debit and ledger transaction |
| In person | `pending_manual_review` | Authorized academy finance/admin reviewer |
| Sham Cash | `pending_manual_review` | Authorized finance reviewer after independently checking the transfer |

Manual review is not proof of payment. The reviewer must be authorized for the order's academy (or hold an explicitly granted global finance permission), and the learner who submitted the request must never approve it. Record reviewer, timestamp, evidence reference, and reason in the audit/event history.

Provider webhooks must verify the provider signature against the raw request body, enforce timestamp/replay policy, deduplicate provider event IDs, compare provider payment ID, amount, currency, merchant account and order reference, and process retries idempotently. Do not trust redirect/query parameters from the client as settlement evidence.

## Enrollment gate (required before paid launch)

1. Create the order and item snapshot in one database transaction.
2. Create/execute a payment attempt using a server-selected provider or create a manual-review request.
3. For a provider, transition the order to `paid` only after verified capture (or a documented provider settlement policy); for wallet, debit and settle atomically; for manual methods, wait for authorized approval.
4. In one database transaction, lock the order, confirm its settled state and exact amount/currency, create or reuse the enrollment, insert `course_enrollment_payment_links`, and append the event. A unique order-item link prevents duplicate enrollment grants.
5. If the academy requires registration approval, payment settlement must not bypass that policy: create a pending enrollment/request and grant learning access only after the academy's configured approval.
6. Free courses use an explicit server-side zero-price path, with no fabricated payment attempt. Their registration rules still apply.
7. Refunds/chargebacks must revoke or suspend the corresponding entitlement according to the published refund policy and append compensating financial events; never delete the original transaction history.

## Data and operational rules

- Monetary amounts use integer minor units and ISO 4217 currency codes. Never convert currencies implicitly or compare amounts across currencies.
- Refund amounts cannot exceed captured amounts; partial refunds must preserve the original capture record and create refund references/events.
- Provider credentials, signing secrets and OAuth tokens belong in a secret manager, not these tables, app settings committed to source control, or Flutter storage.
- Use explicit provider-country capability flags. Keep unsupported countries and unconfigured providers disabled.
- Syria availability must not be promised until a licensed provider confirms merchant onboarding, settlement, compliance and legal eligibility.
- Finance reconciliation, refund workflows, commission ledger settlement and payout handling remain separate from the learner's enrollment grant.

## Release gates

This schema is a foundation, not a finished payment feature. Before enabling paid enrollment, implement API services/endpoints and authorization policies, database integration tests for idempotency/concurrency/tenant boundaries, verified provider webhook tests, wallet atomicity tests (if wallet is enabled), manual reviewer authorization tests, refund/chargeback handling, and end-to-end tests proving unpaid/pending/failed orders cannot access course content.
