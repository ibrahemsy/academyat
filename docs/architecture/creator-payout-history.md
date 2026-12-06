# Creator payout request history

## Endpoint

An authenticated creator can list payout requests belonging to their own workspace:

`GET /api/v1/creator/payouts?limit=50`

The API derives the creator profile from the authenticated account and does not accept a creator ID from the client. The result is newest first and the requested limit is clamped to 1–100.

The response includes request amount and currency, provider, destination reference, status, review metadata, external provider transfer reference (when recorded), and timestamps. The endpoint is read-only and does not permit creators to change payout status or destination after submission.

## Money movement boundary

A request in `requested`, `under_review`, or `approved` is not a transfer. A creator may see the status history and a provider reference after an administrator records it. Actual money movement remains outside the current sandbox/manual workflow.
