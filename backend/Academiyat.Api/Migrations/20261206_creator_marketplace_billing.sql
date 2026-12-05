-- Academiyat creator marketplace and billing foundation.
-- Additive only. Review against deployed schema before applying.
-- OAuth refresh tokens and provider secrets belong in a secret vault, never here.
BEGIN;
CREATE TABLE IF NOT EXISTS creator_profiles (
 id uuid PRIMARY KEY, user_id uuid NOT NULL UNIQUE REFERENCES academy_users(id) ON DELETE CASCADE,
 public_slug text NOT NULL UNIQUE, display_name text NOT NULL, biography text NOT NULL DEFAULT '',
 country_code char(2), preferred_currency char(3),
 status text NOT NULL DEFAULT 'pending_review' CHECK (status IN ('draft','pending_review','active','suspended','closed')),
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS creator_profile_types (
 creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE CASCADE,
 creator_type text NOT NULL CHECK (creator_type IN ('independent_teacher','professional_trainer','private_tutor','university_lecturer','youtube_educator')),
 PRIMARY KEY (creator_profile_id, creator_type)
);
CREATE TABLE IF NOT EXISTS creator_external_channels (
 id uuid PRIMARY KEY, creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE CASCADE,
 provider text NOT NULL CHECK (provider IN ('youtube')), external_channel_id text NOT NULL,
 channel_title text NOT NULL, channel_url text NOT NULL,
 verification_status text NOT NULL DEFAULT 'pending' CHECK (verification_status IN ('pending','verified','rejected','revoked')),
 verified_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (provider, external_channel_id)
);
CREATE TABLE IF NOT EXISTS creator_external_playlists (
 id uuid PRIMARY KEY, channel_id uuid NOT NULL REFERENCES creator_external_channels(id) ON DELETE CASCADE,
 external_playlist_id text NOT NULL, title text NOT NULL, description text NOT NULL DEFAULT '',
 playlist_url text NOT NULL, display_order integer NOT NULL DEFAULT 0 CHECK (display_order >= 0),
 visibility text NOT NULL DEFAULT 'public' CHECK (visibility IN ('public','unlisted','private')),
 last_synced_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (channel_id, external_playlist_id)
);
CREATE TABLE IF NOT EXISTS creator_external_lessons (
 id uuid PRIMARY KEY, playlist_id uuid NOT NULL REFERENCES creator_external_playlists(id) ON DELETE CASCADE,
 external_video_id text NOT NULL, title text NOT NULL, video_url text NOT NULL,
 display_order integer NOT NULL DEFAULT 0 CHECK (display_order >= 0),
 is_available boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (playlist_id, external_video_id)
);
CREATE TABLE IF NOT EXISTS creator_drive_connections (
 id uuid PRIMARY KEY, creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE CASCADE,
 google_subject text NOT NULL, google_email text, granted_scopes text[] NOT NULL DEFAULT '{}',
 token_secret_reference text NOT NULL,
 status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','reauthorization_required','revoked','disconnected')),
 connected_at timestamptz NOT NULL DEFAULT now(), disconnected_at timestamptz,
 UNIQUE (creator_profile_id, google_subject)
);
CREATE TABLE IF NOT EXISTS creator_drive_folders (
 id uuid PRIMARY KEY, drive_connection_id uuid NOT NULL REFERENCES creator_drive_connections(id) ON DELETE CASCADE,
 external_folder_id text NOT NULL, folder_name text NOT NULL, academy_course_id text,
 sync_enabled boolean NOT NULL DEFAULT false, last_synced_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (drive_connection_id, external_folder_id)
);
CREATE TABLE IF NOT EXISTS creator_referral_codes (
 id uuid PRIMARY KEY, creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE CASCADE,
 code text NOT NULL UNIQUE, landing_path text NOT NULL,
 status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','paused','revoked')),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS creator_referral_attributions (
 id uuid PRIMARY KEY, referral_code_id uuid NOT NULL REFERENCES creator_referral_codes(id) ON DELETE RESTRICT,
 learner_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE CASCADE,
 attributed_at timestamptz NOT NULL DEFAULT now(),
 attribution_model text NOT NULL DEFAULT 'first_touch' CHECK (attribution_model IN ('first_touch','last_touch','campaign')),
 expires_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (learner_user_id, attribution_model)
);
CREATE TABLE IF NOT EXISTS platform_subscription_plans (
 id uuid PRIMARY KEY, plan_key text NOT NULL UNIQUE, display_name jsonb NOT NULL,
 billing_interval text NOT NULL CHECK (billing_interval IN ('monthly','yearly','one_time')),
 is_active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS platform_prices (
 id uuid PRIMARY KEY, plan_id uuid NOT NULL REFERENCES platform_subscription_plans(id) ON DELETE CASCADE,
 country_code char(2), currency_code char(3) NOT NULL,
 amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
 provider text NOT NULL CHECK (provider IN ('google_play','apple_app_store','web','local_provider')),
 provider_product_id text, effective_from timestamptz NOT NULL DEFAULT now(), effective_until timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (effective_until IS NULL OR effective_until > effective_from)
);
CREATE INDEX IF NOT EXISTS ix_platform_prices_lookup ON platform_prices(plan_id,country_code,currency_code,provider,effective_from DESC);
CREATE TABLE IF NOT EXISTS platform_price_change_audit (
 id uuid PRIMARY KEY, price_id uuid REFERENCES platform_prices(id) ON DELETE SET NULL,
 plan_id uuid NOT NULL REFERENCES platform_subscription_plans(id) ON DELETE RESTRICT,
 actor_user_id uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT,
 actor_platform_role text NOT NULL CHECK (actor_platform_role = 'super_admin'),
 previous_amount_minor bigint, new_amount_minor bigint NOT NULL CHECK (new_amount_minor >= 0),
 currency_code char(3) NOT NULL, provider text NOT NULL, reason text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS payment_provider_configs (
 id uuid PRIMARY KEY, provider_key text NOT NULL, country_code char(2), currency_code char(3),
 environment text NOT NULL CHECK (environment IN ('sandbox','production')),
 status text NOT NULL DEFAULT 'disabled' CHECK (status IN ('disabled','pending_setup','testing','active','suspended')),
 credentials_secret_reference text, capabilities jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE (provider_key,country_code,currency_code,environment)
);
CREATE TABLE IF NOT EXISTS marketplace_commission_rules (
 id uuid PRIMARY KEY, creator_profile_id uuid REFERENCES creator_profiles(id) ON DELETE CASCADE,
 country_code char(2), product_type text NOT NULL CHECK (product_type IN ('course','subscription','live_session','digital_resource')),
 commission_basis_points integer NOT NULL CHECK (commission_basis_points BETWEEN 0 AND 10000),
 effective_from timestamptz NOT NULL DEFAULT now(), effective_until timestamptz,
 created_by uuid NOT NULL REFERENCES academy_users(id) ON DELETE RESTRICT, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (effective_until IS NULL OR effective_until > effective_from)
);
CREATE TABLE IF NOT EXISTS marketplace_payment_transactions (
 id uuid PRIMARY KEY, learner_user_id uuid REFERENCES academy_users(id) ON DELETE SET NULL,
 creator_profile_id uuid REFERENCES creator_profiles(id) ON DELETE SET NULL,
 provider_key text NOT NULL, provider_transaction_id text, idempotency_key text NOT NULL UNIQUE,
 currency_code char(3) NOT NULL, gross_amount_minor bigint NOT NULL CHECK (gross_amount_minor >= 0),
 refunded_amount_minor bigint NOT NULL DEFAULT 0 CHECK (refunded_amount_minor >= 0),
 status text NOT NULL CHECK (status IN ('created','pending','authorized','captured','partially_refunded','refunded','failed','cancelled')),
 metadata jsonb NOT NULL DEFAULT '{}'::jsonb, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
 CHECK (refunded_amount_minor <= gross_amount_minor), UNIQUE (provider_key,provider_transaction_id)
);
CREATE TABLE IF NOT EXISTS marketplace_commission_entries (
 id uuid PRIMARY KEY, transaction_id uuid NOT NULL REFERENCES marketplace_payment_transactions(id) ON DELETE RESTRICT,
 creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE RESTRICT,
 rule_id uuid REFERENCES marketplace_commission_rules(id) ON DELETE SET NULL,
 currency_code char(3) NOT NULL, gross_amount_minor bigint NOT NULL CHECK (gross_amount_minor >= 0),
 platform_amount_minor bigint NOT NULL CHECK (platform_amount_minor >= 0),
 creator_amount_minor bigint NOT NULL CHECK (creator_amount_minor >= 0),
 status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','available','held','reversed','paid')),
 available_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 CHECK (platform_amount_minor + creator_amount_minor = gross_amount_minor)
);
CREATE TABLE IF NOT EXISTS creator_payout_requests (
 id uuid PRIMARY KEY, creator_profile_id uuid NOT NULL REFERENCES creator_profiles(id) ON DELETE RESTRICT,
 currency_code char(3) NOT NULL, amount_minor bigint NOT NULL CHECK (amount_minor > 0),
 payout_provider text NOT NULL, destination_reference text NOT NULL,
 status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','under_review','approved','processing','paid','rejected','failed','cancelled')),
 reviewed_by uuid REFERENCES academy_users(id) ON DELETE SET NULL, provider_payout_reference text,
 created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_creator_profiles_status ON creator_profiles(status,created_at DESC);
CREATE INDEX IF NOT EXISTS ix_creator_referrals_code ON creator_referral_codes(code,status);
CREATE INDEX IF NOT EXISTS ix_marketplace_transactions_creator ON marketplace_payment_transactions(creator_profile_id,created_at DESC);
CREATE INDEX IF NOT EXISTS ix_commission_entries_creator_status ON marketplace_commission_entries(creator_profile_id,status,created_at DESC);
COMMIT;
