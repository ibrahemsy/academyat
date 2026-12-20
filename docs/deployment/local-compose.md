# Local deployment

## Requirements

- Docker Engine with the Docker Compose plugin
- Flutter SDK only if you also want to run/build the Flutter client locally

## Start the API and PostgreSQL

From the repository root:

```sh
cp .env.example .env
```

Edit `.env` and replace all `CHANGE_ME` values with unique random secrets. In particular, use a stable signing key with at least 32 bytes; do not use the example values in production.

The API receives the key as `Auth__SigningKey` from `ACADEMIYAT_SIGNING_KEY`. Generate it once with a cryptographically secure random generator and keep it in the deployment secret store (not in Git, an image, or a client build). For example:

```sh
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

The API rejects production startup when the signing key is missing or shorter than 32 UTF-8 bytes. Keep the same key across API restarts and replicas: changing it immediately invalidates existing JWT and private-media access tokens. Treat key rotation as a coordinated operation that intentionally signs users out, and restrict access to the secret to deployment operators.

### Email delivery

Email verification and password reset are implemented through the Resend HTTP API. To enable them, configure all of these values in `.env`:

- `RESEND_API_KEY`: a real Resend API key. It is blank by default, so delivery remains disabled until configured.
- `ACADEMIYAT_EMAIL_FROM`: a sender identity verified with Resend. It is blank by default.
- `ACADEMIYAT_EMAIL_VERIFICATION_URL`: the Flutter Web origin/path that opens the app with the `emailVerificationToken` query parameter.
- `ACADEMIYAT_PASSWORD_RESET_URL`: the Flutter Web origin/path that opens the app with the `token` query parameter.

The local `http://localhost:8081/` examples work only when the user opens the link in a browser on the same computer. For phones, other computers, or production, configure a reachable HTTPS URL. Without valid email settings, the API deliberately returns HTTP 503 for email delivery requests and does not leave an unusable token active.

### Manual checkout currencies

Set `PAYMENTS_ALLOWED_CURRENCY_1` and any additional `PAYMENTS_ALLOWED_CURRENCY_2` through `PAYMENTS_ALLOWED_CURRENCY_5` values to ISO 4217 codes your platform can actually collect. They are all blank by default; no currency is implicitly approved or enabled. The same allowlist controls manual course checkout, administrator-issued student wallet credits, and wallet-funded course purchases. Paid manual checkout returns HTTP 503 until at least one currency is configured. This allowlist enables the existing manual-evidence order flow; it does not connect a card processor or Google Play Billing.

Then run:

```sh
docker compose up --build -d
docker compose logs -f api
```

The API listens on `http://localhost:8080`; PostgreSQL is private to the Compose network. The first API start creates the operational schema and the bootstrap SuperAdmin account from the environment variables. The bootstrap account is not reset if it already exists.

Convert the legacy curriculum before launching the API if the split course/level files are not present:

```sh
python tools/content/import_legacy_curriculum.py
python tools/content/validate_curriculum.py --expected-programming-courses 68 --expected-programming-levels 340
```

The `content` directory is mounted into the API container so the authoring API can update course and level JSON files. The `private-media` directory stores uploaded MP4/WebM/PDF files outside the web root. Back up both directories alongside PostgreSQL.

## Run Flutter Web locally

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --web-port 8081 --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

For a production Flutter build, configure the API URL at build time and add the final web origin to `ACADEMIYAT_WEB_ORIGIN` (or the API's `Cors:AllowedOrigins` configuration).

## Important deployment limits

This Compose stack is a single-host starter deployment, not a globally scaled production topology. Curriculum authoring currently uses process-local file locks and a mounted filesystem; do not run multiple API writers against the same content volume. For multi-instance production, move JSON documents to a versioned shared object store or transactional content database and use distributed concurrency control.

Private video/PDF upload and authenticated streaming are implemented for this single-host Compose deployment. Files are stored under the mounted `private-media` directory outside the web root, and must be backed up separately from PostgreSQL. Uploads currently accept MP4/WebM video (up to 2 GiB) and PDF (up to 50 MiB), verify file signatures and SHA-256, and use short-lived access tokens plus HTTP Range streaming.

The API rotates refresh tokens and revokes refresh sessions on logout. Email delivery is available after configuring Resend as described above. Manual course checkout with evidence and administrator review is implemented after the currency allowlist is configured. However, direct card-provider processing, Google Play Billing, and automatic Google Meet conference provisioning are not integrated: the current live-session endpoint stores a meeting link for learners; it does not create a conference through Google's API.

Before multi-region production, replace local disk with private object storage and CDN origin protection, add malware scanning/transcoding/watermarking, and test expiry, revocation, backup and restore. Add production monitoring, load testing, and operational backup/restore drills before public scale. No web platform can prevent screen capture or external recording completely.

## Student certificate page

The Flutter student dashboard opens the verified certificate page in the system browser.
The CI Web artifact includes the root `certificate.html` copied to its web root; deploy that artifact as-is to publish the page. For Android and production Web builds, the page must be reachable on a static web host. By default, the app
looks for `/certificate.html` under `ACADEMIYAT_API_URL`. If the static page is hosted
separately, set `ACADEMIYAT_CERTIFICATE_PAGE_URL` at Flutter build time:

```sh
flutter build web \
  --dart-define=ACADEMIYAT_API_URL=https://api.example.com \
  --dart-define=ACADEMIYAT_CERTIFICATE_PAGE_URL=https://learn.example.com/certificate.html
```

The app passes the API base URL and certificate number as URL query parameters.
The page still verifies the certificate against the public API endpoint before showing
the print action. Configure API CORS to allow the static page's origin when they differ.

## Run the Flutter clients against the local API

Start the Compose API and PostgreSQL first, then from `frontend/academiyat_app` run the matching command:

### Windows desktop

```sh
flutter create --platforms=windows --project-name academiyat_app --org com.academiyat .
flutter pub get
flutter run -d windows --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

### Web

```sh
flutter run -d chrome --web-port 8081 --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

### Android emulator

Generate the Android platform files and apply the debug-only cleartext networking configuration before building:

```sh
flutter create --platforms=android --project-name academiyat_app --org com.academiyat .
python ../../tools/mobile/configure_android_debug_manifest.py
flutter run -d android --dart-define=ACADEMIYAT_API_URL=http://10.0.2.2:8080
```

The `10.0.2.2` address is for the standard Android emulator. For a physical Android device connected over USB, use `adb reverse tcp:8080 tcp:8080` and set the API URL to `http://127.0.0.1:8080`; for Wi-Fi testing, use the computer's reachable LAN address and permit the API port on the computer's firewall.

### iOS Simulator

On macOS with Xcode installed, generate the iOS runner and use the local API origin:

```sh
flutter create --platforms=ios --project-name academiyat_app --org com.academiyat .
flutter run -d ios --dart-define=ACADEMIYAT_API_URL=http://127.0.0.1:8080
```

A simulator build is not a signed iPhone distribution package. Installing on physical iPhones or publishing to the App Store requires the application's Apple signing identity, provisioning profile, and the relevant Apple developer account setup.

### Local CI artifacts

The CI pipeline also uploads local-profile client artifacts for Web, Windows and the iOS Simulator, plus an Android emulator QA APK. These are development/testing builds configured for a local API, not production releases. The Android emulator APK expects the API at `10.0.2.2:8080`; Windows and Web expect `localhost:8080`. The iOS Simulator package expects `127.0.0.1:8080`. A real-device build must be configured with an API origin reachable from that device.
