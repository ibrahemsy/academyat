# Course checkout and payment settlement contract

## Scope of this change

Checkout minor-unit amounts are capped at 9,007,199,254,740,991 (2^53−1), the largest integer exactly representable by Flutter Web's JavaScript number runtime. The API pricing policy and the independent persistence policy enforce the same ceiling, so alternate internal callers cannot bypass the browser-safe amount boundary and browser/server totals cannot diverge through integer precision loss.

The migration `20261212_course_checkout_foundation.sql` introduces durable records for course orders, order-line price snapshots, payment attempts, manual-payment review, append-only payment events, and the link between a paid order line and its resulting enrollment.

The API now implements `POST /api/v1/learning/checkout/manual` for authenticated learners using `in_person` or `sham_cash`, with server-resolved course pricing, active-student membership checks, idempotency, immutable snapshots, and a pending manual-review state. The Flutter course page now starts this manual checkout, collects the Sham Cash transfer reference, persists the idempotency key across uncertain retries, stores the order ID securely and lets the learner refresh the order status. The academy-admin screen lists pending requests, shows learner/course/amount/method/reference and submits approve/reject decisions with optional reviewer notes. The API review endpoint approves/rejects a pending request and, on approval, marks the order paid and creates the enrollment/link in one PostgreSQL transaction. The legacy enrollment endpoint remains restricted to explicitly free courses. No hosted payment provider or wallet is enabled.

## Multi-course cart boundary

The current learner checkout contract is deliberately **single-course per order**: the request accepts one `courseId`, the pricing policy resolves one published course, and the transaction creates one order item. The database and response projections support multiple immutable order items, but that storage capability does not mean multi-course cart creation is implemented. Do not submit several independent checkout requests as a substitute for one cart: they have separate payment decisions, idempotency keys and review outcomes.

Manual settlement also fails closed if the stored order does not contain exactly one item whose course ID matches the immutable order snapshot. This prevents an order with multiple, missing, or mismatched items from being marked paid while only one enrollment is created. It is a safety boundary, not multi-course cart support.

A real cart release requires a dedicated request containing a bounded, duplicate-free list of course IDs; server-side resolution of every published course price; one currency across all lines (or an explicit, reviewed multi-currency design); recalculation of totals and discounts on the server; a canonical request fingerprint for idempotency; and one transaction that inserts the order and every immutable item. Manual review must approve/reject the complete order, and enrollment links must be created for every eligible line atomically. Add tests for duplicate IDs, unpublished/missing courses, mixed currencies, price changes between retries, one invalid line, partial enrollment conflicts, and rollback of the entire cart.

## Trust boundaries

- The server resolves the learner identity from the authenticated principal. Never accept a learner ID as authority from the client.
- The order schema enforces a composite foreign key from `(academy_id, learner_user_id)` to `academy_memberships(academy_id, user_id)`. The checkout service must additionally require an active `student` membership; referential membership alone is not authorization.
- Database constraints also bind each payment attempt's amount and currency to its immutable order total, bind a manual-payment submission to the learner who owns that order, and use a trigger to ensure an enrollment/payment link matches the same academy, course and learner on both sides. Order items and enrollment/payment links are immutable. Payment events are also protected by PostgreSQL triggers that reject UPDATE, DELETE and TRUNCATE, making the event history append-only at the database layer. Paid checkout orders must have a positive payable amount; zero-price courses use the explicit free-enrollment path instead.
- The manual checkout route currently reads the published course price, discount and currency from the server-side JSON document. Client-submitted totals are never accepted. Academy-specific pricing overrides, creator/platform commission calculation and multi-currency conversion are not implemented in this route.
- Each order stores an immutable course/title/price snapshot so later catalogue edits cannot rewrite an existing purchase.
- Sham Cash evidence references are limited to 500 Unicode scalar values, reject control characters and reject malformed UTF-16 surrogate sequences before persistence. The Unicode validation matches PostgreSQL `length(text)` for valid text while avoiding replacement-character normalization of malformed input.
- Manual reviewer notes are limited to 1,000 Unicode scalar values (not UTF-16 code units) and reject malformed surrogate sequences before persistence. This keeps Arabic and supplementary Unicode text within the same character-count contract as PostgreSQL `length(text)`.
- The storage boundary independently validates the order identity, currency, amount/discount range, JSON object shapes and consistency between the course ID, title snapshot and persisted pricing snapshot. It also verifies the snapshot total equals subtotal minus discount and that the snapshot title matches the order-item title. It rejects malformed or mismatched snapshots before opening a database transaction. PostgreSQL now independently enforces the same one-course contract with deferred constraint triggers: exactly one line item, matching course ID and title, and matching unit amount, discount and line total. This protects writes that bypass the HTTP/API policy.
- The idempotency key is scoped to one logical checkout request and must be persisted before any provider call. Reusing it with different learner, course, payment method, amount, discount, currency, or evidence reference must return a conflict.
- A browser/mobile client cannot set an order, payment attempt, or enrollment to `paid`/ `captured`.

## Payment methods and state transitions

| Method | Initial state | Who can settle it |
|---|---|---|
| Hosted provider | `pending_payment` | Verified, signed provider webhook or server-side provider reconciliation |
| Wallet | `pending_payment` | Atomic server-side wallet debit and ledger transaction |
| In person | `pending_manual_review` | Authorized academy finance/admin reviewer |
| Sham Cash | `pending_manual_review` | Authorized finance reviewer after independently checking the transfer |

Manual review is not proof of payment. The implemented route requires an active `academy_admin` membership in the order's academy and explicitly rejects the learner who owns the order; the admin review queue also omits an administrator's own orders. Global finance permissions are not implemented. Record reviewer, timestamp, evidence reference, and reason in the audit/event history.

Provider webhooks must verify the provider signature against the raw request body, enforce timestamp/replay policy, deduplicate provider event IDs, compare provider payment ID, amount, currency, merchant account and order reference, and process retries idempotently. Do not trust redirect/query parameters from the client as settlement evidence.

## Enrollment gate and currently implemented manual path

1. The implemented manual checkout route creates the order, item snapshot, pending review and payment event in one database transaction. The server loads amount, discount and currency from the published course JSON; the client cannot submit a price.
2. The implemented manual-review route requires an active `academy_admin` membership scoped to the order's academy. It locks the order/review and rejects anything not pending.
3. On approval, the same transaction marks the order paid, creates the learner enrollment (or retains an already active/completed enrollment), links the order item and enrollment, and appends payment and audit events. Existing pending, cancelled or expired enrollment records are not reactivated by payment approval; the request is rejected for separate academy review. The free-course idempotent enrollment path follows the same fail-closed rule: it only reuses `active` or `completed` rows and returns `enrollment_state_conflict` for `pending`, `cancelled` or `expired` rows instead of silently reopening them. On rejection, it marks the order failed and records the decision/event. A failure anywhere rolls back the transaction.
4. Hosted provider capture and wallet debit/settlement are not implemented. They must use verified provider evidence or an atomic wallet ledger before those methods are exposed.
5. If the academy requires registration approval, payment settlement must not bypass that policy: create a pending enrollment/request and grant learning access only after the academy's configured approval.
6. Free courses use an explicit server-side zero-price path, with no fabricated payment attempt. Their registration rules still apply.
7. Refunds/chargebacks must revoke or suspend the corresponding entitlement according to the published refund policy and append compensating financial events; never delete the original transaction history.

## Data and operational rules

- Monetary amounts use integer minor units and uppercase three-letter currency codes. The current route validates the code shape only; a configured ISO 4217 allowlist is still required before production. Never convert currencies implicitly or compare amounts across currencies.
- Refund amounts cannot exceed captured amounts; partial refunds must preserve the original capture record and create refund references/events.
- Provider credentials, signing secrets and OAuth tokens belong in a secret manager, not these tables, app settings committed to source control, or Flutter storage.
- Use explicit provider-country capability flags. Keep unsupported countries and unconfigured providers disabled.
- Syria availability must not be promised until a licensed provider confirms merchant onboarding, settlement, compliance and legal eligibility.
- Finance reconciliation, refund workflows, commission ledger settlement and payout handling remain separate from the learner's enrollment grant.

## Remaining release gates

This is a partial manual-payment feature, not a finished payment platform. Before broad production launch, run PostgreSQL integration tests for idempotency/concurrency/tenant boundaries, reviewer authorization and rollback; add finance order listing, verified provider webhook tests, wallet atomicity tests (if wallet is enabled), refund/chargeback handling, and end-to-end tests proving unpaid/pending/failed orders cannot access course content.

## API implementation status

The following manual-payment routes are implemented in the API. Hosted provider and wallet routes remain future work. Keep the checkout API server-authoritative so the enrollment endpoint cannot become an alternate payment path.

| Route | Caller | Required behavior |
|---|---|---|
| `POST /api/v1/learning/checkout/manual` | Authenticated learner | **Implemented.** Accept academy/course IDs and `in_person`/`sham_cash`; require `Idempotency-Key`; resolve learner from token and authoritative price from published course JSON; create order, item snapshot, pending review and event transactionally. Identical retries by the same learner return the existing order; key reuse by that learner with a different academy/course/method/amount/discount/currency/evidence reference returns `409`. Keys are scoped to the learner, so another learner may independently use the same opaque key. |
| `POST /api/v1/admin/academies/{academyId}/orders/{orderId}/manual-review` | Academy administrator | **Implemented.** Require active `academy_admin` membership for the same academy; lock pending order/review; approve or reject. Approval atomically marks paid, creates enrollment and links the order item; rejection marks failed. |
| `GET /api/v1/learning/orders/{orderId}` | Owning learner | **Implemented.** Returns only the authenticated learner's order, item/title/price snapshot, order state and manual-review state; other users' orders return not found. |
| `GET /api/v1/admin/academies/{academyId}/orders?status=pending_manual_review&limit=50` | Academy administrator | **Implemented.** Returns a bounded (1–100) academy-scoped order list with learner, course, price, status and manual-review evidence reference. Only an active academy administrator can read it; an administrator's own orders are excluded from the review queue. |
| Provider webhook endpoint (provider-specific) | Verified provider | Verify raw-body signature, timestamp/replay policy, merchant, order, provider payment ID, amount and currency before recording capture. Deduplicate provider event IDs and make retries safe. Never accept browser redirects as proof. |

### Shared transaction and response rules

- Checkout must reject unknown, unpublished, unapproved, inactive-academy, or unpriced courses. The server calculates discounts and totals; clients send no authoritative monetary values.
- The only free path is a published course whose server-side pricing explicitly declares `isFree=true`, `amountMinor=0`, and `discountMinor=0`. A missing price is not free.
- A successful settlement and its enrollment grant must commit in one PostgreSQL transaction. Lock the order, verify the exact positive amount/currency and eligible status, create or reuse the enrollment, insert the unique `course_enrollment_payment_links` row, and append the payment event. A repeated callback or approval must return the already-created result without a second grant.
- A pending, failed, cancelled, disputed, or merely authorized payment never grants course access. Payment approval must not reactivate an existing pending, cancelled or expired enrollment record; those states require their own authorized enrollment decision. A manual review rejection leaves the order unpaid and records the reason.
- Every order read, manual review, settlement, enrollment grant, refund and reversal must be scoped to the academy and emit an audit/event record. Cross-academy IDs supplied by a client must not widen authorization.
- Manual payment requests are pending—not payment proof—and do not grant access until an authorized academy administrator approves them. The legacy enrollment route independently rejects any course not explicitly free.
- This manual path has received static review only. It still requires .NET/PostgreSQL execution and integration tests for membership boundaries, idempotency races, reviewer authorization, rollback behavior, duplicate enrollment and concurrent approvals. Hosted provider, wallet, refunds and finance reconciliation remain unavailable. The admin order list currently uses a bounded latest-first list; cursor pagination and dedicated finance roles are not implemented.


- Manual checkout accepts only `in_person` and `sham_cash`; Sham Cash requires a nonblank transfer reference. References are capped at 500 Unicode scalar values (matching PostgreSQL `length(text)`), reject control characters, and reject malformed UTF-16 surrogate sequences before persistence. The API trims the submitted reference before storing it and before comparing idempotent retries. In-person evidence remains optional, but any supplied reference is subject to the same length, control-character and Unicode-validity checks.
- Manual reviewer notes are capped at 1,000 Unicode scalar values, reject malformed UTF-16 surrogate sequences, and are checked both by the API policy and the PostgreSQL constraint. This keeps supplementary characters and Arabic text within the same persistence boundary.
- Manual approval/rejection locks the order, review, reviewer membership/account, learner membership/account and academy rows in the settlement transaction. Both the reviewer and learner must remain active and eligible through commit; concurrent role revocation, account deactivation or academy deactivation waits until settlement commits or rolls back.
- Checkout idempotency is unique per learner, not globally. This prevents one learner from reserving another learner's client-generated key while preserving same-learner replay protection across academies. A replay must match the original academy, course, payment method, amount, discount, currency, normalized evidence reference, full course snapshot and localized title; otherwise the same key returns a conflict.

- The legacy free-course enrollment path now also requires the learner account itself to be active, in addition to an active student membership and academy. This keeps free enrollment eligibility aligned with the paid-settlement path and blocks disabled accounts from creating new enrollments.

- The learner app treats an order-detail `404` as a stale local order pointer (including an order cached before an account switch): it clears that course's cached order ID and unresolved checkout request key, while preserving the normal error/retry behavior for other HTTP failures.


## Concurrent duplicate checkout protection

Manual checkout locks the learner's active academy-membership row (along with the active account and academy rows) before checking for an unresolved order and inserting a new one. This serializes checkout attempts for the same learner and academy, including against settlement's eligibility lock. A learner cannot create a second pending manual-review order for the same course with a different idempotency key; the API returns HTTP 409 with `checkout_order_pending`. Retries using the original idempotency key bypass this duplicate-pending guard and continue through the existing idempotent replay path. This is a transaction-level guard; PostgreSQL concurrency tests and runtime verification remain required.


The idempotency replay lookup is read-only and does not acquire an order-row lock. This avoids reversing the settlement lock order (settlement locks the order before learner eligibility rows) while checkout holds the learner membership lock, reducing deadlock risk during a retry racing with manual approval. The replay returns the committed status visible to its database statement snapshot; callers can refresh the order-status endpoint for the latest state.


Database integrity now mirrors the manual evidence policy: Sham Cash review rows require a nonblank transfer reference, and all stored references are limited to 500 characters with control characters rejected. These checks protect the persistence boundary even if a future writer bypasses the HTTP validation policy.


### Snapshot-to-order monetary integrity (13 Dec 2026)

A deferred PostgreSQL constraint trigger now verifies that the immutable course snapshot agrees with both the single persisted order line and the order header: currency, subtotal, discount, and total must match exactly. Snapshot monetary values must be integral JSON numbers. The migration is `20261213_checkout_snapshot_order_totals.sql`; the PostgreSQL migration integration test checks its registered function and migration history. The database integration test still requires `ACADEMIYAT_TEST_CONNECTION_STRING` and is not claimed as executed in this environment.


### Idempotent replay payload matching (13 Dec 2026)

A retry using an existing learner-scoped idempotency key is replayed only when the request's complete course snapshot and localized title JSON match the originally persisted order and line item. JSON object property ordering and insignificant whitespace do not affect equivalence; changed course metadata or pricing snapshot returns an idempotency conflict instead of silently replaying the earlier order. Unit tests cover equivalent formatting, changed title, changed snapshot, and malformed stored JSON.

### Flutter Web monetary precision

The Flutter client rejects paid-course minor-unit amounts above 9,007,199,254,740,991 (2^53 - 1), the largest integer that JavaScript numbers represent exactly. This keeps displayed and locally validated amounts consistent across Flutter VM and Flutter Web. The API and PostgreSQL remain authoritative for checkout pricing and settlement; this client-side bound is a defensive presentation/validation boundary, not a substitute for server-side validation.
