-- Keep the educator moderation queue efficient as the marketplace grows.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_educator_profiles_review_queue
    ON educator_profiles(updated_at, user_id)
    WHERE status = 'submitted';

COMMIT;
