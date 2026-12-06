# Flutter client

The Flutter application is in `academiyat_app/`. It provides Arabic RTL navigation for basic, secondary, university and professional education.

## Implemented

- Loads a lightweight catalogue first, then only the selected course JSON and level JSON.
- Email/password login and academy student signup; access tokens use platform secure storage.
- Displays academy-scoped memberships and staff workspaces.
- SuperAdmin console: create academies, accounts, courses and levels; browse private and draft curriculum.
- Academy admin workspace: browse its own curriculum, create courses, assign instructors, add members and approve pending student memberships.
- Instructor workspace: only assigned courses are visible; lessons and assessments are editable using versioned JSON documents.
- Course and level editors support publication status and review metadata.
- Lesson editor supports full lesson JSON, including content blocks and media references.
- Add lesson before an existing lesson, after it, or at the end of a unit.
- Assessment editor supports question and answer-key editing; student assessment UI supports course-level and level-level single-choice, multiple-choice and short-answer questions.
- Students can enrol in published courses, mark lessons complete and submit assessments for server-side grading.
- Upload MP4/WebM videos and PDF resources at course, level, unit and lesson scope; videos play through a two-hour short-lived protected stream URL and PDF files open in an external viewer.
- Loading, connection-error and retry states.
- Instructor upload controls for MP4/WebM and PDF at course, level, unit and lesson scope.
- Students open authorized course files; videos play inside the app with a visible Academiyat watermark, while PDFs open through the device/browser handler.
- Student learning dashboard accepts a learning goal and optional interests, then displays ranked public-course suggestions from the protected .NET-to-Python recommendation flow. The feature remains disabled by default and requires published, public, approved catalogue entries.
- Independent creator marketplace: public educator/course catalogues, creator workspace course authoring, market-specific course prices, and a learner page for enrolled creator courses.
- Creator YouTube playlist submissions remain private until an administrator explicitly approves them; publishing marks the playlist verified, and the public playlist endpoint independently requires both published and verified states. This is manual content review, not OAuth-based proof of channel ownership.
- Creator playlist owners can import up to 50 public video entries per request from the YouTube Data API using the server-only `Google__YouTube__ApiKey` configuration; the API key is sent in a request header, never stored in the app or database. Before import, the API resolves the playlist's owner channel and requires an exact match with one of the creator's manually verified YouTube channels. This confirms playlist-to-channel association, not the creator's identity; private/unavailable videos are omitted. Imports are limited to 12 requests per authenticated creator per hour to protect the provider quota. The Flutter creator workspace explains this requirement and translates the channel-verification, playlist-ownership, provider-configuration, and database-unavailable errors into actionable Arabic messages.
- Creator marketplace course pages can look up authoritative prices by country/currency and open sandbox checkout after login; paid lesson levels require an active server-side enrollment.
- Sandbox checkout does not collect real money or automatically issue a signed capture webhook; enrollment is granted only after a valid signed webhook is processed by the API.

## Run Web

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --web-port 8081 --dart-define=ACADEMIYAT_API_URL=http://localhost:8080 --dart-define=ACADEMIYAT_PAYMENT_RETURN_URL=https://YOUR_APP_HOST/
```

For `dotnet run` outside Docker, use the API URL printed by ASP.NET Core (typically `http://localhost:5000` or `https://localhost:7000`). Public signup remains disabled unless `Auth__AllowPublicRegistration=true` is configured on the API.

## Generate Android project files

The Android Gradle scaffold is generated reproducibly (it is not hand-maintained in this branch yet):

```sh
bash tools/flutter/prepare_android.sh
cd frontend/academiyat_app
flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://YOUR_API_HOST --dart-define=ACADEMIYAT_PAYMENT_RETURN_URL=https://YOUR_APP_HOST/
```

CI also generates the Android scaffold and publishes a debug QA APK when a GitHub Actions runner is available. The QA APK is for installation/testing, not Play Store publication; a release signing key and Play Console checks are still required.

No Supabase client dependency is included. The Flutter app never connects directly to tenant databases or privileged storage. Private PDF access currently opens the signed stream URL in the system/browser handler; it is not a hardened in-app PDF viewer, and users with access may still save or capture displayed content.

## Not implemented yet

Shared object storage/CDN migration, malware scanning/transcoding, PDF in-app viewer and watermarking, Google Meet OAuth and session provisioning, password reset and email verification UI, refresh-token rotation, offline sync, live payment-provider integration, automatic sandbox webhook simulation, accessibility review and production performance testing.

The Flutter application and API have not yet completed a successful automated build in GitHub Actions. Do not treat the client as production-ready until Flutter analyze/build and device tests have passed.
