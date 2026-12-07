$ErrorActionPreference = "Stop"

$envFile = Join-Path $PSScriptRoot ".env"
$composeFile = Join-Path $PSScriptRoot "docker-compose.release.yml"
$appExe = Join-Path $PSScriptRoot "windows\academiyat_app.exe"

if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}
if (-not (Test-Path $composeFile)) {
    throw "Missing docker-compose.release.yml. Extract the complete release bundle."
}
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker was not found. Install Docker Desktop with the Compose plugin, then retry."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop, wait until it is ready, then retry."
}

function New-RandomHex([int]$byteCount) {
    $bytes = New-Object byte[] $byteCount
    $generator = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    try {
        $generator.GetBytes($bytes)
    }
    finally {
        $generator.Dispose()
    }
    return [BitConverter]::ToString($bytes).Replace("-", "")
}

function Convert-SecureStringToPlainText([System.Security.SecureString]$value) {
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($value)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

if (-not (Test-Path $envFile)) {
    $templateFile = Join-Path $PSScriptRoot ".env.example"
    if (-not (Test-Path $templateFile)) {
        throw "Missing .env.example. Extract the complete Academiyat release bundle."
    }

    Write-Host ""
    Write-Host "First-time Academiyat setup" -ForegroundColor Cyan
    Write-Host "Unique database and signing secrets will be generated automatically."
    Write-Host "You will create the first SuperAdmin account now."
    Write-Host "Password rules: 12-256 characters using letters, numbers, dot, underscore, !, @ or hyphen."
    Write-Host ""

    do {
        $adminEmail = (Read-Host "SuperAdmin email address").Trim().ToLowerInvariant()
        $validEmail = $adminEmail -match '^[^@ ]+@[^@ ]+\.[^@ ]+$'
        if (-not $validEmail) {
            Write-Host "Enter a valid email address." -ForegroundColor Yellow
        }
    } while (-not $validEmail)

    do {
        $securePassword = Read-Host "Choose the initial SuperAdmin password" -AsSecureString
        $adminPassword = Convert-SecureStringToPlainText $securePassword
        $validPassword = $adminPassword -match '^[A-Za-z0-9._!@-]{12,256}$'
        if (-not $validPassword) {
            Write-Host "The password does not meet the required length or character rules." -ForegroundColor Yellow
            continue
        }

        $secureConfirmation = Read-Host "Confirm the SuperAdmin password" -AsSecureString
        $confirmation = Convert-SecureStringToPlainText $secureConfirmation
        $validPassword = $adminPassword -ceq $confirmation
        if (-not $validPassword) {
            Write-Host "Passwords did not match. Try again." -ForegroundColor Yellow
        }
    } while (-not $validPassword)

    $generatedSettings = @{
        POSTGRES_PASSWORD = New-RandomHex 32
        ACADEMIYAT_SIGNING_KEY = New-RandomHex 48
        BOOTSTRAP_ADMIN_EMAIL = $adminEmail
        BOOTSTRAP_ADMIN_PASSWORD = $adminPassword
        ACADEMIYAT_AI_SERVICE_TOKEN = New-RandomHex 32
    }

    $configuredLines = foreach ($line in Get-Content $templateFile -Encoding UTF8) {
        $key = ($line -split '=', 2)[0]
        if ($generatedSettings.ContainsKey($key)) {
            "$key=$($generatedSettings[$key])"
        }
        else {
            $line
        }
    }
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllLines($envFile, [string[]]$configuredLines, $utf8NoBom)

    # The generated .env contains the bootstrap administrator password.
    # Restrict it to the current Windows user and SYSTEM before continuing.
    $currentIdentity = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    if (-not (Get-Command icacls.exe -ErrorAction SilentlyContinue)) {
        Remove-Item $envFile -Force
        throw "Windows ACL utility icacls.exe is unavailable; refusing to keep an unprotected .env file."
    }
    & icacls.exe $envFile /inheritance:r /grant:r ("{0}:(F)" -f $currentIdentity) "SYSTEM:(F)" *> $null
    if ($LASTEXITCODE -ne 0) {
        Remove-Item $envFile -Force
        throw "Could not restrict .env permissions to your Windows account. The generated file was deleted."
    }

    Write-Host ""
    Write-Host "Created .env with unique secrets. Keep this file private." -ForegroundColor Green
}

# Fail before starting containers if sample or weak bootstrap secrets remain.
$settings = @{}
Get-Content $envFile -Encoding UTF8 | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
        $parts = $line.Split("=", 2)
        $settings[$parts[0].Trim()] = $parts[1].Trim()
    }
}
$requiredSecrets = @(
    "POSTGRES_PASSWORD",
    "ACADEMIYAT_SIGNING_KEY",
    "BOOTSTRAP_ADMIN_PASSWORD"
)
foreach ($key in $requiredSecrets) {
    if (-not $settings.ContainsKey($key) -or
        [string]::IsNullOrWhiteSpace($settings[$key]) -or
        $settings[$key] -match "CHANGE_ME") {
        throw "Set a unique value for $key in .env before starting Academiyat."
    }
}
if (-not $settings.ContainsKey("BOOTSTRAP_ADMIN_EMAIL") -or
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -notmatch "^[^@ ]+@[^@ ]+\.[^@ ]+$" -or
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -match "example\.org$") {
    throw "Set BOOTSTRAP_ADMIN_EMAIL to a real administrator mailbox in .env."
}
if ($settings["ACADEMIYAT_SIGNING_KEY"].Length -lt 64) {
    throw "ACADEMIYAT_SIGNING_KEY must contain at least 64 characters."
}
if ($settings["BOOTSTRAP_ADMIN_PASSWORD"].Length -lt 12) {
    throw "BOOTSTRAP_ADMIN_PASSWORD must contain at least 12 characters."
}
if ($settings["POSTGRES_PASSWORD"].Contains(";")) {
    throw "POSTGRES_PASSWORD must not contain semicolons because it is used in the database connection string."
}

Write-Host "Starting Academiyat API and PostgreSQL..."
docker compose --env-file $envFile -f $composeFile up -d --build
if ($LASTEXITCODE -ne 0) { throw "Docker Compose failed to start. Run 'docker compose logs api' for details." }

$ready = $false
for ($attempt = 0; $attempt -lt 60; $attempt++) {
    try {
        $response = Invoke-WebRequest -Uri "http://localhost:8080/api/v1/health/ready" -TimeoutSec 3
        if ($response.StatusCode -eq 200) {
            $ready = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 2
    }
}
if (-not $ready) {
    docker compose --env-file $envFile -f $composeFile logs api
    throw "Academiyat API did not become ready. Review the API logs above."
}

Write-Host "Launching the native Windows Flutter client..."
Start-Process -FilePath $appExe -WorkingDirectory (Split-Path $appExe) -Wait
Write-Host "Academiyat client closed. Backend containers remain running."
