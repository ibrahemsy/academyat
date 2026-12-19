-- Academiyat educator lifecycle foundation
-- Safe additive migration. Existing academy memberships and course assignments remain intact.
BEGIN;

CREATE TABLE IF NOT EXISTS educator_profiles (
    user_id uuid PRIMARY KEY REFERENCES academy_users(id) ON DELETE CASCADE,
    display_name text NOT NULL DEFAULT '',
    biography text NOT NULL DEFAULT '',
    country_code char(2),
    time_zone text,
    languages text[] NOT NULL DEFAULT '{}',
    teaching_modes text[] NOT NULL DEFAULT '{}',
    experience_years smallint CHECK (experience_years IS NULL OR experience_years BETWEEN 0 AND 80),
    public_profile boolean NOT NULL DEFAULT false,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft','submitted','published','suspended')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS educator_categories (
    code text PRIMARY KEY,
    display_name jsonb NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    sort_order integer NOT NULL DEFAULT 0
);

INSERT INTO educator_categories (code, display_name, sort_order) VALUES
    ('school_teacher', '{"ar":"مدرس مدرسي","en":"School teacher"}', 10),
    ('professional_trainer', '{"ar":"مدرب مهني","en":"Professional trainer"}', 20),
    ('university_faculty', '{"ar":"عضو هيئة تدريس جامعية","en":"University faculty"}', 30),
    ('lecturer', '{"ar":"محاضر","en":"Lecturer"}', 40),
    ('subject_expert', '{"ar":"خبير اختصاص","en":"Subject-matter expert"}', 50),
    ('tutor', '{"ar":"مدرس خصوصي","en":"Tutor"}', 60),
    ('institution_instructor', '{"ar":"مدرس منتسب لمؤسسة","en":"Institution instructor"}', 70)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS educator_profile_categories (
    user_id uuid NOT NULL REFERENCES educator_profiles(user_id) ON DELETE CASCADE,
    category_code text NOT NULL REFERENCES educator_categories(code) ON DELETE RESTRICT,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, category_code)
);

CREATE TABLE IF NOT EXISTS educator_credentials (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES educator_profiles(user_id) ON DELETE CASCADE,
    credential_type text NOT NULL
        CHECK (credential_type IN ('degree','teaching_certificate','professional_license','experience','other')),
    title text NOT NULL,
    issuing_organization text NOT NULL,
    issuing_country char(2),
    issued_on date,
    expires_on date,
    verification_status text NOT NULL DEFAULT 'unsubmitted'
        CHECK (verification_status IN ('unsubmitted','pending_review','verified','rejected','expired','revoked')),
    evidence_storage_key text,
    reviewer_user_id uuid REFERENCES academy_users(id) ON DELETE SET NULL,
    reviewed_at timestamptz,
    reviewer_note text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on),
    CHECK (
        (verification_status = 'verified' AND reviewer_user_id IS NOT NULL AND reviewed_at IS NOT NULL)
        OR verification_status <> 'verified'
    )
);
CREATE INDEX IF NOT EXISTS ix_educator_credentials_user_status
    ON educator_credentials(user_id, verification_status, created_at DESC);
CREATE INDEX IF NOT EXISTS ix_educator_credentials_review_queue
    ON educator_credentials(created_at)
    WHERE verification_status = 'pending_review';

CREATE TABLE IF NOT EXISTS educator_affiliations (
    id uuid PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES educator_profiles(user_id) ON DELETE CASCADE,
    academy_id text NOT NULL REFERENCES academies(id) ON DELETE CASCADE,
    role text NOT NULL
        CHECK (role IN ('teacher','trainer','lecturer','teaching_assistant','academic_reviewer','department_head')),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','active','suspended','ended','rejected')),
    approved_by uuid REFERENCES academy_users(id) ON DELETE SET NULL,
    approved_at timestamptz,
    starts_at timestamptz,
    ends_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at >= starts_at),
    UNIQUE (user_id, academy_id, role)
);
CREATE INDEX IF NOT EXISTS ix_educator_affiliations_user_status
    ON educator_affiliations(user_id, status);
CREATE INDEX IF NOT EXISTS ix_educator_affiliations_academy_status
    ON educator_affiliations(academy_id, status, role);

-- Preserve existing assignments while making the educator's course responsibility explicit.
ALTER TABLE academy_course_instructors
    ADD COLUMN IF NOT EXISTS responsibility text NOT NULL DEFAULT 'lead_instructor';
ALTER TABLE academy_course_instructors
    DROP CONSTRAINT IF EXISTS ck_academy_course_instructors_responsibility;
ALTER TABLE academy_course_instructors
    ADD CONSTRAINT ck_academy_course_instructors_responsibility
    CHECK (responsibility IN ('lead_instructor','co_instructor','teaching_assistant','academic_reviewer'));

CREATE INDEX IF NOT EXISTS ix_academy_course_instructors_responsibility
    ON academy_course_instructors(academy_id, course_id, responsibility);

COMMIT;
