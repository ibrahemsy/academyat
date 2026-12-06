# Creator earnings ledger

## Endpoint

Authenticated creator workspaces can read their own commission entries:

`GET /api/v1/creator/earnings/ledger?currencyCode=USD&limit=50`

- The API resolves the creator workspace from the authenticated user; clients cannot supply a creator profile ID.
- Currency is a required three-letter code.
- `limit` defaults to 50 and is clamped to 1–100.
- Entries are newest first and include gross amount, platform commission, creator share, ledger status, availability time, and creation time.
- Amounts are integer minor units in the stated currency. Clients must not combine amounts from different currencies.
- The endpoint does not expose learner identity, payment provider transaction references, payment metadata, or internal commission rule details.

## Ledger semantics

The endpoint reads the existing `marketplace_commission_entries` table. It does not create duplicate earnings records or alter payout eligibility. The available balance remains authoritative in `GET /api/v1/creator/earnings/balance`; a ledger entry is not a promise that the funds are immediately withdrawable.

A payout request remains a separate workflow and is not a payment transfer. Actual payouts require a configured, verified provider integration and an external transfer confirmation.

## Payout reservation safety

Creating a payout request is a balance reservation, not a transfer. The API serializes reservations with a PostgreSQL transaction-scoped advisory lock keyed by creator profile and currency. It reads available commission entries and all outstanding payout requests, then inserts the new request in the same transaction. If the balance is insufficient, the transaction is rolled back.

The balance queries use dedicated indexes:
- `ix_creator_payout_requests_reservations` covers creator, currency, and outstanding status while including the reserved amount.
- `ix_commission_entries_available_balance` is a partial index over available commission entries by creator and currency.

The reservation lock prevents two concurrent payout requests for the same creator/currency from both spending the same available balance. It does not initiate or confirm an external payment.

## Payout completion evidence

The SuperAdmin API enforces a non-empty external provider transfer reference before a payout request can transition to `paid`. The reference is trimmed and capped at 256 characters. The UI requirement is backed by server-side validation so direct API calls cannot bypass the evidence requirement. Marking a request paid records an already completed external transfer; it does not move funds.
