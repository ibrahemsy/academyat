BEGIN;

ALTER TABLE creator_payout_requests
    ADD COLUMN IF NOT EXISTS review_note text,
    ADD COLUMN IF NOT EXISTS reviewed_at timestamptz;

ALTER TABLE creator_payout_requests
    ADD CONSTRAINT ck_creator_payout_review_note_length
    CHECK (review_note IS NULL OR length(review_note) <= 1000);

COMMIT;
