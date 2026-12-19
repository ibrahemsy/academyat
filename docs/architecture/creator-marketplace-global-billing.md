# Independent educators, learning creators and global marketplace

## Product decision

Academiyat supports three paths without requiring institutional membership: independent teachers/trainers/tutors/lecturers; YouTube education creators; and existing institutions. A person has one identity and may be a learner, independent educator, creator and institution member simultaneously. Independent profiles never grant access to an institution's private learners or content.

## Creator onboarding

Self-service application, email verification, country, language, profile and teaching categories. Qualification evidence is private and reviewed separately from ratings; a verification badge is not a professional license. Free-to-join is the recommended default, monetized through a transparent commission and optional professional subscriptions. Payout activation is a separate compliance workflow.

## Google Drive

Use Google OAuth and the narrowest suitable scopes; prefer the file-picker/selected-file model where possible. Educators choose folders/files to import. Store refresh tokens only in a managed secret vault; PostgreSQL stores a secret reference and granted scopes, never raw tokens. Re-check access during sync, honor revocation, and verify copyright and redistribution rights. Drive remains the source of truth unless the educator explicitly uploads a copy.

## YouTube

Verify channel ownership using supported Google/YouTube APIs. Import authorized/public playlist and video metadata, preserve attribution and source URLs, and do not rehost videos by default. Creators may order playlists, group videos into units and attach Academiyat quizzes, assignments, notes and discussions. Track learning activity inside Academiyat; do not claim private YouTube analytics without actual API authorization. Respect unavailable/deleted/private videos, quotas and YouTube API policies; do not scrape or bypass restrictions.

## Creator studio and learner journey

Each creator receives a public page at /teacher/{slug} and a private studio for courses, playlists, lessons, question banks, quizzes, assignments, announcements, previews, pricing, enrollments, progress and analytics. Learners may enroll in many independent courses; progress and assessment attempts remain per enrollment. Discussion and messaging require moderation and minor-safeguarding controls. Reviews must come from eligible learners and have anti-abuse controls.

## Referral attribution and commissions

Issue revocable creator links/codes. Record attributed signups with a disclosed model and time window; prevent self-referrals, bots, duplicate rewards and refund abuse. App-install attribution is not guaranteed where store privacy rules prevent deterministic matching; use deferred deep links or promo codes where available. Commission eligibility is defined per product, country, currency, period and refund/chargeback state. Reverse unearned commissions on refunds/chargebacks. Do not release funds before applicable identity, tax, sanctions and payout-provider checks.

## Pricing authority and app stores

Only the platform super-admin may change platform-wide subscription prices and default commission policy. Enforce authorization on the server, not only in the UI. Record actor, old/new amount, currency, provider, effective date and reason. Platform subscription prices are distinct from creator-set course prices. Google Play and Apple maintain provider-side product catalogues: changing a database value alone does not change a live store price. Synchronization, regional price tiers, review/propagation and existing-subscriber treatment must be verified. Follow current store billing rules by country, app and product.

Never store card numbers, CVVs, bank credentials or raw provider secrets in Academiyat.

## Global/local payments

Implement provider adapters with country/currency/method support, recurring payments, refunds, webhooks, marketplace splits, settlement and payout capabilities. Select providers by learner country, currency, product, device/store policy and provider health. Require idempotency, signed webhook verification, replay protection, reconciliation, refunds and chargeback workflows.

Each country requires provider/merchant eligibility, presentment and settlement currencies, KYC/KYB, tax/invoicing, consumer protection, payout, sanctions/export, privacy/data residency and app-store policy review. For Syria and any country where merchant onboarding or cross-border settlement is restricted, do not promise availability until a provider confirms eligibility and legal review is complete. Keep unsupported markets disabled or pilot-only; do not use unapproved payment workarounds.

## Global admin console

Super-admin controls plans, regional prices, store product mappings, default commissions and contractual overrides, provider activation by country/currency/environment, refunds, payout oversight, reconciliation, creator moderation and immutable audit history. Finance staff may reconcile and process payouts but cannot change global list prices unless explicitly granted that permission. Creator/institution admins cannot change platform subscription prices.

## 30-day controlled pilot plan

| Days | Deliverable | Exit criteria |
|---|---|---|
| 1-4 | Domain model, creator onboarding, permissions and audit | Independent creator applies without academy membership; tenant boundaries hold |
| 5-9 | Creator profile/studio, public page, course/playlist structure | Creator drafts and submits a learning offer |
| 10-14 | Assessments, question bank, enrollments and progress | Learner enrolls, attempts quiz and sees per-course progress |
| 15-18 | Drive and YouTube OAuth prototypes | Test accounts connect and import authorized metadata; secrets are vaulted |
| 19-22 | Referral attribution and commission ledger | Simulated purchase/refund creates and reverses correct ledger entries |
| 23-26 | Plans, super-admin pricing and one eligible provider/store sandbox | Only super-admin changes prices; signed webhooks and idempotency pass |
| 27-30 | Security, regression and pilot release candidate | End-to-end pilot passes; unsupported countries/providers are explicitly disabled |

This is a pilot target, not a promise of global payment coverage or guaranteed store approval within 30 days.

## Out of scope for the first 30 days

Every country's payment onboarding; guaranteed instant Play Store price changes; global automated payouts; full video hosting/transcoding/CDN; advanced AI tutor; live classroom at scale; automated tax compliance; enterprise ERP integrations.

## Technical boundaries

.NET remains authoritative for identity, authorization, creators, enrollments, prices, payment state and ledger. Flutter owns learner, creator and admin experiences. Python may handle recommendations, classification and learning analytics, but must not own identity, permissions, money or authoritative enrollment state. PostgreSQL stores relational records and audit metadata; OAuth/provider secrets live in a managed vault; media belongs in suitable object storage. External integrations are asynchronous, retryable, observable and idempotent.

## Migration note

The accompanying SQL is additive and has not been applied to a live database. Review it against the exact deployed schema, migration runner, row-level security/authorization model and country/provider compliance before execution. It stores secret references rather than credentials.
