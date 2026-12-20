BEGIN;

-- Subject-neutral curriculum documents. Variable lesson structures are stored
-- as validated JSONB blocks; ownership, versioning and publication remain relational.
CREATE TABLE IF NOT EXISTS public.academy_content_documents (
    id uuid PRIMARY KEY,
    academy_id text NOT NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    document_type text NOT NULL
        CHECK (document_type IN (
            'course', 'level', 'unit', 'lesson', 'assessment',
            'question_bank', 'worksheet', 'workbook_template', 'lesson_pack'
        )),
    document_key text NOT NULL
        CHECK (document_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'),
    course_id text NOT NULL
        CHECK (course_id ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$'),
    parent_document_id uuid NULL
        REFERENCES public.academy_content_documents(id) ON DELETE SET NULL,
    version integer NOT NULL DEFAULT 1 CHECK (version > 0),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    visibility text NOT NULL DEFAULT 'private'
        CHECK (visibility IN ('private', 'unlisted', 'public')),
    body jsonb NOT NULL
        CHECK (jsonb_typeof(body) = 'object'),
    body_sha256 varchar(64) NULL
        CHECK (body_sha256 IS NULL OR body_sha256 ~ '^[a-fA-F0-9]{64}$'),
    created_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    updated_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    published_at timestamptz NULL,
    UNIQUE (academy_id, document_type, document_key, version),
    CONSTRAINT ck_academy_content_publication_state
        CHECK (status = 'published' OR published_at IS NULL)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_documents_course_status
    ON public.academy_content_documents(academy_id, course_id, status, document_type);

CREATE INDEX IF NOT EXISTS ix_academy_content_documents_parent
    ON public.academy_content_documents(parent_document_id)
    WHERE parent_document_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_academy_content_documents_body_gin
    ON public.academy_content_documents USING gin (body jsonb_path_ops);

-- File bytes are never stored in PostgreSQL. The storage key points to a private
-- local/MinIO/S3-compatible object; SHA-256 is the canonical duplicate check.
CREATE TABLE IF NOT EXISTS public.academy_content_assets (
    id uuid PRIMARY KEY,
    asset_key text NOT NULL
        CHECK (asset_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{7,127}
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    owner_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    kind text NOT NULL
        CHECK (kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    mime_type text NOT NULL
        CHECK (length(btrim(mime_type)) BETWEEN 3 AND 160),
    size_bytes bigint NOT NULL
        CHECK (size_bytes > 0 AND size_bytes <= 4294967296),
    sha256 varchar(64) NOT NULL
        CHECK (sha256 ~ '^[a-fA-F0-9]{64}$'),
    storage_provider text NOT NULL
        CHECK (storage_provider IN ('private_local', 'minio', 's3_compatible', 'private_cdn')),
    storage_key text NOT NULL UNIQUE
        CHECK (length(btrim(storage_key)) BETWEEN 1 AND 1024
            AND storage_key !~ '(^/|(^|/)\.\.(/|$))'),
    source_provider text NOT NULL DEFAULT 'direct_upload'
        CHECK (source_provider IN (
            'direct_upload', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'github', 'other'
        )),
    source_object_id text NULL,
    source_file_name text NULL,
    locale varchar(35) NULL,
    media_metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(media_metadata) = 'object'),
    rights_status text NOT NULL DEFAULT 'unknown'
        CHECK (rights_status IN (
            'unknown', 'owned', 'licensed', 'public_domain',
            'creative_commons', 'permission_required', 'rejected'
        )),
    license_id text NULL,
    attribution text NULL,
    malware_scan_status text NOT NULL DEFAULT 'pending'
        CHECK (malware_scan_status IN ('pending', 'clean', 'rejected', 'not_applicable')),
    processing_status text NOT NULL DEFAULT 'pending'
        CHECK (processing_status IN ('pending', 'processing', 'ready', 'failed')),
    status text NOT NULL DEFAULT 'quarantined'
        CHECK (status IN ('quarantined', 'ready', 'rejected', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_media_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_platform_key
    ON public.academy_content_assets(asset_key)
    WHERE tenant_scope = 'platform';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_academy_key
    ON public.academy_content_assets(academy_id, asset_key)
    WHERE tenant_scope = 'academy';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_tenant_sha256
    ON public.academy_content_assets(academy_id, sha256)
    WHERE academy_id IS NOT NULL AND status <> 'archived';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_platform_sha256
    ON public.academy_content_assets(sha256)
    WHERE academy_id IS NULL AND status <> 'archived';

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_scope_kind_status
    ON public.academy_content_assets(academy_id, kind, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_source
    ON public.academy_content_assets(source_provider, source_object_id)
    WHERE source_object_id IS NOT NULL;

-- A concept represents one meaning, not one spelling. A concept image is shared
-- by translations; pronunciation recordings belong to vocabulary entries.
CREATE TABLE IF NOT EXISTS public.academy_learning_concepts (
    id uuid PRIMARY KEY,
    tenant_scope text NOT NULL DEFAULT 'platform'
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    concept_key text NOT NULL
        CHECK (concept_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{1,79}$'),
    domain text NOT NULL
        CHECK (length(btrim(domain)) BETWEEN 1 AND 100),
    category_id text NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_concept_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_platform_key
    ON public.academy_learning_concepts(concept_key)
    WHERE tenant_scope = 'platform';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_academy_key
    ON public.academy_learning_concepts(academy_id, concept_key)
    WHERE tenant_scope = 'academy';

CREATE INDEX IF NOT EXISTS ix_academy_learning_concepts_domain_category
    ON public.academy_learning_concepts(tenant_scope, academy_id, domain, category_id, status);

CREATE TABLE IF NOT EXISTS public.academy_vocabulary_entries (
    id uuid PRIMARY KEY,
    entry_key text NOT NULL
        CHECK (entry_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{2,127}
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    locale varchar(35) NOT NULL
        CHECK (length(locale) BETWEEN 2 AND 35),
    lemma text NOT NULL
        CHECK (length(btrim(lemma)) BETWEEN 1 AND 300),
    transliteration text NULL,
    ipa text NULL,
    part_of_speech text NULL,
    grammatical_features jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(grammatical_features) = 'object'),
    definitions jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(definitions) = 'object'),
    pronunciation_asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    variants jsonb NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(variants) = 'array'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (concept_id, locale, lemma)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_vocabulary_entries_entry_key
    ON public.academy_vocabulary_entries(concept_id, locale, entry_key);

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_locale_lemma
    ON public.academy_vocabulary_entries(locale, lower(lemma));

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_concept_locale
    ON public.academy_vocabulary_entries(concept_id, locale, status);

CREATE TABLE IF NOT EXISTS public.academy_concept_assets (
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    role text NOT NULL
        CHECK (role IN ('primary_image', 'alternate_image', 'diagram', 'audio_example', 'other')),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (concept_id, asset_id, role)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_concept_single_primary_image
    ON public.academy_concept_assets(concept_id)
    WHERE role = 'primary_image';

CREATE TABLE IF NOT EXISTS public.academy_content_document_assets (
    id uuid PRIMARY KEY,
    content_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    block_id text NULL,
    role text NOT NULL
        CHECK (role IN (
            'inline_image', 'audio', 'video', 'attachment', 'worksheet',
            'workbook', 'solution', 'caption', 'transcript', 'other'
        )),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (content_document_id, asset_id, role, block_id)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_assets_asset
    ON public.academy_content_document_assets(asset_id);

-- Imports from Telegram/iCloud/Drive or ZIP are staged and audited before any
-- asset becomes ready. Only provider/object identifiers are retained, never login tokens.
CREATE TABLE IF NOT EXISTS public.academy_content_import_batches (
    id uuid PRIMARY KEY,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    source_provider text NOT NULL
        CHECK (source_provider IN (
            'mixed', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'direct_upload', 'other'
        )),
    label text NULL,
    status text NOT NULL DEFAULT 'staging'
        CHECK (status IN ('staging', 'validating', 'validated', 'approved', 'imported', 'failed', 'cancelled')),
    manifest jsonb NOT NULL
        CHECK (jsonb_typeof(manifest) = 'object'),
    validation_report jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(validation_report) = 'object'),
    imported_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    validated_at timestamptz NULL,
    approved_at timestamptz NULL,
    imported_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_batches_scope_status
    ON public.academy_content_import_batches(academy_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.academy_content_import_items (
    id uuid PRIMARY KEY,
    batch_id uuid NOT NULL
        REFERENCES public.academy_content_import_batches(id) ON DELETE CASCADE,
    asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    relative_path text NOT NULL
        CHECK (length(relative_path) BETWEEN 1 AND 1024
            AND relative_path !~ '(^/|(^|/)\.\.(/|$))'),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    detected_kind text NULL
        CHECK (detected_kind IS NULL OR detected_kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    mime_type text NULL,
    size_bytes bigint NULL CHECK (size_bytes IS NULL OR size_bytes > 0),
    sha256 varchar(64) NULL CHECK (sha256 IS NULL OR sha256 ~ '^[a-fA-F0-9]{64}$'),
    source_provider text NULL,
    source_object_id text NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'duplicate', 'invalid', 'quarantined', 'ready', 'rejected', 'imported')),
    error_code text NULL,
    error_details jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(error_details) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (batch_id, relative_path)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_batch_status
    ON public.academy_content_import_items(batch_id, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_sha256
    ON public.academy_content_import_items(sha256)
    WHERE sha256 IS NOT NULL;

COMMIT;
),
    tenant_scope text NOT NULL DEFAULT 'academy'
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    owner_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    kind text NOT NULL
        CHECK (kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    mime_type text NOT NULL
        CHECK (length(btrim(mime_type)) BETWEEN 3 AND 160),
    size_bytes bigint NOT NULL
        CHECK (size_bytes > 0 AND size_bytes <= 4294967296),
    sha256 varchar(64) NOT NULL
        CHECK (sha256 ~ '^[a-fA-F0-9]{64}$'),
    storage_provider text NOT NULL
        CHECK (storage_provider IN ('private_local', 'minio', 's3_compatible', 'private_cdn')),
    storage_key text NOT NULL UNIQUE
        CHECK (length(btrim(storage_key)) BETWEEN 1 AND 1024
            AND storage_key !~ '(^/|(^|/)\.\.(/|$))'),
    source_provider text NOT NULL DEFAULT 'direct_upload'
        CHECK (source_provider IN (
            'direct_upload', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'github', 'other'
        )),
    source_object_id text NULL,
    source_file_name text NULL,
    locale varchar(35) NULL,
    media_metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(media_metadata) = 'object'),
    rights_status text NOT NULL DEFAULT 'unknown'
        CHECK (rights_status IN (
            'unknown', 'owned', 'licensed', 'public_domain',
            'creative_commons', 'permission_required', 'rejected'
        )),
    license_id text NULL,
    attribution text NULL,
    malware_scan_status text NOT NULL DEFAULT 'pending'
        CHECK (malware_scan_status IN ('pending', 'clean', 'rejected', 'not_applicable')),
    processing_status text NOT NULL DEFAULT 'pending'
        CHECK (processing_status IN ('pending', 'processing', 'ready', 'failed')),
    status text NOT NULL DEFAULT 'quarantined'
        CHECK (status IN ('quarantined', 'ready', 'rejected', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_media_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_tenant_sha256
    ON public.academy_content_assets(academy_id, sha256)
    WHERE academy_id IS NOT NULL AND status <> 'archived';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_platform_sha256
    ON public.academy_content_assets(sha256)
    WHERE academy_id IS NULL AND status <> 'archived';

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_scope_kind_status
    ON public.academy_content_assets(academy_id, kind, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_source
    ON public.academy_content_assets(source_provider, source_object_id)
    WHERE source_object_id IS NOT NULL;

-- A concept represents one meaning, not one spelling. A concept image is shared
-- by translations; pronunciation recordings belong to vocabulary entries.
CREATE TABLE IF NOT EXISTS public.academy_learning_concepts (
    id uuid PRIMARY KEY,
    tenant_scope text NOT NULL DEFAULT 'platform'
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    concept_key text NOT NULL
        CHECK (concept_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{1,79}$'),
    domain text NOT NULL
        CHECK (length(btrim(domain)) BETWEEN 1 AND 100),
    category_id text NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_concept_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_platform_key
    ON public.academy_learning_concepts(concept_key)
    WHERE tenant_scope = 'platform';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_academy_key
    ON public.academy_learning_concepts(academy_id, concept_key)
    WHERE tenant_scope = 'academy';

CREATE INDEX IF NOT EXISTS ix_academy_learning_concepts_domain_category
    ON public.academy_learning_concepts(tenant_scope, academy_id, domain, category_id, status);

CREATE TABLE IF NOT EXISTS public.academy_vocabulary_entries (
    id uuid PRIMARY KEY,
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    locale varchar(35) NOT NULL
        CHECK (length(locale) BETWEEN 2 AND 35),
    lemma text NOT NULL
        CHECK (length(btrim(lemma)) BETWEEN 1 AND 300),
    transliteration text NULL,
    ipa text NULL,
    part_of_speech text NULL,
    grammatical_features jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(grammatical_features) = 'object'),
    definitions jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(definitions) = 'object'),
    pronunciation_asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    variants jsonb NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(variants) = 'array'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (concept_id, locale, lemma)
);

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_locale_lemma
    ON public.academy_vocabulary_entries(locale, lower(lemma));

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_concept_locale
    ON public.academy_vocabulary_entries(concept_id, locale, status);

CREATE TABLE IF NOT EXISTS public.academy_concept_assets (
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    role text NOT NULL
        CHECK (role IN ('primary_image', 'alternate_image', 'diagram', 'audio_example', 'other')),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (concept_id, asset_id, role)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_concept_single_primary_image
    ON public.academy_concept_assets(concept_id)
    WHERE role = 'primary_image';

CREATE TABLE IF NOT EXISTS public.academy_content_document_assets (
    id uuid PRIMARY KEY,
    content_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    block_id text NULL,
    role text NOT NULL
        CHECK (role IN (
            'inline_image', 'audio', 'video', 'attachment', 'worksheet',
            'workbook', 'solution', 'caption', 'transcript', 'other'
        )),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (content_document_id, asset_id, role, block_id)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_assets_asset
    ON public.academy_content_document_assets(asset_id);

-- Imports from Telegram/iCloud/Drive or ZIP are staged and audited before any
-- asset becomes ready. Only provider/object identifiers are retained, never login tokens.
CREATE TABLE IF NOT EXISTS public.academy_content_import_batches (
    id uuid PRIMARY KEY,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    source_provider text NOT NULL
        CHECK (source_provider IN (
            'mixed', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'direct_upload', 'other'
        )),
    label text NULL,
    status text NOT NULL DEFAULT 'staging'
        CHECK (status IN ('staging', 'validating', 'validated', 'approved', 'imported', 'failed', 'cancelled')),
    manifest jsonb NOT NULL
        CHECK (jsonb_typeof(manifest) = 'object'),
    validation_report jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(validation_report) = 'object'),
    imported_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    validated_at timestamptz NULL,
    approved_at timestamptz NULL,
    imported_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_batches_scope_status
    ON public.academy_content_import_batches(academy_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.academy_content_import_items (
    id uuid PRIMARY KEY,
    batch_id uuid NOT NULL
        REFERENCES public.academy_content_import_batches(id) ON DELETE CASCADE,
    asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    relative_path text NOT NULL
        CHECK (length(relative_path) BETWEEN 1 AND 1024
            AND relative_path !~ '(^/|(^|/)\.\.(/|$))'),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    detected_kind text NULL
        CHECK (detected_kind IS NULL OR detected_kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    mime_type text NULL,
    size_bytes bigint NULL CHECK (size_bytes IS NULL OR size_bytes > 0),
    sha256 varchar(64) NULL CHECK (sha256 IS NULL OR sha256 ~ '^[a-fA-F0-9]{64}$'),
    source_provider text NULL,
    source_object_id text NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'duplicate', 'invalid', 'quarantined', 'ready', 'rejected', 'imported')),
    error_code text NULL,
    error_details jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(error_details) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (batch_id, relative_path)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_batch_status
    ON public.academy_content_import_items(batch_id, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_sha256
    ON public.academy_content_import_items(sha256)
    WHERE sha256 IS NOT NULL;

COMMIT;
),
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    locale varchar(35) NOT NULL
        CHECK (length(locale) BETWEEN 2 AND 35),
    lemma text NOT NULL
        CHECK (length(btrim(lemma)) BETWEEN 1 AND 300),
    transliteration text NULL,
    ipa text NULL,
    part_of_speech text NULL,
    grammatical_features jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(grammatical_features) = 'object'),
    definitions jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(definitions) = 'object'),
    pronunciation_asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    variants jsonb NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(variants) = 'array'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (concept_id, locale, lemma)
);

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_locale_lemma
    ON public.academy_vocabulary_entries(locale, lower(lemma));

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_concept_locale
    ON public.academy_vocabulary_entries(concept_id, locale, status);

CREATE TABLE IF NOT EXISTS public.academy_concept_assets (
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    role text NOT NULL
        CHECK (role IN ('primary_image', 'alternate_image', 'diagram', 'audio_example', 'other')),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (concept_id, asset_id, role)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_concept_single_primary_image
    ON public.academy_concept_assets(concept_id)
    WHERE role = 'primary_image';

CREATE TABLE IF NOT EXISTS public.academy_content_document_assets (
    id uuid PRIMARY KEY,
    content_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    block_id text NULL,
    role text NOT NULL
        CHECK (role IN (
            'inline_image', 'audio', 'video', 'attachment', 'worksheet',
            'workbook', 'solution', 'caption', 'transcript', 'other'
        )),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (content_document_id, asset_id, role, block_id)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_assets_asset
    ON public.academy_content_document_assets(asset_id);

-- Imports from Telegram/iCloud/Drive or ZIP are staged and audited before any
-- asset becomes ready. Only provider/object identifiers are retained, never login tokens.
CREATE TABLE IF NOT EXISTS public.academy_content_import_batches (
    id uuid PRIMARY KEY,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    source_provider text NOT NULL
        CHECK (source_provider IN (
            'mixed', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'direct_upload', 'other'
        )),
    label text NULL,
    status text NOT NULL DEFAULT 'staging'
        CHECK (status IN ('staging', 'validating', 'validated', 'approved', 'imported', 'failed', 'cancelled')),
    manifest jsonb NOT NULL
        CHECK (jsonb_typeof(manifest) = 'object'),
    validation_report jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(validation_report) = 'object'),
    imported_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    validated_at timestamptz NULL,
    approved_at timestamptz NULL,
    imported_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_batches_scope_status
    ON public.academy_content_import_batches(academy_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.academy_content_import_items (
    id uuid PRIMARY KEY,
    batch_id uuid NOT NULL
        REFERENCES public.academy_content_import_batches(id) ON DELETE CASCADE,
    asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    relative_path text NOT NULL
        CHECK (length(relative_path) BETWEEN 1 AND 1024
            AND relative_path !~ '(^/|(^|/)\.\.(/|$))'),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    detected_kind text NULL
        CHECK (detected_kind IS NULL OR detected_kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    mime_type text NULL,
    size_bytes bigint NULL CHECK (size_bytes IS NULL OR size_bytes > 0),
    sha256 varchar(64) NULL CHECK (sha256 IS NULL OR sha256 ~ '^[a-fA-F0-9]{64}$'),
    source_provider text NULL,
    source_object_id text NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'duplicate', 'invalid', 'quarantined', 'ready', 'rejected', 'imported')),
    error_code text NULL,
    error_details jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(error_details) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (batch_id, relative_path)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_batch_status
    ON public.academy_content_import_items(batch_id, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_sha256
    ON public.academy_content_import_items(sha256)
    WHERE sha256 IS NOT NULL;

COMMIT;
),
    tenant_scope text NOT NULL DEFAULT 'academy'
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    owner_user_id uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    kind text NOT NULL
        CHECK (kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    mime_type text NOT NULL
        CHECK (length(btrim(mime_type)) BETWEEN 3 AND 160),
    size_bytes bigint NOT NULL
        CHECK (size_bytes > 0 AND size_bytes <= 4294967296),
    sha256 varchar(64) NOT NULL
        CHECK (sha256 ~ '^[a-fA-F0-9]{64}$'),
    storage_provider text NOT NULL
        CHECK (storage_provider IN ('private_local', 'minio', 's3_compatible', 'private_cdn')),
    storage_key text NOT NULL UNIQUE
        CHECK (length(btrim(storage_key)) BETWEEN 1 AND 1024
            AND storage_key !~ '(^/|(^|/)\.\.(/|$))'),
    source_provider text NOT NULL DEFAULT 'direct_upload'
        CHECK (source_provider IN (
            'direct_upload', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'github', 'other'
        )),
    source_object_id text NULL,
    source_file_name text NULL,
    locale varchar(35) NULL,
    media_metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(media_metadata) = 'object'),
    rights_status text NOT NULL DEFAULT 'unknown'
        CHECK (rights_status IN (
            'unknown', 'owned', 'licensed', 'public_domain',
            'creative_commons', 'permission_required', 'rejected'
        )),
    license_id text NULL,
    attribution text NULL,
    malware_scan_status text NOT NULL DEFAULT 'pending'
        CHECK (malware_scan_status IN ('pending', 'clean', 'rejected', 'not_applicable')),
    processing_status text NOT NULL DEFAULT 'pending'
        CHECK (processing_status IN ('pending', 'processing', 'ready', 'failed')),
    status text NOT NULL DEFAULT 'quarantined'
        CHECK (status IN ('quarantined', 'ready', 'rejected', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_media_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_tenant_sha256
    ON public.academy_content_assets(academy_id, sha256)
    WHERE academy_id IS NOT NULL AND status <> 'archived';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_content_assets_platform_sha256
    ON public.academy_content_assets(sha256)
    WHERE academy_id IS NULL AND status <> 'archived';

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_scope_kind_status
    ON public.academy_content_assets(academy_id, kind, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_assets_source
    ON public.academy_content_assets(source_provider, source_object_id)
    WHERE source_object_id IS NOT NULL;

-- A concept represents one meaning, not one spelling. A concept image is shared
-- by translations; pronunciation recordings belong to vocabulary entries.
CREATE TABLE IF NOT EXISTS public.academy_learning_concepts (
    id uuid PRIMARY KEY,
    tenant_scope text NOT NULL DEFAULT 'platform'
        CHECK (tenant_scope IN ('platform', 'academy')),
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    concept_key text NOT NULL
        CHECK (concept_key ~ '^[a-zA-Z0-9][a-zA-Z0-9_-]{1,79}$'),
    domain text NOT NULL
        CHECK (length(btrim(domain)) BETWEEN 1 AND 100),
    category_id text NULL,
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(metadata) = 'object'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_academy_concept_tenant_scope
        CHECK (
            (tenant_scope = 'platform' AND academy_id IS NULL)
            OR (tenant_scope = 'academy' AND academy_id IS NOT NULL)
        )
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_platform_key
    ON public.academy_learning_concepts(concept_key)
    WHERE tenant_scope = 'platform';

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_learning_concepts_academy_key
    ON public.academy_learning_concepts(academy_id, concept_key)
    WHERE tenant_scope = 'academy';

CREATE INDEX IF NOT EXISTS ix_academy_learning_concepts_domain_category
    ON public.academy_learning_concepts(tenant_scope, academy_id, domain, category_id, status);

CREATE TABLE IF NOT EXISTS public.academy_vocabulary_entries (
    id uuid PRIMARY KEY,
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    locale varchar(35) NOT NULL
        CHECK (length(locale) BETWEEN 2 AND 35),
    lemma text NOT NULL
        CHECK (length(btrim(lemma)) BETWEEN 1 AND 300),
    transliteration text NULL,
    ipa text NULL,
    part_of_speech text NULL,
    grammatical_features jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(grammatical_features) = 'object'),
    definitions jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(definitions) = 'object'),
    pronunciation_asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    variants jsonb NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(variants) = 'array'),
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft', 'review', 'approved', 'published', 'archived')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (concept_id, locale, lemma)
);

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_locale_lemma
    ON public.academy_vocabulary_entries(locale, lower(lemma));

CREATE INDEX IF NOT EXISTS ix_academy_vocabulary_entries_concept_locale
    ON public.academy_vocabulary_entries(concept_id, locale, status);

CREATE TABLE IF NOT EXISTS public.academy_concept_assets (
    concept_id uuid NOT NULL
        REFERENCES public.academy_learning_concepts(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    role text NOT NULL
        CHECK (role IN ('primary_image', 'alternate_image', 'diagram', 'audio_example', 'other')),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (concept_id, asset_id, role)
);

CREATE UNIQUE INDEX IF NOT EXISTS ux_academy_concept_single_primary_image
    ON public.academy_concept_assets(concept_id)
    WHERE role = 'primary_image';

CREATE TABLE IF NOT EXISTS public.academy_content_document_assets (
    id uuid PRIMARY KEY,
    content_document_id uuid NOT NULL
        REFERENCES public.academy_content_documents(id) ON DELETE CASCADE,
    asset_id uuid NOT NULL
        REFERENCES public.academy_content_assets(id) ON DELETE RESTRICT,
    block_id text NULL,
    role text NOT NULL
        CHECK (role IN (
            'inline_image', 'audio', 'video', 'attachment', 'worksheet',
            'workbook', 'solution', 'caption', 'transcript', 'other'
        )),
    order_index integer NOT NULL DEFAULT 0 CHECK (order_index >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (content_document_id, asset_id, role, block_id)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_document_assets_asset
    ON public.academy_content_document_assets(asset_id);

-- Imports from Telegram/iCloud/Drive or ZIP are staged and audited before any
-- asset becomes ready. Only provider/object identifiers are retained, never login tokens.
CREATE TABLE IF NOT EXISTS public.academy_content_import_batches (
    id uuid PRIMARY KEY,
    academy_id text NULL
        REFERENCES public.academies(id) ON DELETE CASCADE,
    source_provider text NOT NULL
        CHECK (source_provider IN (
            'mixed', 'telegram', 'icloud_drive', 'google_drive',
            'onedrive', 'dropbox', 'webdav', 'zip_import', 'direct_upload', 'other'
        )),
    label text NULL,
    status text NOT NULL DEFAULT 'staging'
        CHECK (status IN ('staging', 'validating', 'validated', 'approved', 'imported', 'failed', 'cancelled')),
    manifest jsonb NOT NULL
        CHECK (jsonb_typeof(manifest) = 'object'),
    validation_report jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(validation_report) = 'object'),
    imported_by uuid NULL
        REFERENCES public.academy_users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    validated_at timestamptz NULL,
    approved_at timestamptz NULL,
    imported_at timestamptz NULL
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_batches_scope_status
    ON public.academy_content_import_batches(academy_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.academy_content_import_items (
    id uuid PRIMARY KEY,
    batch_id uuid NOT NULL
        REFERENCES public.academy_content_import_batches(id) ON DELETE CASCADE,
    asset_id uuid NULL
        REFERENCES public.academy_content_assets(id) ON DELETE SET NULL,
    relative_path text NOT NULL
        CHECK (length(relative_path) BETWEEN 1 AND 1024
            AND relative_path !~ '(^/|(^|/)\.\.(/|$))'),
    original_file_name text NOT NULL
        CHECK (length(btrim(original_file_name)) BETWEEN 1 AND 255),
    detected_kind text NULL
        CHECK (detected_kind IS NULL OR detected_kind IN (
            'image', 'audio', 'video', 'pdf', 'document',
            'spreadsheet', 'archive', 'subtitle', 'transcript', 'other'
        )),
    mime_type text NULL,
    size_bytes bigint NULL CHECK (size_bytes IS NULL OR size_bytes > 0),
    sha256 varchar(64) NULL CHECK (sha256 IS NULL OR sha256 ~ '^[a-fA-F0-9]{64}$'),
    source_provider text NULL,
    source_object_id text NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'duplicate', 'invalid', 'quarantined', 'ready', 'rejected', 'imported')),
    error_code text NULL,
    error_details jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(error_details) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (batch_id, relative_path)
);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_batch_status
    ON public.academy_content_import_items(batch_id, status);

CREATE INDEX IF NOT EXISTS ix_academy_content_import_items_sha256
    ON public.academy_content_import_items(sha256)
    WHERE sha256 IS NOT NULL;

COMMIT;
