# Repository baseline audit — 2026-12-04

## Scope
Read-only inspection of the `main` branch before starting the multi-platform and multi-institution work. No production code or existing data was changed during this audit.

## Confirmed repository state
- Repository: `ibrahemsy/academyat` (private).
- Default branch: `main`.
- The connected GitHub identity currently reports admin, maintain, and push permissions.
- The repository tree contains standalone HTML pages for the academy, student account, administration, lessons, exams, certificates, analytics, and content tools.
- `pubspec.yaml` declares a Flutter package named `turkishly`, but the inspected Git tree does not contain a `lib/` directory or Flutter application entry point.
- Android/Gradle configuration files exist at repository root, but the tree does not contain a conventional `android/` project directory.
- No `ios/`, `windows/`, `macos/`, or `linux/` platform directories were found.
- The main learning experience in `index.html` is a standalone HTML/JavaScript page. Its footer describes local-device progress storage.
- Other pages use Supabase JS and the shared `supabase-config.js` browser configuration.
- Firebase Hosting and Firestore configuration/rules files remain in the repository.
- No database migration directory or SQL schema was found in the inspected tree.

## Consequences
1. The repository cannot yet be described as a buildable Flutter app for Android, iOS, web, Windows, macOS, and Linux.
2. The current HTML pages are useful existing product assets and must be inventoried and migrated deliberately; replacing them with an empty Flutter shell would lose working functionality.
3. The current tree does not prove that tenant data is isolated. A separate database per institution requires explicit provisioning, credential isolation, authorization, backup, and lifecycle workflows.
4. The existing Firebase files must be reviewed before removal. Do not remove them until all deployment and runtime references have been migrated and verified.
5. Supabase publishable keys may be used in clients; service-role/secret keys must never be committed or embedded in web, mobile, or desktop binaries.

## Next engineering sequence
1. Inventory the HTML pages, JavaScript modules, Supabase tables, RLS policies, and existing content.
2. Define the central identity and tenant-routing model before provisioning institution databases.
3. Create a Flutter application structure and migrate one vertical slice at a time, preserving the current learning, account, exam, and administration workflows.
4. Add and verify platform targets: Android, iOS, web, Windows, macOS, and Linux.
5. Add automated analysis and build checks for every supported target.
6. Test tenant isolation, account switching, offline behavior, synchronization, backup/restore, and tenant export before production rollout.

## Safety boundary
This audit does not claim that any platform build, database migration, tenant isolation, or deployment has already been completed.
