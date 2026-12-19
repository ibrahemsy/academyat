# Supabase retirement and data export plan

## Current connection finding
The connected Supabase account currently lists only project `cqqibuobtfgoxavskrjp`. The Academy project previously identified in project notes is `dgeohwxzleznygmfjfdq`; it is not present in the connected account response. The available project must not be assumed to contain Academy data, and must not be exported as a substitute.

## Required before extraction
1. Reconnect the Supabase account that owns the Academy project, or grant access to the correct project through the supported connection flow.
2. Verify project reference, project name, region and ownership with the user.
3. Read-only inventory: schemas, tables, columns, views, functions, triggers, migrations, RLS policies, Storage buckets and object inventory.
4. Identify curriculum records separately from student profiles, enrollment, grades, payment, audit and authentication data.
5. Export tables in bounded, paginated JSONL/JSON snapshots with stable primary keys and foreign-key references. Export object storage files separately with checksums and a manifest.
6. Preserve timestamps, locale, status, relationships, source provenance and IDs where safe.
7. Validate row counts, references, object checksums and sample records before import to the new backend/database.
8. Encrypt migration archives at rest and in transit; keep them outside Git. Never export passwords, password hashes, OAuth tokens, API keys, service-role secrets or signing keys.
9. Migrate account identity only through a supported identity migration/reset process. Do not copy password hashes into curriculum JSON.
10. Keep the old Supabase project intact and read-only until the replacement has passed acceptance tests and a rollback window has elapsed. Decommission only after explicit approval.

## JSON content exports
Only reusable educational content belongs in version-controlled JSON: academy/course taxonomy, levels, units, lessons, assessments, approved media metadata and rights/provenance. Large PDFs and videos remain binary objects in private storage; JSON contains their asset IDs, hashes and access metadata.

Student personal data and operational records are exported as protected migration packages and imported into the replacement operational database. They must not be committed to this Git repository.

## Acceptance checks
- Inventory totals match exported totals.
- No broken foreign keys or dangling media references.
- JSON files validate against the repository schemas.
- Object checksums match after transfer.
- Access policies and tenant boundaries are tested in the new backend.
- Student attempts retain the exact assessment version they used.
- Old service is not disabled until the new service is verified.
