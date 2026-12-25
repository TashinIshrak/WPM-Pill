<#
.SYNOPSIS
    Deploys WPMPill (WPMPill.exe) — strictly restricted to the 'main' branch.
.DESCRIPTION
    1. Enforces that the active Git branch is strictly 'main'.
    2. Rebuilds WPMPill.exe via build.ps1.
    3. Packages a versioned ZIP + SHA-256 checksum into dist/.
    4. Optionally commits, tags, and pushes 'main' to origin when -Push is specified.
.EXAMPLE
    .\deploy.ps1
    .\deploy.ps1 -Push -Tag v1.2.0
#>
param(
    [switch]$Push,
    [string]$Tag = '',
    [string]$CommitMessage = 'Release build'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path

# Resolve git executable (works even if current shell PATH hasn't reloaded after install)
$gitCmd = Get-Command git -ErrorAction SilentlyContinue
$git = if ($gitCmd) { $gitCmd.Source } elseif (Test-Path 'C:\Program Files\Git\cmd\git.exe') { 'C:\Program Files\Git\cmd\git.exe' } else { $null }
if (-not $git) {
    Write-Error 'Git is not installed or could not be found.'
    exit 1
}

Push-Location $root
try {
    # 1. Strict branch guard: ONLY allow deployment from 'main'
    $branch = (& $git rev-parse --abbrev-ref HEAD).Trim()
    if ($LASTEXITCODE -ne 0) {
        Write-Error 'Failed to determine current Git branch.'
        exit 1
    }
    $isCiMain = ($branch -eq 'HEAD' -and $env:GITHUB_ACTIONS -eq 'true' -and $env:GITHUB_REF -eq 'refs/heads/main')
    if ($branch -ne 'main' -and -not $isCiMain) {
        Write-Host ("DEPLOY BLOCKED: Current branch is '{0}'. Deployment is allowed on 'main' branch only." -f $branch) -ForegroundColor Red
        Write-Host "Switch to 'main' first: git checkout main" -ForegroundColor Yellow
        exit 1
    }

    Write-Host "Branch check passed: on 'main'." -ForegroundColor Green

    # 2. Rebuild LiveWPM.exe cleanly
    $buildScript = Join-Path $root 'build.ps1'
    & powershell -ExecutionPolicy Bypass -File $buildScript
    if ($LASTEXITCODE -ne 0) {
        throw "Build failed with exit code $LASTEXITCODE"
    }

    $exePath = Join-Path $root 'WPMPill.exe'
    $readmePath = Join-Path $root 'README.md'
    $version = (Get-Item $exePath).VersionInfo.FileVersion
    if ([string]::IsNullOrWhiteSpace($version)) { $version = '1.0.0.0' }
    $label = if ($Tag) { $Tag } else { "v$version" }

    # 3. Package release bundle + SHA-256 checksum into dist/
    $distDir = Join-Path $root 'dist'
    New-Item -ItemType Directory -Force -Path $distDir | Out-Null

    $zipName = "WPMPill-$label.zip"
    $zipPath = Join-Path $distDir $zipName
    $hashPath = Join-Path $distDir "WPMPill-$label.sha256.txt"

    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    Compress-Archive -Path @($exePath, $readmePath) -DestinationPath $zipPath -CompressionLevel Optimal

    $exeHash = (Get-FileHash -Path $exePath -Algorithm SHA256).Hash
    $zipHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
    @(
        "$exeHash  WPMPill.exe"
        "$zipHash  $zipName"
    ) | Set-Content -Path $hashPath -Encoding ASCII

    Write-Host ("Packaged release: {0}" -f $zipPath) -ForegroundColor Cyan
    Write-Host ("Checksums saved:  {0}" -f $hashPath) -ForegroundColor Cyan

    # 4. Optional git commit, tag & push to origin/main
    if ($Push) {
        $status = & $git status --porcelain
        if ($status) {
            & $git add -A
            & $git commit -m $CommitMessage
            if ($LASTEXITCODE -ne 0) { throw 'Git commit failed.' }
        }

        if ($Tag) {
            & $git tag -a $Tag -m "Release $Tag"
            if ($LASTEXITCODE -ne 0) { throw "Failed to create tag '$Tag'." }
        }

        & $git push origin main
        if ($LASTEXITCODE -ne 0) { throw 'Git push to origin main failed.' }

        if ($Tag) {
            & $git push origin $Tag
            if ($LASTEXITCODE -ne 0) { throw "Git push of tag '$Tag' failed." }
        }

        Write-Host "Deployed and pushed to origin/main." -ForegroundColor Green
    } else {
        Write-Host "Local deploy package ready (pass -Push to commit and push to origin/main)." -ForegroundColor Green
    }
}
finally {
    Pop-Location
}
