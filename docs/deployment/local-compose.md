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

Before multi-region production, replace local disk with private object storage and CDN origin protection, add malware scanning/transcoding/watermarking, and test expiry, revocation, backup and restore. Google Meet provisioning, email verification delivery, refresh-token rotation, payment processing, monitoring and load testing still require implementation and operational setup. No web platform can prevent screen capture or external recording completely.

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
