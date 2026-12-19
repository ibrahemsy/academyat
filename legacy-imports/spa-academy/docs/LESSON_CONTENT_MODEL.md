# Structured lesson content contract

The Flutter domain layer now includes `LessonContentRecord` and `LessonContentBlock` in `lib/core/content/lesson_content_record.dart`.

## Supported block types

- Explanation, key point, example, and vocabulary text blocks.
- Audio and video blocks that refer to private object paths, not public URLs.
- Language tags (BCP 47), learning objectives, curriculum IDs, and source-import linkage.

## Review and publishing lifecycle

`draft → awaitingReview → approved → published`

A reviewer identity is mandatory for approval. Rejected content requires a reviewer and a reason, and cannot be published. A content record must contain learning objectives and at least one valid block.

## Security boundary

This is a client-side data contract and unit-tested state machine, not a CMS or a publishing backend. Firebase services must independently enforce staff roles, immutable audit history, content ownership, source rights, media access, and publication transitions. Generated or imported material remains a draft until human review. The model does not call Gemini, upload media, or make content publicly available.
