# Content authoring, assessments and media workflows

## Editable content
Every course, level, unit, lesson, activity, question and assessment has a stable ID, status, revision number, created/updated metadata and source provenance. Draft edits never overwrite a published revision. Publishing creates an immutable revision; rollback creates a new revision based on an earlier one.

## Lesson insertion
Trainer chooses a target lesson and one of: before or after. API accepts `anchorLessonId`, `placement` and the new lesson payload. The server checks unit/course permissions and atomically assigns order keys. It rejects anchors from other units and handles concurrent reorder operations using optimistic concurrency/version checks.

## Assessment editing
Question types: single choice, multiple choice, true/false, short answer, essay, matching, ordering, audio response and file submission. Store scoring rules, answer key, explanation, locale, points, rubric and accessibility metadata. Randomized exams pin an immutable exam version and record the question set presented to each attempt. Editing an exam does not rewrite existing attempts.

## Video by level and lesson
A level and a lesson can each reference multiple media assets: overview, lecture, demonstration, recap, caption track and transcript. Upload flow: create authorized upload session -> direct resumable upload to private object storage -> scan -> transcode -> generate HLS/DASH renditions and thumbnails -> publish asset metadata. JSON contains asset IDs and playback policy, not raw file bytes.

## Google Meet
For an online course or level session, instructor schedules a live session and the backend uses an authorized Google OAuth integration to create a Calendar event with Google Meet conference data. Save event ID, join URL, start/end, timezone, organizer and visibility policy. Only enrolled learners and assigned instructors can retrieve the join URL. A Google Meet link is not treated as a video upload and attendance is not assumed unless supported by an authorized integration.

## Private lesson images
Course, level, unit and lesson image resources accept JPEG, PNG and WebP uploads. The API validates the file signature as well as the declared content type, stores the original bytes outside the web root, records a checksum, and attaches only the asset ID to the versioned content document. Learners obtain a short-lived, permission-checked stream URL; the Flutter client renders lesson image blocks inline and opens attached image resources in an interactive viewer. Image uploads are limited to 20 MiB.

## PDF placement
A PDF asset can be attached to a course, level, unit, lesson, activity, assignment or resource library entry. Instructor selects the exact destination and role-based visibility. Metadata includes title, description, language, page count, checksum, source/license, accessibility status and revision. Upload is scanned and processed before publication.

## Anti-copy limitations
Disable visible download actions, use private storage and short-lived signed streams, apply dynamic user watermarking and audit access. This deters casual sharing but cannot guarantee that users cannot copy content: screenshots, screen recording, external cameras and browser extraction may remain possible. DRM may be added for supported video platforms/devices after vendor and cost review.

## Permissions
- Platform super-admin: create global academies/courses, assign institution owners, approve/publish global content and manage platform policy.
- Institution admin: manage local courses, trainers, students and institution settings.
- Trainer: edit assigned course/level/unit/lesson content, assessments and media; insert lessons before/after.
- Student: read entitled published content, submit attempts and access authorized sessions.
- All privileged changes require server-side authorization and audit logging.
