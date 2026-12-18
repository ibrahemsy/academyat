[CmdletBinding()]
param(
    [string]$ApiBaseUrl = $env:ACADEMIYAT_API_URL,
    [string]$PostgresConnectionString = $env:ACADEMIYAT_TEST_CONNECTION_STRING,
    [switch]$SkipLearningAi,
    [switch]$SkipWindowsRelease
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$reportDir = Join-Path $repoRoot "artifacts\local-verification"
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$reportPath = Join-Path $reportDir "verification-$timestamp.txt"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null
Start-Transcript -Path $reportPath -Force | Out-Null

$script:Failures = [System.Collections.Generic.List[string]]::new()
$script:Passed = [System.Collections.Generic.List[string]]::new()
$script:Skipped = [System.Collections.Generic.List[string]]::new()

function Write-Section([string]$Title) {
    Write-Host ""
    Write-Host ("=" * 72) -ForegroundColor DarkCyan
    Write-Host $Title -ForegroundColor Cyan
    Write-Host ("=" * 72) -ForegroundColor DarkCyan
}

function Invoke-Checked([string]$Name, [string]$File, [string[]]$Arguments, [string]$WorkingDirectory = $repoRoot) {
    Write-Host ""
    Write-Host (">>> " + $Name) -ForegroundColor Yellow
    Push-Location $WorkingDirectory
    try {
        & $File @Arguments
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            $script:Failures.Add("$Name (exit code $code)")
            Write-Host "FAILED: $Name (exit code $code)" -ForegroundColor Red
            return $false
        }
        $script:Passed.Add($Name)
        Write-Host "PASSED: $Name" -ForegroundColor Green
        return $true
    }
    catch {
        $script:Failures.Add("$Name ($($_.Exception.Message))")
        Write-Host "FAILED: $Name - $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }
    finally {
        Pop-Location
    }
}

function Require-Command([string]$Name) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command '$Name' was not found in PATH. Install it and reopen PowerShell."
    }
}

try {
    Write-Section "MY ACADEMY - Local verification (Windows)"
    Write-Host "Repository: $repoRoot"
    Write-Host "Report: $reportPath"
    Write-Host "This script does not modify GitHub settings or merge the pull request."

    Write-Section "1. Toolchain preflight"
    foreach ($tool in @("git", "python", "dotnet", "flutter")) { Require-Command $tool }
    Invoke-Checked "Git version" "git" @("--version") | Out-Null
    Invoke-Checked "Python version" "python" @("--version") | Out-Null
    Invoke-Checked ".NET SDK version" "dotnet" @("--version") | Out-Null
    Invoke-Checked "Flutter version" "flutter" @("--version") | Out-Null

    Write-Section "2. Curriculum conversion and validation"
    Invoke-Checked "Import legacy curriculum" "python" @("tools/content/import_legacy_curriculum.py") | Out-Null
    Invoke-Checked "Curriculum converter unit tests" "python" @("-m", "unittest", "discover", "-s", "tools/content", "-p", "test_*.py") | Out-Null
    Invoke-Checked "Split curriculum validation" "python" @("tools/content/validate_curriculum.py", "--expected-programming-courses", "68", "--expected-programming-levels", "340") | Out-Null
    Invoke-Checked "Flutter source integrity check" "python" @("tools/mobile/verify_flutter_source.py") | Out-Null

    Write-Host ""
    Write-Host ">>> Verify generated curriculum files are committed"
    & git -C $repoRoot diff --exit-code -- content/academies/programming/courses content/catalog/courses-index.json
    $diffCode = $LASTEXITCODE
    $untracked = & git -C $repoRoot ls-files --others --exclude-standard -- content/academies/programming/courses content/catalog/courses-index.json
    if ($diffCode -ne 0 -or $untracked) {
        $script:Failures.Add("Generated curriculum files are not clean/committed")
        Write-Host "FAILED: generated curriculum files differ from Git or are untracked." -ForegroundColor Red
    } else {
        $script:Passed.Add("Generated curriculum Git consistency")
        Write-Host "PASSED: generated curriculum files match Git." -ForegroundColor Green
    }

    Write-Section "3. Backend build and tests"
    Invoke-Checked "Restore and build ASP.NET Core API" "dotnet" @("build", "backend/Academiyat.Api/Academiyat.Api.csproj", "--configuration", "Release") | Out-Null
    if ([string]::IsNullOrWhiteSpace($PostgresConnectionString)) {
        $script:Skipped.Add("PostgreSQL integration tests (ACADEMIYAT_TEST_CONNECTION_STRING is not set)")
        Write-Warning "PostgreSQL integration tests will be skipped. Set ACADEMIYAT_TEST_CONNECTION_STRING to a disposable test database to execute them."
    } else {
        $env:ACADEMIYAT_TEST_CONNECTION_STRING = $PostgresConnectionString
    }
    Invoke-Checked "ASP.NET Core API test suite" "dotnet" @("test", "backend/Academiyat.Api.Tests/Academiyat.Api.Tests.csproj", "--configuration", "Release") | Out-Null

    Write-Section "4. Flutter desktop client"
    $flutterDir = Join-Path $repoRoot "frontend\academiyat_app"
    if (-not $SkipWindowsRelease -and -not [string]::IsNullOrWhiteSpace($ApiBaseUrl)) {
        if (-not $ApiBaseUrl.StartsWith("https://", [System.StringComparison]::OrdinalIgnoreCase)) {
            $script:Failures.Add("Windows Release build requires an HTTPS ACADEMIYAT_API_URL")
            Write-Host "FAILED: ACADEMIYAT_API_URL must start with https://." -ForegroundColor Red
        } else {
            # Match the repository's Windows CI order: create platform files before resolving packages.
            Invoke-Checked "Generate Windows desktop scaffolding" "flutter" @("create", "--platforms=windows", "--project-name", "academiyat_app", "--org", "com.academiyat", ".") $flutterDir | Out-Null
        }
    }
    Invoke-Checked "Resolve Flutter packages" "flutter" @("pub", "get") $flutterDir | Out-Null
    Invoke-Checked "Built-in runtime dependency audit" "python" @("tools/mobile/verify_builtin_runtime.py") | Out-Null
    Invoke-Checked "Flutter unit/widget tests" "flutter" @("test") $flutterDir | Out-Null
    Invoke-Checked "Flutter static analysis" "flutter" @("analyze") $flutterDir | Out-Null

    if (-not $SkipWindowsRelease) {
        if ([string]::IsNullOrWhiteSpace($ApiBaseUrl)) {
            $script:Skipped.Add("Windows Release build (set ACADEMIYAT_API_URL to the real HTTPS API origin)")
            Write-Warning "Windows Release build skipped: the project requires a real HTTPS ACADEMIYAT_API_URL. No placeholder URL will be embedded."
        } elseif (-not $ApiBaseUrl.StartsWith("https://", [System.StringComparison]::OrdinalIgnoreCase)) {
            # The invalid value was already recorded above; do not attempt a release build.
        } else {
            Invoke-Checked "Build Windows Release" "flutter" @("build", "windows", "--release", "--dart-define=ACADEMIYAT_API_URL=$ApiBaseUrl") $flutterDir | Out-Null
        }
    } else {
        $script:Skipped.Add("Windows Release build (explicitly skipped)")
    }

    Write-Section "5. Learning AI service tests"
    if ($SkipLearningAi) {
        $script:Skipped.Add("Learning AI tests (explicitly skipped)")
    } else {
        $aiDir = Join-Path $repoRoot "services\learning-ai"
        Invoke-Checked "Install Learning AI test dependencies" "python" @("-m", "pip", "install", "-r", "requirements-dev.txt") $aiDir | Out-Null
        Invoke-Checked "Learning AI pytest suite" "python" @("-m", "pytest", "-q") $aiDir | Out-Null
    }

    Write-Section "6. Results"
    Write-Host "Passed: $($script:Passed.Count)" -ForegroundColor Green
    foreach ($item in $script:Passed) { Write-Host "  PASS  $item" -ForegroundColor Green }
    Write-Host "Skipped: $($script:Skipped.Count)" -ForegroundColor Yellow
    foreach ($item in $script:Skipped) { Write-Host "  SKIP  $item" -ForegroundColor Yellow }
    Write-Host "Failed: $($script:Failures.Count)" -ForegroundColor Red
    foreach ($item in $script:Failures) { Write-Host "  FAIL  $item" -ForegroundColor Red }

    if ($script:Failures.Count -gt 0) {
        Write-Host ""
        Write-Host "LOCAL VERIFICATION FAILED. See report: $reportPath" -ForegroundColor Red
        exit 1
    }
    if ($script:Skipped.Count -gt 0) {
        Write-Host ""
        Write-Host "LOCAL VERIFICATION INCOMPLETE: some release/integration checks were skipped. See report: $reportPath" -ForegroundColor Yellow
        exit 2
    }
    Write-Host ""
    Write-Host "LOCAL VERIFICATION PASSED. Windows artifact location: frontend\academiyat_app\build\windows\x64\runner\Release" -ForegroundColor Green
    exit 0
}
catch {
    Write-Host ""
    Write-Host "PRECHECK/EXECUTION ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "See report: $reportPath"
    exit 1
}
finally {
    Stop-Transcript | Out-Null
}
