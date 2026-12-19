# JSON content contract

## File layout
- `content/catalog/courses.json`: lightweight catalogue index.
- `content/catalog/imported/<source>/<course-id>.json`: course documents.
- `content/schemas/course.schema.json`: JSON Schema validation contract.
- `content/media/manifests/<course-id>.json`: asset references and checksums.
- `content/exports/<tenant-id>/<timestamp>/manifest.json`: generated tenant exports; never commit student secrets or private personal data.

## Rules
- Stable IDs are opaque strings; do not derive them from titles.
- Localized fields use language-tagged values.
- JSON contains metadata and learning text; binary PDFs/videos live in private object storage and are referenced by stable asset IDs.
- Every imported item records repository, branch, commit, path, source hash and rights status.
- Unknown fields should be preserved by import/export tools where safe.
- Use schemaVersion and explicit migration scripts for breaking format changes.
- Validate JSON syntax, schema, duplicate IDs, broken references, answer-key ranges, missing translations, orphan media references and ordering collisions before import.
- JSON is an interchange and version-control format, not a replacement for transactional databases, concurrency control, authorization or query indexes.
