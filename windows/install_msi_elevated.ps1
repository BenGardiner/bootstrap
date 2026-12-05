<#
.SYNOPSIS
    Install the bootstrap's Machine-scope MSI packages with elevation.
.DESCRIPTION
    Companion to runme.ps1. Three of the bootstrap's winget packages
    ship Machine-scope MSIs — GitHub CLI, Node.js 24 and WiX Toolset
    CLI — and Machine MSIs cannot install from the contexts runme.ps1
    is often launched from:

      - over SSH (session 0): msiexec fails with error 1601,
        "The Windows Installer Service could not be accessed";
      - in an unelevated interactive session: error 1603
        (insufficient privileges for a machine-scope install).

    Per-user MSIs (e.g. Lemonade Server) are unaffected.

    This script must be run from an ELEVATED shell on the desktop.
    For each package id it downloads the exact installer winget
    would use (`winget download`) and installs it with msiexec,
    logging each install next to the installer. It is the scripted
    form of the manual recovery used on NFORM (2026-12-04/05), where
    all three packages then installed with exit code 0.
.PARAMETER Ids
    Winget package ids to install. Defaults to the three known
    Machine-MSI packages from runme.ps1 Phase 1.
.PARAMETER DownloadDir
    Where installers are downloaded. Defaults to .\installers under
    the current directory.
.EXAMPLE
    # From an elevated PowerShell in the repo root:
    .\windows\install_msi_elevated.ps1
#>
[CmdletBinding()]
param(
    [string[]]$Ids = @("GitHub.cli", "OpenJS.NodeJS.24", "WiXToolset.WiXCLI"),
    [string]$DownloadDir = (Join-Path $PWD "installers")
)

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[FAIL] This script must run elevated (it installs Machine-scope MSIs)." -ForegroundColor Red
    Write-Host "       Open PowerShell as Administrator and re-run." -ForegroundColor Red
    exit 1
}

New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null
$failures = @()

foreach ($id in $Ids) {
    $pkgDir = Join-Path $DownloadDir ($id -replace '[^A-Za-z0-9.-]', '_')
    New-Item -ItemType Directory -Path $pkgDir -Force | Out-Null

    Write-Host "[DOWNLOAD] $id" -ForegroundColor Yellow
    winget download --id $id -e --accept-source-agreements --download-directory $pkgDir 2>&1 | Select-Object -Last 2
    $msi = Get-ChildItem $pkgDir -Filter "*.msi" -File | Select-Object -First 1
    if (-not $msi) {
        Write-Warning "[FAIL] No MSI downloaded for $id"
        $failures += $id
        continue
    }

    $log = Join-Path $pkgDir "install.log"
    Write-Host "[INSTALL] $id from $($msi.Name)" -ForegroundColor Yellow
    $proc = Start-Process msiexec.exe -ArgumentList "/i `"$($msi.FullName)`" /quiet /norestart /l*v `"$log`"" -Wait -PassThru
    if ($proc.ExitCode -eq 0 -or $proc.ExitCode -eq 3010) {
        Write-Host "[OK]  $id installed (exit $($proc.ExitCode))" -ForegroundColor Green
    } else {
        Write-Warning "[FAIL] $id msiexec exit $($proc.ExitCode) — see $log"
        $failures += $id
    }
}

Write-Host ""
if ($failures.Count -eq 0) {
    Write-Host "All packages installed. Open a new shell to pick up PATH changes." -ForegroundColor Green
} else {
    Write-Host "Failed: $($failures -join ', ')" -ForegroundColor Red
    exit 1
}
