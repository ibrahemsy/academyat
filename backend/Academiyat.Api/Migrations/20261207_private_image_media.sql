-- Extend private media assets to support verified image files.
BEGIN;

ALTER TABLE academy_media_assets
    DROP CONSTRAINT IF EXISTS academy_media_assets_kind_check;

ALTER TABLE academy_media_assets
    ADD CONSTRAINT academy_media_assets_kind_check
    CHECK (kind IN ('video', 'pdf', 'image'));

COMMIT;
