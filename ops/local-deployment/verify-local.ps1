$ErrorActionPreference = "Stop"

$ScriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$Candidates = @(
    $ScriptDirectory,
    (Split-Path -Parent $ScriptDirectory),
    (Get-Location).Path
)
$Root = $null
foreach ($Candidate in $Candidates) {
    if ((Test-Path (Join-Path $Candidate "api")) -and
        (Test-Path (Join-Path $Candidate "web")) -and
        (Test-Path (Join-Path $Candidate "windows"))) {
        $Root = $Candidate
        break
    }
}
if (-not $Root) {
    throw "Could not locate the extracted deployment root containing api, web, and windows directories."
}

$ComposeFile = Join-Path $Root "docker-compose.local.yml"
if (-not (Test-Path $ComposeFile)) {
    $ComposeFile = Join-Path $Root "ops/local-deployment/docker-compose.local.yml"
}
if (-not (Test-Path $ComposeFile)) {
    throw "docker-compose.local.yml was not found in the deployment root or ops/local-deployment."
}
Set-Location $Root

$Checks = New-Object System.Collections.Generic.List[object]

function Add-Check {
    param(
        [string]$Name,
        [scriptblock]$Action
    )

    try {
        & $Action
        $Checks.Add([pscustomobject]@{ Name = $Name; Passed = $true; Detail = "OK" })
    }
    catch {
        $Checks.Add([pscustomobject]@{ Name = $Name; Passed = $false; Detail = $_.Exception.Message })
    }
}

Add-Check "Docker CLI available" {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw "Docker CLI was not found."
    }
}

Add-Check "Local environment file exists" {
    if (-not (Test-Path ".\.env")) {
        throw ".env is missing. Run install-local.ps1 first."
    }
}

Add-Check "Docker engine is running" {
    docker info *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "Docker Desktop engine is not running."
    }
}

if (Test-Path ".\.env") {
    Add-Check "Learning-intelligence service is healthy" {
        docker compose --env-file .env -f $ComposeFile exec -T learning-ai python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8090/health/live', timeout=3)" *> $null
        if ($LASTEXITCODE -ne 0) {
            throw "Learning-intelligence service is not healthy. Run: docker compose --env-file .env -f $ComposeFile logs learning-ai"
        }
    }

    Add-Check "PostgreSQL accepts connections" {
        docker compose --env-file .env -f $ComposeFile exec -T db pg_isready -U academiyat -d academiyat *> $null
        if ($LASTEXITCODE -ne 0) {
            throw "PostgreSQL is not ready. Run: docker compose --env-file .env -f $ComposeFile logs db"
        }
    }
}

Add-Check "API liveness endpoint responds" {
    $Response = Invoke-WebRequest -Uri "http://127.0.0.1:8080/health/live" -Method Get -UseBasicParsing -TimeoutSec 8
    if ($Response.StatusCode -ne 200) {
        throw "API returned HTTP $($Response.StatusCode)."
    }
}

Add-Check "Web client responds" {
    $Response = Invoke-WebRequest -Uri "http://127.0.0.1:8081/" -Method Get -UseBasicParsing -TimeoutSec 8
    if ($Response.StatusCode -ne 200) {
        throw "Web server returned HTTP $($Response.StatusCode)."
    }
    if ($Response.Content -notmatch '<html|<!doctype html') {
        throw "Web server did not return an HTML application document."
    }
}

Add-Check "Windows client executable exists" {
    if (-not (Test-Path ".\windows\academiyat_app.exe")) {
        throw "windows\academiyat_app.exe was not found."
    }
}

Write-Host ""
Write-Host "Academiyat local installation verification" -ForegroundColor Cyan
foreach ($Check in $Checks) {
    if ($Check.Passed) {
        Write-Host ("[PASS] " + $Check.Name) -ForegroundColor Green
    }
    else {
        Write-Host ("[FAIL] " + $Check.Name + " - " + $Check.Detail) -ForegroundColor Red
    }
}

$Failed = @($Checks | Where-Object { -not $_.Passed }).Count
Write-Host ""
if ($Failed -eq 0) {
    Write-Host "All local infrastructure checks passed." -ForegroundColor Green
    Write-Host "This verifies service availability only; it does not replace end-to-end testing of registration, permissions, lessons, assessments, payments, or media."
    exit 0
}

Write-Host "$Failed check(s) failed. Review the messages above and inspect Docker logs." -ForegroundColor Red
exit 1
