-- Creator-owned YouTube playlist collections and ordered lesson references.
-- Manual linking only: no video downloading, re-hosting, or ownership claims.
BEGIN;

CREATE TABLE IF NOT EXISTS creator_playlists (
    id uuid PRIMARY KEY,
    creator_workspace_id uuid NOT NULL
        REFERENCES creator_workspaces(id) ON DELETE CASCADE,
    title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 200),
    description text NOT NULL DEFAULT '' CHECK (length(description) <= 4000),
    source_provider text NOT NULL DEFAULT 'youtube'
        CHECK (source_provider = 'youtube'),
    source_playlist_id text NOT NULL CHECK (length(source_playlist_id) BETWEEN 1 AND 128),
    source_url text NOT NULL,
    status text NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft','submitted','published','suspended')),
    verification_status text NOT NULL DEFAULT 'unverified'
        CHECK (verification_status IN ('unverified','verified','rejected')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (creator_workspace_id, source_provider, source_playlist_id)
);

CREATE INDEX IF NOT EXISTS ix_creator_playlists_workspace_status
    ON creator_playlists(creator_workspace_id, status, updated_at DESC);

CREATE TABLE IF NOT EXISTS creator_playlist_items (
    id uuid PRIMARY KEY,
    playlist_id uuid NOT NULL
        REFERENCES creator_playlists(id) ON DELETE CASCADE,
    external_video_id varchar(11) NOT NULL
        CHECK (external_video_id ~ '^[A-Za-z0-9_-]{11}$'),
    canonical_url text NOT NULL,
    title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 200),
    description text NOT NULL DEFAULT '' CHECK (length(description) <= 4000),
    position integer NOT NULL CHECK (position >= 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (playlist_id, external_video_id),
    CONSTRAINT uq_creator_playlist_item_position
        UNIQUE (playlist_id, position) DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX IF NOT EXISTS ix_creator_playlist_items_order
    ON creator_playlist_items(playlist_id, position);

COMMIT;
