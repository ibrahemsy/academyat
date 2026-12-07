# Flutter delivery builds

The repository contains one Flutter client at `frontend/academiyat_app`. The dedicated GitHub Actions workflow `.github/workflows/academiyat-build-verification.yml` validates the Flutter sources and builds:

- A release Flutter Web bundle.
- A debug Android APK for QA (not a production-signed APK).
- The .NET 10 API publish output.

## Build locally

Start PostgreSQL and the API from the repository root:

```sh
cp .env.example .env
# Replace every CHANGE_ME value with a unique secret.
docker compose up --build -d
```

Run the Flutter Web client in another terminal:

```sh
cd frontend/academiyat_app
flutter pub get
flutter run -d chrome --web-port 8081 --dart-define=ACADEMIYAT_API_URL=http://localhost:8080
```

The default Compose CORS origin is `http://localhost:8081`. If the Web client is served from another origin, update `ACADEMIYAT_WEB_ORIGIN` in `.env` and recreate the API container.

## CI artifacts

A successful run publishes artifacts named:

- `academiyat-flutter-web`: static Web files. Serve the directory with a static HTTP server or hosting provider.
- `academiyat-android-qa`: debug APK intended for emulator/device QA only.
- `academiyat-dotnet-api-linux`: .NET API publish directory.

For a manually dispatched build, supply separate API origins:
- Web: use `http://localhost:8080` when opening the Web bundle on the same computer as the local Compose API, or your deployed HTTPS API origin.
- Android emulator: use `http://10.0.2.2:8080` to reach the host computer's port 8080, or your deployed HTTPS API origin.
- A physical Android device needs an API host reachable over the network (normally the computer's LAN address for local QA, or a deployed HTTPS origin).

The Android artifact is not release-signed. A production Android release requires a private signing keystore and protected GitHub secrets; never commit a keystore or signing password.

## Operational limitations

The Web and Android clients require a reachable API. A CI artifact built with localhost defaults is a local QA bundle, not a public hosted service. A real public release requires a stable HTTPS API domain, configured CORS origins, production secrets, a managed PostgreSQL deployment, reviewed database migrations, backup/restore validation, and production payment-provider credentials.

No production database migrations or deployment are performed by this workflow.
