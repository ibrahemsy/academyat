# Runtime dependency and offline-operation policy

This document defines the release acceptance rule for the Academiyat client.

## Meaning of Built-in

- Flutter packages declared in `pubspec.yaml` are build-time dependencies. Flutter compiles Dart code and packages native plugin binaries/assets into the application during the build.
- A released client must not download executable libraries, plugins, scripts, or package archives after installation.
- Do not add runtime plugin installers, remote Dart loading, CDN-hosted JavaScript dependencies, or code paths that fetch and execute binaries.
- Keep dependency versions pinned through the committed lockfile and review dependency updates before release.
- Native platform components required by a Flutter plugin must be included in the generated APK/AAB or desktop package.

## Local services are not runtime libraries

The client currently calls the configured Academiyat HTTP API for authentication, catalogue, learning progress, and content operations. This is an application service, not a dynamically loaded library. For a local deployment, the API and PostgreSQL run on the user's own machine/network through the supplied Compose stack. Media playback may stream content from that local API.

Consequently, "no external libraries at runtime" does not by itself mean "the whole platform works with no local server" or "all course videos are embedded in the APK". Those are separate offline-product requirements and need explicit local data synchronization, local authentication/storage, and media download/cache workflows.

## Release acceptance checks

1. Build the Flutter client for each target platform from the committed lockfile.
2. Inspect the produced package to confirm native plugin binaries/assets are packaged with it.
3. Verify the installed application makes no requests to package registries or code/CDN hosts to obtain executable dependencies.
4. Verify all API endpoints point to the configured Academiyat deployment; local builds must use the documented localhost/emulator bridge.
5. Keep release API traffic on HTTPS outside loopback development environments.
6. Run dependency vulnerability review and the platform-specific security checks before publishing.

## Current project boundary

The current repository has a Flutter client, a .NET API, PostgreSQL, JSON curriculum documents, and an optional Python learning-intelligence service. The optional AI service is not required for core catalogue and learning flows and must remain disabled unless deliberately configured. The current architecture is locally deployable, but it is not yet a fully offline standalone client: the API and operational database are required for authenticated, multi-user operation.
