[CmdletBinding()]
param([switch]$SkipLearningAi, [switch]$SkipWindowsBuild, [switch]$KeepPostgres)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
Set-Location $repoRoot

function Require-Command([string]$Name, [string]$Hint) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "Missing $Name. $Hint" }
}
function Invoke-Step([string]$Title, [scriptblock]$Action) {
    Write-Host ""
    Write-Host "=== $Title ===" -ForegroundColor Cyan
    & $Action
    if ($LASTEXITCODE -ne 0) { throw "Step failed: $Title (exit code $LASTEXITCODE)" }
}

Require-Command "python" "Install Python 3.12 and add it to PATH."
Require-Command "flutter" "Install Flutter stable and add it to PATH."
Require-Command "dotnet" "Install the .NET 10 SDK and add it to PATH."
Require-Command "docker" "Install Docker Desktop and start its Linux container engine."

$pythonVersion = (& python --version 2>&1 | Out-String).Trim()
$dotnetVersion = (& dotnet --version 2>&1 | Out-String).Trim()
Write-Host "Python: $pythonVersion"
Write-Host "Flutter: $(& flutter --version 2>&1 | Select-Object -First 1)"
Write-Host ".NET SDK: $dotnetVersion"
if (-not $pythonVersion.Contains("3.12")) { throw "Learning-AI tests require Python 3.12; detected $pythonVersion." }
if (-not $dotnetVersion.StartsWith("10.")) { throw "Backend targets .NET 10; detected $dotnetVersion." }

Invoke-Step "Import legacy curriculum" { python tools/content/import_legacy_curriculum.py }
Invoke-Step "Test curriculum conversion" { python -m unittest discover -s tools/content -p "test_*.py" }
Invoke-Step "Validate split curriculum" { python tools/content/validate_curriculum.py --expected-programming-courses 68 --expected-programming-levels 340 }
Invoke-Step "Ensure generated curriculum files are committed" {
    git diff --exit-code -- content/academies/programming/courses content/catalog/courses-index.json
    if ($LASTEXITCODE -ne 0) { throw "Curriculum generation changed tracked files; commit the generated output before validation." }
    $untracked = git ls-files --others --exclude-standard -- content/academies/programming/courses content/catalog/courses-index.json
    if ($untracked) { throw "Generated curriculum files are missing from version control:`n$untracked" }
}
Invoke-Step "Validate JSON and generated document counts" {
@'
import json
from pathlib import Path
files = list(Path("content").rglob("*.json"))
for path in files:
    with path.open(encoding="utf-8") as stream:
        json.load(stream)
courses = list(Path("content/academies/programming/courses").glob("*/course.json"))
levels = list(Path("content/academies/programming/courses").glob("*/levels/*.json"))
if len(courses) != 68:
    raise SystemExit(f"Expected 68 course documents, found {len(courses)}")
if len(levels) != 340:
    raise SystemExit(f"Expected 340 level documents, found {len(levels)}")
print(f"Validated {len(files)} JSON files, {len(courses)} courses and {len(levels)} levels")
'@ | python -
}

$postgresName = "academiyat-local-ci-postgres"
$existing = docker ps -a --filter "name=^/$postgresName$" --format "{{.Names}}"
if ($existing) { throw "Container $postgresName already exists; inspect/remove it before retrying." }
Invoke-Step "Start disposable PostgreSQL 16" {
    docker run --detach --name $postgresName --env POSTGRES_DB=academiyat_test --env POSTGRES_USER=postgres --env POSTGRES_PASSWORD=postgres --publish 127.0.0.1::5432 postgres:16
}
try {
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        docker exec $postgresName pg_isready -U postgres -d academiyat_test *> $null
        if ($LASTEXITCODE -eq 0) { $ready = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $ready) { throw "PostgreSQL did not become ready in its container." }
    $published = docker port $postgresName 5432/tcp
    if ($LASTEXITCODE -ne 0 -or -not $published) { throw "Could not determine the published PostgreSQL port." }
    $hostPort = [int](($published | Select-Object -First 1) -split ":")[-1]
    Write-Host "PostgreSQL test port: 127.0.0.1:$hostPort"
    $env:ACADEMIYAT_TEST_CONNECTION_STRING = "Host=127.0.0.1;Port=$hostPort;Database=academiyat_test;Username=postgres;Password=postgres"
    Invoke-Step "Build ASP.NET Core API (.NET 10)" { dotnet build backend/Academiyat.Api/Academiyat.Api.csproj --configuration Release }
    Invoke-Step "Run API security and integration tests" { dotnet test backend/Academiyat.Api.Tests/Academiyat.Api.Tests.csproj --configuration Release }
}
finally {
    Remove-Item Env:ACADEMIYAT_TEST_CONNECTION_STRING -ErrorAction SilentlyContinue
    if (-not $KeepPostgres) { docker rm --force $postgresName *> $null }
    else { Write-Host "Keeping PostgreSQL container $postgresName." }
}

if (-not $SkipLearningAi) {
    $venv = Join-Path $env:TEMP "academiyat-learning-ai-ci-venv"
    Invoke-Step "Create Learning-AI test environment" { python -m venv $venv }
    $venvPython = Join-Path $venv "Scripts/python.exe"
    Invoke-Step "Install Learning-AI test dependencies" { & $venvPython -m pip install --disable-pip-version-check -r services/learning-ai/requirements-dev.txt }
    Invoke-Step "Run Learning-AI tests" {
        Push-Location services/learning-ai
        try { & $venvPython -m pytest -q } finally { Pop-Location }
    }
}

Invoke-Step "Verify Flutter source and runtime dependency policy" {
    python tools/mobile/verify_flutter_source.py
    if ($LASTEXITCODE -ne 0) { throw "Flutter source verification failed." }
    python tools/mobile/verify_builtin_runtime.py
}
Push-Location frontend/academiyat_app
try {
    Invoke-Step "Resolve Flutter packages" { flutter pub get }
    Invoke-Step "Run Flutter tests" { flutter test }
    Invoke-Step "Analyze Flutter code" { flutter analyze }
    if (-not $SkipWindowsBuild) {
        Invoke-Step "Generate Windows desktop scaffolding" { flutter create --platforms=windows --project-name academiyat_app --org com.academiyat . }
        if ([string]::IsNullOrWhiteSpace($env:ACADEMIYAT_API_URL) -or -not $env:ACADEMIYAT_API_URL.StartsWith("https://")) {
            Write-Warning "ACADEMIYAT_API_URL is not a production HTTPS URL; skipping Release build."
        } else {
            Invoke-Step "Build Flutter Windows Release" { flutter build windows --release --dart-define="ACADEMIYAT_API_URL=$env:ACADEMIYAT_API_URL" }
        }
    }
}
finally { Pop-Location }

Write-Host ""
Write-Host "Local validation sequence completed successfully." -ForegroundColor Green
Write-Host "iOS build is not covered: it requires macOS."
