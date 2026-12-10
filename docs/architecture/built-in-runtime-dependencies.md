# Runtime dependency and built-in delivery policy

## Requirement

The Academiyat client and core API must not download, dynamically install, or load third-party code from a remote CDN or package registry while serving normal user requests or starting the production application.

## What is allowed

- Flutter/Dart packages may be used during development and compilation. Their compiled code and required plugin/native binaries must be included in the delivered Web, Android, iOS, or desktop artifact.
- .NET NuGet packages may be restored during build/CI. The production API must be published self-contained so the .NET shared runtime and application dependencies are shipped with the API.
- Operating-system libraries required by native plugins or the container base image are platform prerequisites, not remote application-library downloads.
- The application may connect to its configured API, PostgreSQL through the API, and explicitly enabled business integrations. These are data/service connections, not code-library downloads.

## What is prohibited

- Runtime script/style imports from public CDNs (for example, remote JavaScript or CSS library URLs).
- Runtime package installation (pip install, dotnet restore, flutter pub get, npm/yarn/pnpm install) on production startup or during user navigation.
- Loading executable plugins, DLLs, Dart code, or browser modules from untrusted remote locations.
- Making core login, catalogue, learning, assessment, authoring, or administration depend on an optional AI service being online.

## Build and release checks

- Resolve dependencies in the build pipeline, then publish immutable artifacts.
- Flutter Web must ship its generated JavaScript, canvases, fonts, and plugin assets with the web artifact.
- Android/iOS/desktop releases must include their required Flutter plugins and native binaries in the application package.
- Publish the .NET API with --runtime linux-x64 --self-contained true for the Linux container artifact.
- Do not claim an artifact is self-contained until the relevant platform build has completed and the output has been inspected.
- Review every newly added dependency for license, maintenance, vulnerability status, platform support, and whether its functionality can be provided by the existing SDK.

## Known optional component

The Python learning-intelligence service is an optional separately deployed service, not part of the required client runtime. Its dependencies are installed when that service image is built, never as part of a student session. Core learning remains available when AI recommendations are disabled or unavailable.
