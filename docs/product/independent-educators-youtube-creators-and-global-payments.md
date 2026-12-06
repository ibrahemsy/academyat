# Independent educators, YouTube learning creators and global monetization

## Product decision

Academiyat is a global learning marketplace for institutions, independent educators and educational content creators. An educator does not need an academy, school, university or other institutional affiliation to open a creator workspace, publish eligible learning products, reach learners and earn revenue. Institutional affiliation remains optional and separately authorized.

One person and one account may act as a learner, independent tutor, trainer, lecturer, institution educator and/or YouTube learning creator at the same time. Roles and workspace permissions are additive and scoped; do not create duplicate accounts for each capacity.

## Creator types and onboarding

Support independent private tutors, school-subject teachers, professional/vocational trainers, independent university lecturers and academic tutors, YouTube educational channel owners, and institution-affiliated educators.

Onboarding flow:
1. Sign in or register one platform account.
2. Choose one or more creator types and country of operation.
3. Create a public creator profile and teaching subjects/languages.
4. Submit identity, qualification and any country/subject-specific evidence required for the relevant trust tier. Keep private evidence separate from public profile data.
5. Accept creator, copyright, content, marketplace, payout and tax terms applicable to the country.
6. Configure a payout provider when supported. Creator activation, publishing, selling and payout eligibility are separate states.
7. Create a course, tutoring offer, learning channel or playlist collection.
8. Submit content for moderation/rights review where required before publication.

A person may start with free content and later offer paid products. Badges must distinguish identity verification, qualification review, channel ownership verification and content quality; none implies an official professional licence unless a competent authority has confirmed it.

## Independent educator workspace

The workspace supports a public profile, biography, subjects, languages, teaching modes and availability; course/program creation without an academy_id requirement; course -> level -> unit -> lesson curriculum; recorded lessons, PDFs, attachments, live-session links and notes; quizzes, question banks, assignments, private answer keys, grading and feedback; student rosters, enrollment requests, announcements and progress limited to the creator's own products; learner preview, draft/review/published states, revisions and audit history; pricing and sales analytics, commission breakdown, refunds/chargebacks and payout status; and least-privilege co-instructor/assistant grants.

The platform controls marketplace fee policy and allowed payment rails. Creators may set course prices only within platform, country, currency, tax and provider rules. If the business owner decides all course prices are centrally controlled, enforce that as a server-side global policy, not a UI-only convention.

## Google Drive as a creator-owned media source

Creators may connect Google Drive through Google OAuth and select files/folders using an approved picker flow.

Required design:
- Request the narrowest feasible Drive scopes; prefer picker/app-created-file scopes when they satisfy the workflow. Do not ask for full-drive access by default.
- Store OAuth refresh/access credentials encrypted using managed key/secret infrastructure. Never store plaintext tokens in Git, logs, analytics or Flutter preferences.
- Persist connection metadata, granted scopes, provider subject, token expiry, connection status and revocation timestamps. Store a secret reference or encrypted credential, not a plaintext token.
- The creator chooses each file to attach to a course/lesson. Do not ingest the entire Drive automatically.
- Check ownership/access and MIME type; validate size, quota, malware scanning, copyright declarations and supported formats.
- Prefer copying selected content into Academiyat-controlled private object storage for reliable playback, access revocation and short-lived delivery URLs. A Drive share link is not a secure media delivery system.
- Learners must never receive the creator's OAuth token or unrestricted Drive folder link.
- Disconnect must revoke the Google grant where supported, stop sync, and follow a documented policy for already-imported licensed assets.
- Support resync, deleted/moved file detection, failed-sync retry, audit logs and per-creator storage quotas.

Google OAuth verification, sensitive/restricted scopes and Google API policies may require external review and cannot be guaranteed within the development schedule.

## YouTube educational creators

Creators may connect or verify a YouTube channel and create an in-app learning collection from their channel or selected playlists.

Capabilities:
- Public creator page with verified channel link and description.
- Add a channel URL or select playlists owned by/authorized for the creator.
- Import playlist metadata and ordered video references using permitted YouTube APIs; allow manual ordering, grouping into modules/lessons, titles, descriptions, thumbnails and supplemental links.
- Map each playlist/video to a course, level, unit and lesson; preserve original YouTube video IDs and canonical links.
- Create Academiyat-native quizzes, question banks, assignments, downloadable resources and discussion prompts alongside each video or playlist.
- Add prerequisites, lesson completion rules and course-level progress without claiming to control YouTube's own watch history.
- Deep-link or embed videos using the permitted YouTube player. Respect branding, ads, playback, API attribution, privacy-enhanced embedding where appropriate, and current YouTube API/Terms requirements.
- Never download, re-host, strip ads from, or bypass restrictions on YouTube videos without explicit rights and a permitted licence.
- Support manual playlist URL entry if API quota or channel verification is unavailable, with clearly labelled unverified ownership and moderation.
- Imported YouTube metadata does not mean Academiyat owns the video or has permission to sell access to it.

Students should be able to open Academiyat from a creator's channel description and follow a creator-specific deep link or referral code. Attribute installs, sign-ups, enrollments and purchases only with transparent notice and privacy-compliant consent. Referral rewards need fraud controls and compliance review.

## Assessments and student privacy

- A creator can create quizzes, question banks, assignments, answer explanations and timed assessments for their own courses.
- Correct answers and grading rubrics remain server-side until submission or authorized review.
- Students see only their own submissions, scores and feedback. Creators see only learners enrolled in or otherwise authorized for their own products.
- Support randomization, attempt limits, deadlines, accessibility, accommodations and audit history.
- Protect minors with age-appropriate defaults, guardian/consent requirements where applicable, and restricted direct messaging.
- Never expose student lists or learning analytics to a YouTube channel or external Google account.

## Marketplace commissions and creator earnings

Every sale creates an immutable financial ledger recording gross amount/currency, tax, discounts, refunds and chargebacks, provider fee where supplied, platform commission rate and amount with policy version, creator net receivable and settlement currency, and payout/reserve/refund/dispute references.

Platform commission rules are configured by the General Super Admin with effective dates, country/product/provider scope, audit history and preview calculations. Do not retroactively change commission on completed transactions. Creator balances are ledger-derived, not manually editable totals.

Payout onboarding, KYC/AML, tax reporting, sanctions screening, minimum payout thresholds, reserves and chargeback handling depend on the selected licensed provider and country. Academiyat must not collect or store raw card numbers or bank credentials.

## Global local-payment architecture

Implement provider adapters rather than one hard-coded gateway:
- Country/region availability registry.
- Currency, minor-unit precision, supported methods and settlement currencies.
- Provider configuration, credentials in secret management, webhook verification and idempotency.
- Hosted checkout/tokenized payment flow.
- Payment intents, authorization/capture where supported, refunds, disputes and reconciliation.
- Creator onboarding and payouts as a separate provider capability.
- Country-specific taxes, invoices, consumer rights and restricted categories.
- Sandbox/test mode and provider health/status.
- Feature flags to enable a provider only after legal, commercial and technical approval.

The first release should implement one provider end-to-end in a selected launch country only after the business owner chooses the country and obtains a merchant account. Keep interfaces ready for more providers; do not claim worldwide payment coverage until each country/provider is contracted, tested and compliant.

## Subscription pricing and General Super Admin governance

Only the global General Super Admin may create, change, schedule, activate or retire platform subscription products and their canonical prices. Institution administrators, educators, support agents and ordinary admins must not have these permissions.

Required controls:
- Product tiers, billing period, free trial, grace period, cancellation, renewal and entitlement rules.
- Base price per supported currency/region, tax display rules, effective dates and localized storefront metadata.
- Separate platform subscription prices from educator course prices and creator commission rates.
- Draft -> reviewed -> scheduled -> published lifecycle, mandatory audit event and before/after values.
- Optional two-person approval for high-impact changes.
- Preview impact by country/storefront and record actor, timestamp, reason and provider response.
- Mobile clients never submit or alter authoritative prices. The server validates store product/offer and entitlement receipt.

For Google Play:
- Google Play Console/Google Play Developer API is the authoritative publishing channel for Play subscription products, base plans, offers and regional prices.
- The General Super Admin may initiate and approve a price change inside Academiyat, but the backend can publish it only with properly authorized Play Console developer credentials and supported API operations.
- Reconcile the provider's resulting product/price state before showing it as active. Handle review, propagation delays, country-specific pricing and existing-subscriber price-change rules.
- Use Google Play Billing for Play-distributed Android digital subscriptions/content where required by the applicable Play policy and market/program rules. Validate purchase tokens server-side and grant entitlements only after verification.
- An in-app price change does not guarantee an instant Play Store listing change and cannot bypass Google review/policy.

For Apple distribution, add a separate App Store Connect/StoreKit adapter if iOS is in launch scope; Google Play pricing controls do not govern Apple storefronts.

## Recommended data domains

Use additive, tenant-safe tables/entities with UUID identifiers and explicit lifecycle states:
- creator_workspaces, creator_workspace_members, creator_profiles.
- creator_content_sources, external_provider_connections, external_assets, external_sync_jobs.
- creator_channels, creator_playlists, creator_playlist_items, creator_lesson_links.
- Reuse and extend existing course, lesson, assessment, enrollment and progress domains; avoid a parallel learning engine.
- marketplace_products, marketplace_offers, marketplace_orders, payment_transactions, refunds, disputes.
- commission_policies, commission_ledger_entries, creator_balances (derived/read model), payout_accounts (provider references only), payouts.
- payment_providers, provider_country_capabilities, provider_webhook_events.
- platform_subscription_products, subscription_price_versions, store_product_mappings, verified_store_purchases, user_entitlements.
- referral_codes and referral_attributions with fraud and consent controls.
- Every financial or privileged configuration change must be append-only audited.

Before implementing SQL, map these domains to the current schema and migration runner. Do not assume a standalone SQL file is automatically applied by IdentityStore.InitializeAsync.

## Security, legal and operational acceptance

- Enforce ownership and authorization in .NET API and database policies where available; never trust client-supplied creator IDs or prices.
- Separate global Super Admin, marketplace operations, finance reviewer, content moderator, institution admin and creator permissions.
- Require MFA/step-up confirmation for global pricing, payout and provider credential changes.
- Encrypt provider tokens and secrets; rotate them; redact logs.
- Verify webhooks cryptographically and process them idempotently.
- Keep an immutable ledger and daily provider reconciliation.
- Add content reporting, copyright takedown, appeal and repeat-infringer procedures.
- Publish clear terms for creator revenue share, refunds, payout delays, content licences and platform commission.
- Complete privacy, child-safety, tax, consumer-protection and marketplace legal reviews per launch country.
- Add monitoring, backup/restore, rate limits, abuse prevention and incident procedures.

## Explicit non-goals for the first 30-day delivery

- Worldwide activation of every local payment provider.
- Guaranteed Google OAuth verification or YouTube API quota approval.
- Fully automated global tax/KYC/legal compliance.
- A proprietary global video CDN/transcoding pipeline.
- Automatic transfer of ownership or monetization rights for YouTube content.
- Fully automated Play Store price publishing until credentials, API permissions and provider behavior are tested.


## Creator workspace approval lifecycle

Independent educator onboarding is a two-stage workflow: the user first creates or updates an educator profile, then requests a creator workspace with one or more supported creator types. New workspaces enter `pending_review` and are not eligible to publish courses until approved by a SuperAdmin. The administration API exposes a bounded pending-review queue and an audited review action; approval activates the workspace, while rejection/suspension prevents creator publishing. Workspace ownership is checked server-side, and only the SuperAdmin policy can activate or suspend a creator workspace.


## Independent creator course authoring

Once a creator workspace is activated by a SuperAdmin, its owner can create private draft courses, add course levels, add an initial unit, and author draft lessons. Course and level writes use the existing optimistic-version endpoints; submissions remain drafts/private until the platform review workflow publishes them. The Flutter creator workspace hides course-authoring controls while the workspace is pending review or suspended.


## Creator content moderation

The SuperAdmin console has separate queues for pending creator workspaces and submitted creator courses/YouTube collections. Course and playlist submissions remain private until a reviewer explicitly publishes them. Rejection/suspension is recorded through the existing review APIs and the pending item is removed from the moderation queue. Public creator catalogues expose only published content.


## YouTube channel ownership verification

Newly linked YouTube channels remain in `pending` verification state. A SuperAdmin reviews the channel URL and external channel ID in a dedicated bounded moderation queue, then marks the channel `verified` or `rejected`. The decision is audited. The creator cannot self-assert verification, and the API does not expose a channel as verified merely because a URL was supplied.


## Creator-owned course assessments

Course owners can create a draft assessment containing multiple questions. The authoring interface supports single-choice, multiple-choice and short-answer questions, localized prompts/options, points, and answer keys. The API validates question and answer structure server-side. Draft assessments remain private; public student projections remove all answer keys and only include assessments approved for publication.


## Implementation snapshot — 2026-12-06

The repository currently contains an initial marketplace billing foundation: server-priced creator-course checkout intents, provider adapter resolution, a sandbox adapter with signed webhook verification, idempotent captured-payment recording, commission ledger entries, refund handling, creator balance/ledger endpoints, payout requests and super-admin payout review. These capabilities are not equivalent to a live payment launch: the registered provider in this branch is sandbox-only, and real provider adapters, country-by-country legal/provider onboarding, reconciliation and production secret-vault integration remain prerequisites.

Recent hardening:
- Creator available balance subtracts pending payout reservations and any paid payout amount not yet represented by fully settled commission-ledger entries. Partial payouts therefore cannot remain withdrawable or be requested a second time.
- Payout creation and administrative review transitions share a per-creator/currency PostgreSQL advisory lock, preventing concurrent requests from reserving the same spendable balance.
- Currency codes are validated as three ASCII letters at the balance and ledger API boundary.
- Provider configuration validates provider keys, optional country/currency scopes, secret-reference length/control characters, and capability document size.
- A production provider cannot be marked active unless an adapter for that provider/environment is actually registered. The sandbox adapter cannot be activated as a production processor.
- Production activation requires a secret-manager reference; secret values are never accepted as provider configuration or returned to the client.

The learner-facing creator-course assessment path now includes server-side grading, persisted attempts, assessment-version revalidation and private attempt-history responses. The student UI displays the latest five attempts and does not expose answer payloads in history.

Still outstanding before release:
- Google Drive OAuth connection, secure token storage, file picker/import pipeline and revocation lifecycle.
- Real production payment adapters and secret-vault integration; sandbox simulation is not real money movement.
- Payout provider execution, KYC/AML, tax and country-specific legal checks.
- End-to-end CI/build execution and production deployment verification.
