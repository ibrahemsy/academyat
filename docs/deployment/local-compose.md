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

The `content` directory is mounted into the API container so the authoring API can update course and level JSON files. Back it up alongside PostgreSQL.

## Run Flutter Web locally

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

For a production Flutter build, configure the API URL at build time and add the final web origin to `ACADEMIYAT_WEB_ORIGIN` (or the API's `Cors:AllowedOrigins` configuration).

## Important deployment limits

This Compose stack is a single-host starter deployment, not a globally scaled production topology. Curriculum authoring currently uses process-local file locks and a mounted filesystem; do not run multiple API writers against the same content volume. For multi-instance production, move JSON documents to a versioned shared object store or transactional content database and use distributed concurrency control.

Media upload/streaming storage, Google Meet provisioning, email verification delivery, refresh-token rotation, payment processing, backups/restore drills, monitoring and load testing still require implementation and operational setup. Private video/PDF delivery must use authenticated short-lived access; no web platform can prevent screen capture or external recording completely.
