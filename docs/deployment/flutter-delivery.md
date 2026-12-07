# Flutter delivery builds

The repository contains one Flutter client at `frontend/academiyat_app`. The dedicated GitHub Actions workflow `.github/workflows/academiyat-build-verification.yml` validates the Flutter sources and builds:

- A release Flutter Web bundle.
- A native Windows desktop Release directory.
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
- `academiyat-windows-desktop`: complete native Windows application directory.
- `academiyat-android-qa`: debug APK intended for emulator/device QA only.
- `academiyat-dotnet-api-linux`: .NET API publish directory.
- `academiyat-runnable-release-bundle`: ZIP containing Flutter Web, native Windows desktop app, Android QA APK, published API, curriculum, PostgreSQL/Nginx Compose configuration, and Windows/PowerShell startup guidance. The workflow starts the bundled stack and checks API readiness and the web/certificate pages before uploading it.

When this workflow has been added to the repository's default branch and is manually dispatched, supply separate API origins:
- Web: use `http://localhost:8080` when opening the Web bundle on the same computer as the local Compose API, or your deployed HTTPS API origin.
- Android emulator: use `http://10.0.2.2:8080` to reach the host computer's port 8080, or your deployed HTTPS API origin. The certificate page defaults to `http://10.0.2.2:8081/certificate.html`.
- A physical Android device needs API and certificate-page hosts reachable over the network (normally the computer's LAN address for local QA, or deployed HTTPS origins). The release Compose file binds to loopback by default; temporarily change its port bindings to `8080:8080` and `8081:80`, allow them through the trusted LAN firewall, and set both Android workflow inputs to the computer's LAN IP. Restore loopback-only bindings after testing.

The Windows video player uses the `video_player_win` Windows Media Foundation backend. It depends on codecs installed on the PC and does not support HLS (`.m3u8`) in the current package version; use MP4/WebM for Windows course playback unless a separately validated HLS playback path is added. The package publisher is currently marked unverified on pub.dev, so keep this dependency under review and test it on the target Windows machines. The Windows executable must be distributed with its full Release directory, not by itself.

The Android artifact is not release-signed. The workflow enables cleartext HTTP only in the generated Android debug manifest so the emulator can reach the local Compose API; release variants retain Android's HTTPS-only default. A production Android release requires a private signing keystore and protected GitHub secrets; never commit a keystore or signing password.

## Operational limitations

The Web and Android clients require a reachable API. A CI artifact built with localhost defaults is a local QA bundle, not a public hosted service. A real public release requires a stable HTTPS API domain, configured CORS origins, production secrets, a managed PostgreSQL deployment, reviewed database migrations, backup/restore validation, and production payment-provider credentials.

No production database migrations or deployment are performed by this workflow.
