# Marketplace & Billing Phase 1 — implementation status

Branch: `feature/phase1-marketplace-billing`  
Base: `feature/platform-multitenant-foundation`  
Date: 2026-12-06

## Delivered in this branch

### Schema (existing, unchanged)
- `20261206_z_creator_marketplace_billing.sql` — plans, prices, price audit (super_admin only), provider configs, commission rules/entries, payment transactions (idempotency_key UNIQUE), payout requests.
- No card numbers, CVV, or raw provider secrets stored in PostgreSQL.

### Application layer (new)
| Component | Role |
|---|---|
| `MarketplaceBillingStore` | Plans, country/currency prices, audited price changes, commission resolution, captured payments with balanced ledger, refunds, payouts, provider eligibility |
| `PaymentProvider` / `SandboxPaymentProvider` | Independent provider interface; sandbox checkout + HMAC webhook verification; no real money |
| `PaymentProviderResolver` | Selects active provider by country/currency/environment; returns null when market unsupported |
| `MarketplaceBillingEndpoints` | Super-admin plans/prices/commissions/providers/refunds/payouts; creator balance & payout request; sandbox checkout & webhook |
| `BillingServiceRegistration` | DI extension `AddMarketplaceBilling()` |
| Unit tests | `MarketplaceBillingMathTests` (split always balances), `SandboxPaymentProviderTests` (signature, idempotent session) |

### Security guarantees implemented in code
- Price mutations require SuperAdmin policy **and** explicit `IsSuperAdmin` check; audit rows enforce `actor_platform_role = 'super_admin'`.
- Payment capture is idempotent on `idempotency_key`; concurrent duplicates re-read existing row.
- Commission entries always satisfy `platform + creator = gross` (DB check + integer math).
- Full refunds reverse pending/available/held commission entries.
- Webhook rejects missing/invalid signatures (constant-time compare).
- Provider config stores only `credentials_secret_reference`, never raw secrets.
- Unsupported country/provider combinations are not activated; resolver returns null.

### Program.cs wiring required

After `AddSingleton<AuthTokenService>()` (or via extension):

```csharp
builder.Services.AddMarketplaceBilling();
```

Before `app.Run()`:

```csharp
app.MapEducatorCreatorEndpoints();
app.MapMarketplaceBillingEndpoints();
```

If `Program.cs` on this branch still shows a placeholder, restore it from `feature/platform-multitenant-foundation` and apply the two calls above.

### Explicitly not done (by design for phase 1)
- Live payment provider adapters (only sandbox).
- Real fund transfers / production payouts.
- Flutter UI changes (out of scope per request).
- Identity core table changes.
- Google Play / App Store receipt validation production path.
- Applying the SQL migration to a live database (runner exists on parent branch; apply in staging first).

### Test notes
- Math and sandbox unit tests do not require PostgreSQL.
- Integration tests against a real DB remain to be run once CI PostgreSQL is healthy.
- No production credentials or card data are used.

### PR target
Open against the integration branch (`feature/platform-multitenant-foundation`). Do **not** merge to `main`.
