<#
.SYNOPSIS
    Standalone Miniconda3 installer for Windows.
.DESCRIPTION
    Downloads and installs Miniconda3 (Python 3.13) silently.
    Idempotent: skips if miniconda3 already exists at $HOME.
    Also adds conda to current session PATH.
.PARAMETER Force
    Force re-installation even if miniconda3 already exists.
.EXAMPLE
    .\install_miniconda_win.ps1
    .\install_miniconda_win.ps1 -Force
#>
[CmdletBinding()]
param([switch]$Force)

$ErrorActionPreference = "Stop"

$condaPath = Join-Path $HOME "miniconda3"
$minicondaUrl = "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe"
$minicondaExe = Join-Path $env:TEMP "Miniconda3-latest-Win.exe"

if (-not $Force -and (Test-Path $condaPath)) {
    Write-Host "[SKIP] Miniconda3 already installed at $condaPath" -ForegroundColor DarkGray
    Write-Host "[  ] Run with -Force to reinstall." -ForegroundColor DarkGray
    return
}

Write-Host "[INSTALL] Miniconda3 (Python 3.13) → $condaPath" -ForegroundColor Cyan

# Download if not present
if (-not (Test-Path $minicondaExe)) {
    Write-Host "[  ] Downloading from $minicondaUrl ..." -ForegroundColor DarkGray
    $client = [System.Net.Http.HttpClient]::new()
    $client.DefaultRequestHeaders.Add("User-Agent", "Bootstrap/1.0")
    $bytes = $client.GetByteArrayAsync($minicondaUrl).GetAwaiter().GetResult()
    [System.IO.File]::WriteAllBytes($minicondaExe, $bytes)
    Write-Host "[OK]  Downloaded $(('{0:N2}' -f ($bytes.Length / 1MB))) MB" -ForegroundColor Green
} else {
    Write-Host "[OK]  Download already cached" -ForegroundColor DarkGray
}

# Install
Write-Host "[  ] Installing silently..." -ForegroundColor DarkGray
$proc = Start-Process -FilePath $minicondaExe -ArgumentList @("/S", "/D=$condaPath") -Wait -PassThru
Remove-Item $minicondaExe -Force -ErrorAction SilentlyContinue

if ($proc.ExitCode -eq 0) {
    Write-Host "[OK]  Miniconda3 installed at $condaPath" -ForegroundColor Green
} else {
    Write-Error "Installation failed with exit code $($proc.ExitCode)"
}

# Add to current session PATH
$condaScripts = Join-Path $condaPath "Scripts"
$condaCondabin = Join-Path $condaPath "condabin"
$currentPath = $env:PATH -split ';'

if ($condaScripts -notin $currentPath) {
    $env:PATH = "$condaScripts;$condaCondabin;$env:PATH"
    Write-Host "[OK]  Added to current session PATH" -ForegroundColor Green
}

Write-Host ""
Write-Host "[DONE] Miniconda3 installation complete." -ForegroundColor Cyan
Write-Host "[  ] To use in new sessions, add to your $PROFILE." -ForegroundColor DarkGray
