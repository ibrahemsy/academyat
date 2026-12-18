# Institution finance ledger

## Scope and separation

The institution ledger is separate from creator marketplace earnings, platform commissions, and creator payout requests. It records financial activity attributable to an institution and its linked academies. It does not calculate a platform commission or invent a settlement share.

## Authorization

The API requires an authenticated user with an active membership in an active institution. Only these institution roles can read or write finance data:

- `institution_owner`
- `institution_admin`
- `institution_finance`

`institution_academic_manager` and `institution_viewer` are denied. Every query is scoped by the institution ID in the route and rechecks membership server-side.

## Ledger semantics

- Amounts are integer minor units; the ISO-style three-letter currency code is stored on every entry.
- Each institution has separate system accounts by entry category and currency (course revenue, refunds, expenses, payouts, adjustments); ledger entries retain the account ID and account name. No cross-institution account is shared.
- Balances are returned separately for each currency. No foreign-exchange conversion is performed.
- Ledger rows are append-only. Database triggers reject updates and deletes. A manual expense, payout, or adjustment can be reversed only by adding one compensating adjustment linked to the original entry; the original entry's `posted`/`reversed` status is derived from that link and is never mutated. Course revenue and refunds are not reversed through this path.
- Supported entry types: `course_revenue`, `refund`, `expense`, `payout`, and `adjustment`.
- Course revenue is recorded automatically when a course order transitions to `paid`, if its academy is linked to an institution at that moment.
- Historical paid orders are intentionally not backfilled. Linking an academy today must not silently attribute its past receipts to a new institution.
- Revenue entries record the order's full captured total. No platform commission, creator share, tax, or net settlement is inferred by this ledger.
- Refund recording is accounting reconciliation after an external refund has already completed. The API does not call a payment provider or move funds. An external refund reference is required, and cumulative refunds cannot exceed the recorded course revenue.
- Manual expense, payout, and adjustment entries require a unique idempotency key. Expense and payout entries are debit-only; adjustment entries may be debit or credit and require an explanatory description.

## API

### Read a ledger page

`GET /api/v1/institutions/{institutionId}/finance/ledger?page=1&pageSize=25&currencyCode=USD`

Returns a currency-separated net balance, paginated entries, and total entry count. `pageSize` is limited to 100. Optional `currencyCode` filters the entry list; optional ISO-8601 `fromUtc` and `toUtc` filter the date range, with `toUtc` exclusive. Currency balances remain separated and are calculated over the selected date range.

### Export a statement

`GET /api/v1/institutions/{institutionId}/finance/ledger/export`

Accepts the same optional `currencyCode`, `fromUtc`, and exclusive `toUtc` filters as the ledger list. Returns a UTF-8 CSV statement with account, amount, source, reversal, and timestamp fields. Export is limited to 10,000 rows per request; narrow the date or currency filters for larger histories. The endpoint uses the same active institution finance role checks.

### Post an expense, payout, or adjustment

`POST /api/v1/institutions/{institutionId}/finance/entries`

Required fields: `entryType`, `direction`, `currencyCode`, `amountMinor`, `idempotencyKey`, and `description`. Optional fields: `externalReference`, `academyId`. If `academyId` is supplied, it must already be linked to the institution.

### Reverse a manual ledger entry

`POST /api/v1/institutions/{institutionId}/finance/entries/{entryId}/reverse`

Required fields: `idempotencyKey` and `description`; optional field: `externalReference`. Only expense, payout, and non-reversal adjustment entries may be reversed, and each entry may be reversed once. The compensating adjustment uses the same amount and currency with the opposite direction. The source row remains unchanged.

### Record a completed refund

`POST /api/v1/institutions/{institutionId}/finance/orders/{orderId}/refunds`

Required fields: `currencyCode`, `amountMinor`, `idempotencyKey`, `description`, and `externalReference`. The reference identifies the refund already processed outside Academiyat. The API reconciles the institution ledger, course order status, payment-attempt status, payment event, and institution audit event transactionally.

## Migration and verification

Migration: `20261218_institution_finance_ledger.sql`.

The migration creates institution-scoped currency accounts, an immutable ledger with account references, tenant/date/currency indexes, unique course-revenue and single-reversal constraints, a derived posted/reversed status view, and an order-settlement trigger. Integration coverage verifies migration registration, the settlement trigger, role denial, tenant isolation, idempotent manual entries, refund ceilings, refund state transitions, currency-separated balances, and immutability.

**Validation status:** source and tests have been added to the branch; the PostgreSQL integration test has not been executed yet. A passing build or deployment is not claimed.
