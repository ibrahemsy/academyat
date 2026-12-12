# Course pricing contract

## Canonical course document

A course may remain a draft without a price while its academic content is being authored. A course whose `status` is `published` must include a `pricing` object in its course JSON document:

```json
{
  "pricing": {
    "currencyCode": "USD",
    "amountMinor": 2500,
    "isFree": false,
    "discountMinor": 0
  }
}
```

- `currencyCode` is an uppercase three-letter currency code; the checkout API must also verify it against the supported ISO 4217 currency allowlist for the academy and payment route.
- `amountMinor` is a non-negative integer in the currency's minor units. Do not use floating-point amounts.
- `isFree: true` requires `amountMinor: 0` and `discountMinor: 0`.
- `isFree: false` requires `amountMinor > 0`.
- `discountMinor` is optional and defaults to zero. For a paid course it must be less than the list amount; the API must compute the payable amount on the server.
- A published course with missing or invalid pricing must not be sold or enrolled through the free-course path.

## Authority and snapshots

Course JSON is the catalogue's declared list price, not proof of payment. The checkout service must load the published course document server-side, validate the academy's permitted currency and discount policy, calculate the final amount using integer arithmetic, and store an immutable order snapshot. A client-supplied amount, currency, discount, or `isFree` flag is never authoritative.

For an explicit free course, the server may use the free-enrollment path only when the course document declares `isFree: true` and `amountMinor: 0`. For a paid course, the server must require a settled order before creating an active enrollment. Pending manual payments (including Sham Cash and in-person payment) do not grant access.

## Existing catalogue migration

The currently tracked course documents are drafts and may omit pricing while under authoring. Before publishing any of them, the academy administrator must choose an explicit price and currency or explicitly mark the course free. Do not bulk-mark imported courses as free merely to satisfy schema validation.

## Release validation

The JSON schema enforces the presence and basic shape of pricing on published course documents. The API must repeat validation at checkout because schema validation at authoring/import time is not a security boundary. Add tests for missing pricing, free-price consistency, positive paid amounts, invalid currency, discount overflow, and wrong-academy currency policy before enabling paid checkout.
