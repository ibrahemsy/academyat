param([switch]$NoLaunch)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Root
$ComposeFile = Join-Path $Root "docker-compose.local.yml"
if (-not (Test-Path -LiteralPath $ComposeFile)) {
    throw "docker-compose.local.yml is missing from the deployment package."
}

function New-RandomSecret {
    param([int]$ByteCount = 48)
    $bytes = New-Object byte[] $ByteCount
    $rng = [System.Security.Cryptography.RNGCryptoServiceProvider]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker is not installed. Install Docker Desktop for Windows, start it, and run this script again."
}
docker compose version | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Compose v2 is required. Update Docker Desktop and try again."
}
docker info | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Desktop is installed but its engine is not running. Start Docker Desktop first."
}

if (-not (Test-Path ".\api\Academiyat.Api.dll")) {
    throw "The API runtime files are missing from .\api."
}
if (-not (Test-Path ".\web\index.html")) {
    throw "The Web release files are missing from .\web."
}
if (-not (Test-Path ".\windows\academiyat_app.exe")) {
    throw "The Windows application is missing from .\windows."
}
if (-not (Test-Path ".\content\catalog\courses-index.json")) {
    throw "The course catalogue is missing from .\content."
}
if (-not (Test-Path ".\learning-ai\Dockerfile") -or -not (Test-Path ".\learning-ai\app\main.py")) {
    throw "The bundled learning-intelligence service is missing from .\learning-ai."
}


if (-not (Test-Path ".\.env")) {
    $AdminEmail = Read-Host "Enter the first SuperAdmin email address"
    if ($AdminEmail -notmatch '^[^\s@]+@[^\s@]+\.[^\s@]+$') {
        throw "A valid email address is required for the first SuperAdmin."
    }

    $DatabasePassword = New-RandomSecret -ByteCount 36
    $SigningKey = New-RandomSecret -ByteCount 48
    $AdminPassword = New-RandomSecret -ByteCount 24
    $AiToken = New-RandomSecret -ByteCount 36

    $Lines = @(
        "POSTGRES_PASSWORD=$DatabasePassword",
        "ACADEMIYAT_SIGNING_KEY=$SigningKey",
        "BOOTSTRAP_ADMIN_EMAIL=$AdminEmail",
        "BOOTSTRAP_ADMIN_PASSWORD=$AdminPassword",
        "ACADEMIYAT_WEB_ORIGIN=http://localhost:8081",
        "ALLOW_PUBLIC_REGISTRATION=false",
        "RESEND_API_KEY=",
        "ACADEMIYAT_EMAIL_FROM=",
        "ACADEMIYAT_EMAIL_VERIFICATION_URL=http://localhost:8081/",
        "ACADEMIYAT_PASSWORD_RESET_URL=http://localhost:8081/",
        "PAYMENTS_ALLOWED_CURRENCY_1=",
        "PAYMENTS_ALLOWED_CURRENCY_2=",
        "PAYMENTS_ALLOWED_CURRENCY_3=",
        "PAYMENTS_ALLOWED_CURRENCY_4=",
        "PAYMENTS_ALLOWED_CURRENCY_5=",
        "ACADEMIYAT_AI_SERVICE_TOKEN=$AiToken",
        "ACADEMIYAT_AI_SERVICE_BASE_URL=http://learning-ai:8090",
        "ACADEMIYAT_AI_RECOMMENDATIONS_ENABLED=false"
    )
    [System.IO.File]::WriteAllLines(
        (Join-Path $Root ".env"),
        $Lines,
        [System.Text.UTF8Encoding]::new($false)
    )

    @(
        "Academiyat first login",
        "SuperAdmin email: $AdminEmail",
        "SuperAdmin password: $AdminPassword",
        "",
        "Store this file securely. Delete it after you have saved the credentials in your password manager."
    ) | Set-Content -Path ".\FIRST_LOGIN.txt" -Encoding UTF8
}

function Protect-LocalSecretFile {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return
    }

    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existingRule in @($acl.Access)) {
        $acl.RemoveAccessRuleSpecific($existingRule)
    }

    $principals = @(
        [System.Security.Principal.WindowsIdentity]::GetCurrent().User,
        [System.Security.Principal.SecurityIdentifier]::new("S-1-5-32-544"),
        [System.Security.Principal.SecurityIdentifier]::new("S-1-5-18")
    )
    foreach ($principal in $principals) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            $principal,
            [System.Security.AccessControl.FileSystemRights]::FullControl,
            [System.Security.AccessControl.AccessControlType]::Allow
        )
        $acl.SetAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

Protect-LocalSecretFile -Path (Join-Path $Root ".env")
Protect-LocalSecretFile -Path (Join-Path $Root "FIRST_LOGIN.txt")

New-Item -ItemType Directory -Force -Path ".\private-media" | Out-Null
Write-Host "Downloading PostgreSQL, .NET 10 API, and Nginx images..." -ForegroundColor Cyan
docker compose --env-file .env -f "$ComposeFile" pull db api web
if ($LASTEXITCODE -ne 0) {
    throw "Required runtime images could not be downloaded. Check the Internet connection and Docker Desktop status, then run setup again."
}

Write-Host "Building the bundled Python learning-intelligence service..." -ForegroundColor Cyan
docker compose --env-file .env -f "$ComposeFile" build learning-ai
if ($LASTEXITCODE -ne 0) {
    throw "The learning-intelligence service image could not be built. Review the Docker build output and try again."
}

Write-Host "Starting PostgreSQL, learning intelligence, and the Academiyat API/Web services..." -ForegroundColor Cyan
docker compose --env-file .env -f "$ComposeFile" up -d
if ($LASTEXITCODE -ne 0) {
    docker compose --env-file .env -f "$ComposeFile" logs --tail 80
    throw "The local stack did not start. Review the logs above."
}

$ApiReady = $false
for ($Attempt = 0; $Attempt -lt 60; $Attempt++) {
    try {
        $Health = Invoke-WebRequest -Uri "http://127.0.0.1:8080/health/live" -Method Get -TimeoutSec 5
        if ($Health.StatusCode -eq 200) {
            $ApiReady = $true
            break
        }
    } catch {
        # Continue waiting while PostgreSQL migrations and API startup complete.
    }
    Start-Sleep -Seconds 2
}
if (-not $ApiReady) {
    docker compose --env-file .env -f "$ComposeFile" logs --tail 100
    throw "The API did not open port 8080. Check the container logs."
}

Write-Host ""
Write-Host "Running post-install database, API, Web, and Windows client checks..." -ForegroundColor Cyan
$VerificationScript = Join-Path $Root "verify-local.ps1"
if (-not (Test-Path -LiteralPath $VerificationScript)) {
    throw "verify-local.ps1 is missing from the deployment package."
}
$VerificationProcess = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $VerificationScript) -Wait -PassThru -NoNewWindow
if ($VerificationProcess.ExitCode -ne 0) {
    throw "Post-install verification failed. Review the failed checks above before using Academiyat."
}

Write-Host ""
Write-Host "Academiyat local services are running." -ForegroundColor Green
Write-Host "Web:       http://localhost:8081"
Write-Host "API:       http://localhost:8080"
Write-Host "Windows:   .\windows\academiyat_app.exe"
if (Test-Path ".\FIRST_LOGIN.txt") {
    Write-Host ""
    Write-Host "First-login credentials were written to FIRST_LOGIN.txt. Keep that file private." -ForegroundColor Yellow
}
Write-Host "Paid checkouts remain disabled until you configure the supported manual-payment currency allowlist."
Write-Host "Email delivery remains disabled until a real Resend API key and verified sender are configured."
if (-not $NoLaunch) {
    Start-Process -FilePath (Join-Path $Root "windows\academiyat_app.exe")
    Start-Process "http://localhost:8081"
}

