$ErrorActionPreference = "Stop"

$envFile = Join-Path $PSScriptRoot ".env"
$composeFile = Join-Path $PSScriptRoot "docker-compose.release.yml"
$appExe = Join-Path $PSScriptRoot "windows\academiyat_app.exe"

function New-RandomHex([int]$byteCount) {
    $bytes = New-Object byte[] $byteCount
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    return [Convert]::ToHexString($bytes)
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
    Write-Host "The installer will generate database and signing secrets, then create your first SuperAdmin account."
    Write-Host "Choose a password of at least 12 characters using letters, numbers, dot, underscore, !, @ or hyphen."
    Write-Host ""

    do {
        $adminEmail = (Read-Host "SuperAdmin email address").Trim().ToLowerInvariant()
        if ($adminEmail -notmatch '^[^\s@]+@[^\s@]+\.[^\s@]+
if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}

# Fail before starting containers if sample or weak bootstrap secrets remain.
$settings = @{}
Get-Content $envFile | ForEach-Object {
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
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -notmatch "^[^\s@]+@[^\s@]+\.[^\s@]+$" -or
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

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker was not found. Install and start Docker Desktop with the Compose plugin, then retry."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop, wait until it is ready, then retry."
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
) {
            Write-Host "Enter a valid email address." -ForegroundColor Yellow
        }
    } while ($adminEmail -notmatch '^[^\s@]+@[^\s@]+\.[^\s@]+
if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}

# Fail before starting containers if sample or weak bootstrap secrets remain.
$settings = @{}
Get-Content $envFile | ForEach-Object {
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
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -notmatch "^[^\s@]+@[^\s@]+\.[^\s@]+$" -or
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

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker was not found. Install and start Docker Desktop with the Compose plugin, then retry."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop, wait until it is ready, then retry."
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
)

    do {
        $securePassword = Read-Host "Choose the initial SuperAdmin password" -AsSecureString
        $adminPassword = Convert-SecureStringToPlainText $securePassword
        if ($adminPassword -notmatch '^[A-Za-z0-9._!@-]{12,256}
if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}

# Fail before starting containers if sample or weak bootstrap secrets remain.
$settings = @{}
Get-Content $envFile | ForEach-Object {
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
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -notmatch "^[^\s@]+@[^\s@]+\.[^\s@]+$" -or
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

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker was not found. Install and start Docker Desktop with the Compose plugin, then retry."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop, wait until it is ready, then retry."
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
) {
            Write-Host "Use 12-256 characters from the allowed set shown above." -ForegroundColor Yellow
            $validPassword = $false
            continue
        }

        $secureConfirmation = Read-Host "Confirm the SuperAdmin password" -AsSecureString
        $confirmation = Convert-SecureStringToPlainText $secureConfirmation
        $validPassword = $adminPassword -ceq $confirmation
        if (-not $validPassword) {
            Write-Host "Passwords did not match. Try again." -ForegroundColor Yellow
        }
    } while (-not $validPassword)

    $settings = @{
        POSTGRES_PASSWORD = New-RandomHex 32
        ACADEMIYAT_SIGNING_KEY = New-RandomHex 48
        BOOTSTRAP_ADMIN_EMAIL = $adminEmail
        BOOTSTRAP_ADMIN_PASSWORD = $adminPassword
        ACADEMIYAT_AI_SERVICE_TOKEN = New-RandomHex 32
    }

    $configuredLines = foreach ($line in Get-Content $templateFile) {
        $key = ($line -split '=', 2)[0]
        if ($settings.ContainsKey($key)) {
            "$key=$($settings[$key])"
        }
        else {
            $line
        }
    }
    [System.IO.File]::WriteAllLines(
        $envFile,
        [string[]]$configuredLines,
        [System.Text.UTF8Encoding]::new($false)
    )

    Write-Host ""
    Write-Host "Created .env with unique secrets. Keep this file private; it contains your administrator password." -ForegroundColor Green
}
if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}

# Fail before starting containers if sample or weak bootstrap secrets remain.
$settings = @{}
Get-Content $envFile | ForEach-Object {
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
    $settings["BOOTSTRAP_ADMIN_EMAIL"] -notmatch "^[^\s@]+@[^\s@]+\.[^\s@]+$" -or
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

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker was not found. Install and start Docker Desktop with the Compose plugin, then retry."
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop, wait until it is ready, then retry."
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
