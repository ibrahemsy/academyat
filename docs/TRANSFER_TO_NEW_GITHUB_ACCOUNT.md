# MY ACADEMY — GitHub transfer and build handover

**Repository:** https://github.com/ibrahemsy/academyat  
**Reviewed development branch:** `test/flutter-institution-role-access-matrix`  
**Flutter package:** `frontend/academiyat_app`  
**API:** `backend/Academiyat.Api` (.NET 10)  
**Database:** PostgreSQL; schema migrations are under `backend/Academiyat.Api/Migrations`.

> This document prepares a source handover. It does not certify that the application builds, that all workflows are complete, or that the project is production-ready.

## 1. Important repository layout

| Purpose | Path |
|---|---|
| Flutter production app | `frontend/academiyat_app/` |
| Flutter app entry point | `frontend/academiyat_app/lib/main.dart` |
| Standalone synthetic-data preview | `frontend/academiyat_app/lib/main_demo.dart` |
| Flutter tests | `frontend/academiyat_app/test/` |
| ASP.NET Core API | `backend/Academiyat.Api/` |
| API tests | `backend/Academiyat.Api.Tests/` |
| PostgreSQL migrations | `backend/Academiyat.Api/Migrations/` |
| Curriculum JSON | `content/` |
| Learning AI service | `services/learning-ai/` |
| CI workflows | `.github/workflows/` |
| Windows/local verification | `tools/ci/verify-local.ps1` |
| Screen inventory | `docs/UI_PHASE_SCREEN_INVENTORY.md` |
| Continuity log | `PROJECT_CONTINUITY.md` |
| Progress log | `docs/PROJECT_PROGRESS.md` |

**Do not run Flutter commands from the repository root.** The root `pubspec.yaml` belongs to a separate package named `turkishly`; the MY ACADEMY Flutter package is `frontend/academiyat_app`.

## 2. Transfer to a different GitHub account

### Option A — preserve Git history and branches (recommended)

Create a new **empty** repository in the destination GitHub account. Do not initialize it with a README, license, or .gitignore. From a computer with Git installed:

```powershell
git clone --bare https://github.com/ibrahemsy/academyat.git
cd academiyat.git
git push --mirror https://github.com/NEW-OWNER/NEW-REPOSITORY.git
cd ..
```

Replace `NEW-OWNER/NEW-REPOSITORY` with the destination. This mirrors Git refs/branches/tags; it does **not** migrate GitHub Issues, Pull Requests, Actions secrets/variables, environments, releases, Pages settings, branch protection, discussions, or repository permissions. Review destination repository settings separately.

To work specifically on the reviewed development branch after the mirror:

```powershell
git clone --branch test/flutter-institution-role-access-matrix https://github.com/NEW-OWNER/NEW-REPOSITORY.git
cd NEW-REPOSITORY
```

### Option B — push only the development branch

For a new empty destination repository:

```powershell
git clone https://github.com/ibrahemsy/academyat.git
cd academyat
git switch test/flutter-institution-role-access-matrix
git remote rename origin upstream
git remote add origin https://github.com/NEW-OWNER/NEW-REPOSITORY.git
git push -u origin test/flutter-institution-role-access-matrix
git push origin --tags
```

This sends the selected branch and tags, not all other branches. If the destination already contains commits, stop and reconcile histories before pushing; do not force-push blindly.

## 3. What does and does not transfer automatically

**Included in Git source history:** source files, tests, SQL migrations, curriculum JSON, documentation, scripts and workflow YAML files committed to the selected branch.

**Must be recreated or supplied separately:**
- GitHub Actions repository variables, secrets, environments, permissions, and branch protections.
- Production API URL as the Actions variable `ACADEMIYAT_API_URL` (must be the real HTTPS API origin for release builds).
- Deployment secrets such as database password, JWT signing key, bootstrap admin credentials, and optional AI service token. Generate new values for the destination environment; never copy secrets into Git.
- Production PostgreSQL instance and its backup/restore plan.
- Private media directory/object storage and its data. Media files are not safely transferred just because source code is mirrored.
- Email, payment, domain, TLS, storage, and external-provider accounts when those integrations are implemented/configured.
- Any GitHub-hosted artifacts from past workflow runs. Rebuild them in the destination.

Never commit `.env`, signing keys, passwords, certificates, Android keystores, or provider tokens. The repository's `.env.example` is a template only; replace every `CHANGE_ME` value in a private local `.env`.

## 4. Build requirements and platform scaffolding

The Flutter app is under `frontend/academiyat_app`. At the reviewed tree snapshot:
- Web scaffold is committed.
- Windows, Android, and iOS platform directories are not committed in this package.
- CI/build scripts generate Windows and Android scaffolding with `flutter create`; iOS scaffolding is generated on macOS.
- Build output folders such as `build/` and `dist/` are generated and should not be copied as source.

Windows requirements: Flutter stable/Dart SDK, Visual Studio 2022 with **Desktop development with C++**, and Windows 10/11 SDK.

Android requirements: Flutter stable, Android SDK, accepted Android licenses, and a signing configuration for a distributable store release.

iOS requirements: macOS with Xcode; App Store distribution additionally requires Apple signing/provisioning.

## 5. Build commands

### Production Flutter Web

```powershell
Set-Location frontend/academiyat_app
flutter pub get
flutter test
flutter analyze
flutter build web --release --dart-define=ACADEMIYAT_API_URL=https://YOUR-REAL-API-HOST
```

### Production Windows x64

From the repository root, after installing the Windows toolchain and configuring a real HTTPS API URL:

```powershell
$env:ACADEMIYAT_API_URL = "https://YOUR-REAL-API-HOST"
.	oolscierify-local.ps1
```

The verification script also runs curriculum validation, .NET build/tests, Flutter tests/analyze, and Learning AI tests. PostgreSQL integration tests require `ACADEMIYAT_TEST_CONNECTION_STRING` pointing to a disposable test database. If no real HTTPS API URL or test database is configured, the report records skipped checks and returns an incomplete status; do not interpret that as a full release pass.

### Standalone demo (synthetic data, no real accounts/API)

The separate demo is not the production multi-user application. From `frontend/academiyat_app`, the repository has PowerShell builders:

```powershell
Set-Location frontend/academiyat_app
Set-ExecutionPolicy -Scope Process Bypass
.	oolsuild_my_academy_demo_windows.ps1
.	oolsuild_my_academy_demo_android.ps1
```

They generate the relevant platform scaffolding, run Flutter tests and analysis, then build the demo. Windows output is zipped under `dist/`; Android output is an APK under `dist/`. These scripts have not been verified by a successful build in this handover.

## 6. Backend and local services

A local single-host development stack is defined in `docker-compose.yml`. Start from the repository root:

```powershell
Copy-Item .env.example .env
# Edit .env privately: replace all CHANGE_ME values with unique random secrets.
python tools/content/import_legacy_curriculum.py
python tools/content/validate_curriculum.py --expected-programming-courses 68 --expected-programming-levels 340
docker compose up --build -d
docker compose logs -f api
```

The API is exposed locally on port 8080. The database is private to the Compose network. Back up PostgreSQL, `content/`, and `private-media/` separately. This Compose setup is a single-host starter deployment, not a globally scaled production architecture.

## 7. Current known gaps — do not present as completed

- Full screen-by-screen and role-by-role production integration audit remains to be completed.
- Institution finance ledger/invoices/settlement/reconciliation are not implemented as an institution-scoped workflow; role `institution_finance` alone is not proof of a finance workspace.
- Forgot-password and email-verification delivery flows are not complete.
- Production payment processing/commissions, real Google Meet OAuth provisioning, shared object storage/CDN, malware scanning/transcoding, PDF in-app watermarking, backups/restore drills, accessibility and load tests remain outstanding.
- The standalone preview uses synthetic in-memory data and does not test real API authorization.
- No successful full build/test run has been established in this handover. GitHub Actions previously failed before runner steps due an account billing/spending restriction. Run the local verification script on a properly provisioned Windows machine or restore CI runner availability before claiming a passing release.

## 8. Release gate

Do not tag or announce a production release until all are true:
1. A clean clone on the destination account restores dependencies successfully.
2. Flutter tests and analysis pass for the complete Flutter package.
3. .NET API build and tests pass.
4. PostgreSQL migrations apply to a fresh disposable database and integration/security tests pass.
5. Web and Windows production builds succeed against the real HTTPS API.
6. Role/tenant authorization checks pass for every supported role, including cross-institution denial cases.
7. Secrets, backups, media storage, TLS, monitoring and recovery procedures are configured.
8. The release is smoke-tested on actual target devices.



## 9. Audited source inventory snapshot

At the source-tree review on 2026-12-18, the Flutter package contained **43 Dart screen source files** and **60 Dart test files**. These are counts of authored files, not a claim that every role workflow is complete or that tests pass. Web scaffolding is committed; Windows, Android and iOS scaffolding is generated by Flutter during the corresponding build workflows. The repository root also contains older standalone HTML/Firebase/Supabase-related assets; these are not the current Flutter/.NET runtime entry point and should be separately reviewed before hosting or removal.
