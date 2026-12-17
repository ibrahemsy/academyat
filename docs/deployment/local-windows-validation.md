# Local Windows validation for the private repository

This path runs validation on the project owner's Windows PC. It keeps the repository private and does not consume GitHub-hosted runner minutes. It does not deploy or publish the application.

## Prerequisites

- Windows 10/11 x64.
- Python 3.12 (Learning-AI test dependency).
- Flutter stable SDK.
- Visual Studio 2022 with Desktop development with C++ (Windows Flutter build).
- .NET 10 SDK.
- Docker Desktop with its Linux container engine running (for a disposable PostgreSQL 16 test database).

Make sure python, flutter, dotnet, and docker are available in PowerShell PATH.

## Run

From the repository root:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\ci\validate-windows.ps1
```

Optional switches:
- SkipLearningAi: skip Learning-AI dependency installation and tests.
- SkipWindowsBuild: run checks without generating Windows scaffolding or building the desktop app.
- KeepPostgres: retain the temporary PostgreSQL container for diagnosis. Normally it is removed even if tests fail.

For a Windows Release build, provide the real HTTPS API origin:

```powershell
$env:ACADEMIYAT_API_URL = "https://your-real-api-host"
.\tools\ci\validate-windows.ps1
```

Do not put passwords, signing keys, tokens, or other secrets in source control or in ACADEMIYAT_API_URL.

## Checks performed

1. Legacy curriculum import, conversion tests, and validation of 68 courses / 340 levels.
2. JSON parsing and expected document counts.
3. Generated curriculum files are checked for uncommitted or missing version-control changes.
4. ASP.NET Core API Release build and tests against a disposable PostgreSQL 16 container. Docker publishes PostgreSQL on an automatically selected localhost port to avoid conflicts with an existing local database.
5. Learning-AI tests in a temporary virtual environment.
6. Flutter source/dependency-policy checks, package resolution, tests, static analysis, and optionally Windows Release build.

iOS is intentionally excluded because an iOS build requires macOS. This script does not validate deployment, signing, or production infrastructure.

## GitHub Actions status

The recent private-repository Actions run failed before any runner or workflow step was assigned. This local script provides a way to execute the project's checks without waiting for hosted-runner eligibility to recover. It does not alter repository visibility or repair account billing settings. The existing cross-platform workflow remains unchanged.
