[CmdletBinding()]
param(
    [string]$OutputDirectory = ".\transfer-output",
    [string]$ExpectedBranch = "test/flutter-institution-role-access-matrix"
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Push-Location $repoRoot
try {
    function Invoke-Git([string[]]$Arguments) {
        $result = & git @Arguments
        if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
        return $result
    }

    $branch = (Invoke-Git @("branch", "--show-current")).Trim()
    if ($branch -ne $ExpectedBranch) {
        throw "Expected branch '$ExpectedBranch' but current branch is '$branch'. Switch branches or pass -ExpectedBranch explicitly."
    }

    $status = Invoke-Git @("status", "--porcelain")
    if ($status) {
        throw "Working tree is not clean. Commit or stash changes before preparing a source snapshot."
    }

    $trackedEnv = Invoke-Git @("ls-files") | Where-Object { $_ -match '(^|/)\.env($|\.(?!example$).+)' }
    if ($trackedEnv) {
        throw "A private .env file appears tracked by Git: $($trackedEnv -join ', '). Review and remove secrets before creating a transfer archive."
    }

    $required = @(
        "README.md",
        "frontend/academiyat_app/pubspec.yaml",
        "frontend/academiyat_app/lib/main.dart",
        "backend/Academiyat.Api/Academiyat.Api.csproj",
        "backend/Academiyat.Api.Tests/Academiyat.Api.Tests.csproj",
        "docker-compose.yml",
        ".env.example",
        "docs/TRANSFER_TO_NEW_GITHUB_ACCOUNT.md"
    )
    foreach ($path in $required) {
        if (-not (Test-Path (Join-Path $repoRoot $path))) {
            throw "Required transfer file is missing: $path"
        }
    }

    $out = Join-Path $repoRoot $OutputDirectory
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $archive = Join-Path $out "my-academy-source-$stamp.zip"
    $manifest = Join-Path $out "my-academy-source-$stamp.txt"
    $sha = (Invoke-Git @("rev-parse", "HEAD")).Trim()
    $remote = (Invoke-Git @("remote", "get-url", "origin") | Select-Object -First 1)

    Invoke-Git @("archive", "--format=zip", "--output=$archive", "HEAD") | Out-Null
    @(
        "MY ACADEMY source snapshot",
        "Branch: $branch",
        "Commit: $sha",
        "Origin: $remote",
        "Created: $(Get-Date -Format o)",
        "Archive: $archive",
        "",
        "This is a source snapshot, not a Git history mirror and not a built installer.",
        "For full history and branches, use git clone --bare and git push --mirror as documented in docs/TRANSFER_TO_NEW_GITHUB_ACCOUNT.md."
    ) | Set-Content -Path $manifest -Encoding UTF8

    Write-Host "Source snapshot created: $archive" -ForegroundColor Green
    Write-Host "Manifest created: $manifest" -ForegroundColor Green
    Write-Host "Commit: $sha"
    Write-Host "No build or tests were run by this packaging script."
}
finally {
    Pop-Location
}
