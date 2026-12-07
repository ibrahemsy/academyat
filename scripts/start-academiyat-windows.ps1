$ErrorActionPreference = "Stop"

$envFile = Join-Path $PSScriptRoot ".env"
$composeFile = Join-Path $PSScriptRoot "docker-compose.release.yml"
$appExe = Join-Path $PSScriptRoot "windows\academiyat_app.exe"

if (-not (Test-Path $envFile)) {
    throw "Missing .env. Copy .env.example to .env and replace every CHANGE_ME value first."
}
if (-not (Test-Path $appExe)) {
    throw "Missing Windows app files. Extract the complete release bundle; do not move the EXE by itself."
}

Write-Host "Starting Academiyat API and PostgreSQL..."
docker compose --env-file $envFile -f $composeFile up -d --build
if ($LASTEXITCODE -ne 0) { throw "Docker Compose failed to start." }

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
