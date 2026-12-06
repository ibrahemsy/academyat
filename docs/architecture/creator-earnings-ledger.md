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
