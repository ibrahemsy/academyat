BEGIN;

-- Creator-authored learning content is accessed through the authenticated API.
-- Keep direct client access blocked; the API remains the authorization boundary.
ALTER TABLE creator_courses ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_course_levels ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_course_prices ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_playlists ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_playlist_items ENABLE ROW LEVEL SECURITY;

COMMIT;
