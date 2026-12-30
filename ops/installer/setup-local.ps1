[CmdletBinding()]
param([string]$PayloadPath)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Write-Step { param([string]$Message); Write-Host ""; Write-Host ("==> " + $Message) -ForegroundColor Cyan }
function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if (-not (Test-IsAdministrator)) {
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    if ($PayloadPath) { $arguments += ' -PayloadPath "{0}"' -f $PayloadPath }
    $process = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $arguments -Wait -PassThru
    exit $process.ExitCode
}

# Keep a persistent diagnostic log so the NSIS wrapper's exit code can be traced.
$setupLogDirectory = Join-Path $env:ProgramData "Academiyat"
New-Item -ItemType Directory -Force -Path $setupLogDirectory | Out-Null
$setupLogPath = Join-Path $setupLogDirectory "setup.log"
try {
    Start-Transcript -Path $setupLogPath -Append -Force | Out-Null
}
catch {
    Write-Warning ("Could not start the setup transcript: " + $_.Exception.Message)
}

trap {
    $setupFailure = $_
    Write-Host ""
    Write-Host "ACADEMIYAT SETUP FAILED" -ForegroundColor Red
    Write-Host $setupFailure.Exception.Message -ForegroundColor Red
    if ($setupFailure.InvocationInfo -and $setupFailure.InvocationInfo.PositionMessage) {
        Write-Host $setupFailure.InvocationInfo.PositionMessage -ForegroundColor Yellow
    }
    Write-Host ("Diagnostic log: " + $setupLogPath) -ForegroundColor Yellow
    try { Stop-Transcript | Out-Null } catch {}
    exit 1
}
if (-not [Environment]::Is64BitOperatingSystem) { throw "Academiyat requires 64-bit Windows." }

$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
$caption = [string]$os.Caption
if ($caption -notmatch "Windows 10|Windows 11") { throw "Academiyat's local installer supports Windows 10/11 only." }
if ($caption -match "Windows 10" -and $build -lt 19045) { throw "Windows 10 22H2 (build 19045) or later is required for the current Docker Desktop release." }
if ($caption -match "Windows 11" -and $build -lt 22631) { throw "Windows 11 23H2 (build 22631) or later is required for the current Docker Desktop release." }
if ($caption -notmatch "Pro|Enterprise|Education") { throw "The current supported local deployment requires Windows Pro, Enterprise, or Education." }
if ($caption -match "Windows 10") {
    Write-Warning "Windows 10 reached end of support on October 14, 2025. For security, keep this PC enrolled in an eligible Windows 10 ESU program or upgrade to Windows 11. Docker Desktop support follows Microsoft servicing status."
}
$memoryGb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
if ($memoryGb -lt 8) { throw "At least 8 GB RAM is required. Detected: $memoryGb GB." }
$systemDisk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
$freeSpaceGb = [math]::Round($systemDisk.FreeSpace / 1GB, 1)
if ($freeSpaceGb -lt 12) { throw "At least 12 GB free on the Windows system drive is required for Docker and the local services. Available: $freeSpaceGb GB." }
$processors = @(Get-CimInstance Win32_Processor)
if (-not ($processors | Where-Object { $_.VirtualizationFirmwareEnabled -eq $true })) {
    throw "Hardware virtualization is not enabled in BIOS/UEFI. Enable Intel VT-x or AMD-V, restart Windows, and run setup again."
}
if (-not ($processors | Where-Object { $_.SecondLevelAddressTranslationExtensions -eq $true })) {
    throw "The processor does not report SLAT support required by WSL 2. Use a 64-bit CPU with Intel EPT or AMD RVI/SLAT support."
}

$installRoot = Join-Path $env:ProgramData "Academiyat"
New-Item -ItemType Directory -Force -Path $installRoot | Out-Null
if (-not $PayloadPath) { $PayloadPath = Join-Path $PSScriptRoot "academiyat-local-windows-web-stack.zip" }
if (-not (Test-Path -LiteralPath $PayloadPath)) { $PayloadPath = Join-Path $installRoot "academiyat-local-windows-web-stack.zip" }
if (-not (Test-Path -LiteralPath $PayloadPath)) { throw "The embedded Academiyat application package was not found. Re-run the original Academiyat Setup.exe." }

Write-Step "Preparing the Academiyat application package"
$destinationArchive = Join-Path $installRoot "academiyat-local-windows-web-stack.zip"
if ((Resolve-Path -LiteralPath $PayloadPath).Path -ne $destinationArchive) {
    Copy-Item -LiteralPath $PayloadPath -Destination $destinationArchive -Force
}
$bootstrapDestination = Join-Path $installRoot "setup-local.ps1"
$sourceScript = [IO.Path]::GetFullPath($PSCommandPath)
$targetScript = [IO.Path]::GetFullPath($bootstrapDestination)
if (-not [string]::Equals($sourceScript, $targetScript, [StringComparison]::OrdinalIgnoreCase)) {
    Copy-Item -LiteralPath $PSCommandPath -Destination $bootstrapDestination -Force
}
$staging = Join-Path $env:TEMP ("Academiyat-Package-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $staging | Out-Null
try {
    Expand-Archive -LiteralPath $destinationArchive -DestinationPath $staging -Force
    foreach ($item in Get-ChildItem -LiteralPath $staging -Force) {
        Copy-Item -LiteralPath $item.FullName -Destination $installRoot -Recurse -Force
    }
}
finally { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }

$requiredFiles = @(".env.example", "docker-compose.local.yml", "nginx.conf", "install-local.ps1", "verify-local.ps1", "learning-ai\Dockerfile", "learning-ai\app\main.py", "api\Academiyat.Api.dll", "web\index.html", "windows\academiyat_app.exe", "content\catalog\courses-index.json")
foreach ($relativePath in $requiredFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $installRoot $relativePath))) { throw "The installation package is incomplete. Missing: $relativePath" }
}

Write-Step "Checking and enabling Windows Subsystem for Linux 2"
$restartRequired = $false
foreach ($featureName in @("Microsoft-Windows-Subsystem-Linux", "VirtualMachinePlatform")) {
    $feature = Get-WindowsOptionalFeature -Online -FeatureName $featureName
    if ($feature.State -ne "Enabled") {
        Enable-WindowsOptionalFeature -Online -FeatureName $featureName -All -NoRestart | Out-Null
        $restartRequired = $true
    }
}
if ($restartRequired) {
    Write-Host "WSL 2 Windows features were enabled. Restart Windows, then open 'Academiyat - Complete Setup' from the Start menu." -ForegroundColor Yellow
    exit 3010
}

# Inbox WSL uses LxssManager; Microsoft Store WSL uses WslService.
# Docker requires the WSL service to be available, but demand-start is sufficient:
# do not force the service to run continuously or override a working trigger-start mode.
$wslService = Get-CimInstance Win32_Service |
    Where-Object { $_.Name -in @("WslService", "LxssManager") } |
    Sort-Object @{ Expression = { if ($_.Name -eq "WslService") { 0 } else { 1 } } } |
    Select-Object -First 1
if (-not $wslService) {
    throw "The WSL service (WslService or LxssManager) is not installed. Verify the Windows Subsystem for Linux feature, restart Windows, and run setup again."
}
if ($wslService.StartMode -eq "Disabled") {
    Write-Step ("Enabling demand-start for the disabled WSL service: " + $wslService.Name)
    & sc.exe config $wslService.Name start= demand
    if ($LASTEXITCODE -ne 0) {
        throw "The $($wslService.Name) service is disabled and Windows refused to enable demand-start. Check local or organization policy, then run 'sc.exe config $($wslService.Name) start= demand' from an elevated terminal."
    }
    $wslService = Get-CimInstance Win32_Service -Filter "Name='$($wslService.Name)'"
    if ($wslService.StartMode -eq "Disabled") {
        throw "The $($wslService.Name) service remains disabled after the startup configuration change."
    }
}

$wslOutput = & wsl.exe --version 2>&1
$wslExitCode = $LASTEXITCODE
$wslText = ($wslOutput | Out-String)
$versionMatch = [regex]::Match($wslText, "WSL version:\s*(\d+\.\d+\.\d+)", [Text.RegularExpressions.RegexOptions]::IgnoreCase)
$needsWslUpdate = ($wslExitCode -ne 0)
if ($versionMatch.Success) {
    $installedWslVersion = [version]$versionMatch.Groups[1].Value
    if ($installedWslVersion -lt [version]"2.1.5") { $needsWslUpdate = $true }
}
elseif ($wslExitCode -eq 0) { $needsWslUpdate = $true }
if ($needsWslUpdate) {
    Write-Step "Updating WSL to a Docker-compatible version"
    & wsl.exe --update
    if ($LASTEXITCODE -eq 3010) {
        Write-Host "WSL update requires a Windows restart. Restart, then run 'Academiyat - Complete Setup'." -ForegroundColor Yellow
        exit 3010
    }
    if ($LASTEXITCODE -ne 0) { throw "WSL could not be updated automatically. Run 'wsl --update' from an elevated PowerShell window, restart if requested, then run Academiyat setup again." }
}
& wsl.exe --set-default-version 2
if ($LASTEXITCODE -ne 0) { throw "WSL 2 could not be selected as the default. Check Windows virtualization and run 'wsl --update'." }

Write-Step "Checking the Windows Server service required by Docker Desktop"
$serverService = Get-Service -Name "LanmanServer" -ErrorAction Stop
if ($serverService.StartType -eq "Disabled") {
    throw "The Windows Server (LanmanServer) service is disabled. Enable it in Windows Services, set Startup type to Automatic, and run setup again."
}
if ($serverService.StartType -ne "Automatic") { Set-Service -Name "LanmanServer" -StartupType Automatic }
if ($serverService.Status -ne "Running") { Start-Service -Name "LanmanServer" }

Write-Step "Installing Docker Desktop when it is not already installed"
$dockerDesktopCandidates = @(
    (Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\Docker Desktop.exe")
)
$dockerDesktopPath = $dockerDesktopCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

if (-not $dockerDesktopPath) {
    $winget = Get-Command "winget.exe" -ErrorAction SilentlyContinue
    if ($winget) {
        & $winget.Source install --exact --id Docker.DockerDesktop --silent --accept-source-agreements --accept-package-agreements --disable-interactivity
        $wingetExitCode = $LASTEXITCODE
        if ($wingetExitCode -eq 3010) {
            Write-Host "Docker Desktop installation requires a Windows restart. Restart, then run 'Academiyat - Complete Setup'." -ForegroundColor Yellow
            exit 3010
        }
        $dockerDesktopPath = $dockerDesktopCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if ($wingetExitCode -ne 0 -and -not $dockerDesktopPath) {
            throw "Docker Desktop installation through Windows Package Manager failed with exit code $wingetExitCode."
        }
    }
    else {
        $dockerInstaller = Join-Path $env:TEMP "DockerDesktopInstaller.exe"
        $dockerInstallerUrl = "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe"
        Write-Host "Downloading Docker Desktop from the official Docker distribution endpoint..."
        Invoke-WebRequest -Uri $dockerInstallerUrl -OutFile $dockerInstaller
        $dockerProcess = Start-Process -FilePath $dockerInstaller -ArgumentList @("install", "--backend=wsl-2") -Wait -PassThru
        if ($dockerProcess.ExitCode -eq 3010) {
            Write-Host "Docker Desktop requires a Windows restart. Restart, then run 'Academiyat - Complete Setup'." -ForegroundColor Yellow
            exit 3010
        }
        if ($dockerProcess.ExitCode -ne 0) {
            throw "Docker Desktop installer failed with exit code $($dockerProcess.ExitCode)."
        }
        $dockerDesktopPath = $dockerDesktopCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    }
}

if (-not $dockerDesktopPath) {
    throw "Docker Desktop was not found after installation. Re-run setup after confirming Docker Desktop is installed."
}

$dockerCliCandidates = @((Join-Path $env:ProgramFiles "Docker\Docker\resources\bin"), (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\resources\bin"))
foreach ($candidate in $dockerCliCandidates) {
    if ((Test-Path -LiteralPath (Join-Path $candidate "docker.exe")) -and ($env:PATH -notlike "*$candidate*")) { $env:PATH = "$candidate;$env:PATH" }
}
$dockerCommand = Get-Command "docker.exe" -ErrorAction SilentlyContinue
if (-not $dockerCommand) { throw "Docker Desktop was installed but docker.exe was not found. Sign out and back in, then run setup again." }

if ($dockerDesktopPath) {
    Write-Step "Starting Docker Desktop"
    Start-Process -FilePath $dockerDesktopPath
}
else { Start-Process -FilePath $dockerCommand.Source -ArgumentList "desktop", "start" -ErrorAction SilentlyContinue }

Write-Host "Docker Desktop may display its first-run terms. Review and accept them in Docker Desktop to allow the engine to start." -ForegroundColor Yellow
$engineReady = $false
for ($attempt = 0; $attempt -lt 180; $attempt++) {
    & $dockerCommand.Source info *> $null
    if ($LASTEXITCODE -eq 0) { $engineReady = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $engineReady) { throw "Docker Engine did not become ready within 15 minutes. Open Docker Desktop, accept its first-run terms if shown, wait for 'Engine running', and run 'Academiyat - Complete Setup' again." }
& $dockerCommand.Source compose version *> $null
if ($LASTEXITCODE -ne 0) { throw "Docker Compose v2 is not available. Update Docker Desktop and run setup again." }

Write-Step "Validating the local service configuration"
Push-Location $installRoot
try {
    & $dockerCommand.Source compose --env-file .env.example -f docker-compose.local.yml config --quiet
    if ($LASTEXITCODE -ne 0) { throw "The local Docker Compose configuration is invalid." }
}
finally { Pop-Location }

Write-Step "Checking for existing Academiyat data"
$existingVolumeNames = @(& $dockerCommand.Source volume ls --format "{{.Name}}" | Where-Object { $_ -match '(^|_)academiyat-local-postgres
Push-Location $installRoot
try {
    & (Join-Path $installRoot "install-local.ps1") -NoLaunch
    if ($LASTEXITCODE -ne 0) { throw "The Academiyat service installer failed. Review the messages above and run this setup again." }
}
finally { Pop-Location }

Write-Host ""
Write-Host "Academiyat local setup completed." -ForegroundColor Green
Write-Host "Use the normal Start menu shortcuts to launch the Windows or Web client without administrator privileges."
Write-Host "Web:      http://localhost:8081"
Write-Host "API:      http://localhost:8080"
Write-Host "Windows:  $installRoot\windows\academiyat_app.exe"
Write-Host "Initial administrator credentials: $installRoot\FIRST_LOGIN.txt"
Write-Host "Keep FIRST_LOGIN.txt private and delete it after saving the credentials securely."
try { Stop-Transcript | Out-Null } catch {}
 })
$privateMediaPath = Join-Path $installRoot "private-media"
$hasPrivateMedia = (Test-Path -LiteralPath $privateMediaPath) -and (@(Get-ChildItem -LiteralPath $privateMediaPath -Force -ErrorAction SilentlyContinue).Count -gt 0)
if ($existingVolumeNames.Count -gt 0 -or $hasPrivateMedia) {
    Write-Host ""
    Write-Warning "An existing Academiyat database and/or uploaded media was found."
    Write-Host "K = Keep the existing database and files (recommended)." -ForegroundColor Green
    Write-Host "D = Delete the existing Academiyat database and uploaded media." -ForegroundColor Yellow
    $dataChoice = Read-Host "Choose K or D [K]"
    if ($dataChoice -match '^[Dd]
Push-Location $installRoot
try {
    & (Join-Path $installRoot "install-local.ps1") -NoLaunch
    if ($LASTEXITCODE -ne 0) { throw "The Academiyat service installer failed. Review the messages above and run this setup again." }
}
finally { Pop-Location }

Write-Host ""
Write-Host "Academiyat local setup completed." -ForegroundColor Green
Write-Host "Use the normal Start menu shortcuts to launch the Windows or Web client without administrator privileges."
Write-Host "Web:      http://localhost:8081"
Write-Host "API:      http://localhost:8080"
Write-Host "Windows:  $installRoot\windows\academiyat_app.exe"
Write-Host "Initial administrator credentials: $installRoot\FIRST_LOGIN.txt"
Write-Host "Keep FIRST_LOGIN.txt private and delete it after saving the credentials securely."
try { Stop-Transcript | Out-Null } catch {}
) {
        $confirmation = Read-Host "This permanently deletes Academiyat records and uploaded media. Type DELETE ACADEMIYAT DATA to confirm"
        if ($confirmation -ceq "DELETE ACADEMIYAT DATA") {
            $existingContainerIds = @(& $dockerCommand.Source ps -aq --filter "label=com.docker.compose.project=academiyat-local")
            if ($existingContainerIds.Count -gt 0) {
                & $dockerCommand.Source rm -f $existingContainerIds
                if ($LASTEXITCODE -ne 0) { throw "Could not stop the existing Academiyat containers safely; existing data was not deleted." }
            }
            foreach ($volumeName in $existingVolumeNames) {
                & $dockerCommand.Source volume rm $volumeName
                if ($LASTEXITCODE -ne 0) { throw "Could not remove the existing database volume '$volumeName'." }
            }
            if ($hasPrivateMedia) {
                Get-ChildItem -LiteralPath $privateMediaPath -Force | Remove-Item -Recurse -Force
            }
            Write-Host "The confirmed existing Academiyat database and uploaded media were deleted." -ForegroundColor Yellow
        }
        else {
            Write-Host "Confirmation did not match. Existing data will be kept." -ForegroundColor Green
        }
    }
    else {
        Write-Host "Existing Academiyat database and uploaded media will be kept." -ForegroundColor Green
    }
}
else {
    Write-Host "No existing Academiyat database volume or uploaded media was found." -ForegroundColor Green
}

Write-Step "Creating the first administrator and starting Academiyat"
Push-Location $installRoot
try {
    & (Join-Path $installRoot "install-local.ps1") -NoLaunch
    if ($LASTEXITCODE -ne 0) { throw "The Academiyat service installer failed. Review the messages above and run this setup again." }
}
finally { Pop-Location }

Write-Host ""
Write-Host "Academiyat local setup completed." -ForegroundColor Green
Write-Host "Use the normal Start menu shortcuts to launch the Windows or Web client without administrator privileges."
Write-Host "Web:      http://localhost:8081"
Write-Host "API:      http://localhost:8080"
Write-Host "Windows:  $installRoot\windows\academiyat_app.exe"
Write-Host "Initial administrator credentials: $installRoot\FIRST_LOGIN.txt"
Write-Host "Keep FIRST_LOGIN.txt private and delete it after saving the credentials securely."
try { Stop-Transcript | Out-Null } catch {}
