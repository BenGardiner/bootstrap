<#
.SYNOPSIS
    Windows bootstrap script — full development toolchain setup.
.DESCRIPTION
    7-phase idempotent bootstrap for Strix Halo (Ryzen AI MAX+ 395):
      Phase 1  ─ Install core CLI via winget
      Phase 1.5 ─ Oh-My-Posh prompt setup (onehalf.minimal)
      Phase 2  ─ Install Miniconda3 (py313)
      Phase 3  ─ Install Python tools (ruff, pre-commit, mypy, pylint, black)
      Phase 4  ─ Deploy vcsh.ps1 (list, init, clone, status, commit, push)
      Phase 5  ─ Docker via WSL2 (uninstall native Docker Desktop → WSL2 Engine)
      Phase 6  ─ Final verification checklist
.NOTES
    - Idempotent: every step checks existence before acting.
    - No Go installation, no conda env creation, no ~/src/ repo cloning.
#>

$ErrorActionPreference = "Stop"
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Windows Bootstrap — Strix Halo Setup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────
# Phase 1: Install core CLI via winget
# ─────────────────────────────────────────
Write-Host "[Phase 1] Core CLI tools via winget" -ForegroundColor Cyan

function Install-WingetPackage {
    param([Parameter(Mandatory = $true)][string]$Id, [string]$Name = "")
    $pkgName = if ($Name) { $Name } else { $Id }
    $installed = winget list --id $Id -e --accept-source-agreements 2>$null
    if ($LASTEXITCODE -eq 0 -and ($installed | Select-String -SimpleMatch $Id)) {
        Write-Host "[OK]  $pkgName already installed" -ForegroundColor DarkGray
        return
    }
    Write-Host "[INSTALL] $pkgName ($Id)" -ForegroundColor Yellow
    winget install --id $Id -e --accept-package-agreements --accept-source-agreements --accept-source-agreements 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK]  $pkgName installed successfully" -ForegroundColor Green
    } else {
        Write-Warning "[WARN] $pkgName installation returned non-zero exit code ($LASTEXITCODE)"
    }
}

$packages = @(
    @{ Id = "Git.Git"; Name = "Git" }
    @{ Id = "GitHub.cli"; Name = "GitHub CLI" }
    @{ Id = "Microsoft.PowerShell"; Name = "PowerShell 7" }
    @{ Id = "BurntSushi.ripgrep.MSVC"; Name = "RipGrep MSVC" }
    @{ Id = "JanDeDobbeleer.OhMyPosh"; Name = "Oh-My-Posh" }
    @{ Id = "uutils.coreutils"; Name = "Coreutils (uutils)" }
    @{ Id = "waterlan.dos2unix"; Name = "dos2unix" }
    @{ Id = "jqlang.jq"; Name = "jq" }
    @{ Id = "bcpierce00.unison"; Name = "Unison" }
    @{ Id = "nektos.act"; Name = "Nektos/act" }
    @{ Id = "WiXToolset.WiXCLI"; Name = "WiX Toolset CLI" }
    @{ Id = "GnuWin32.UnZip"; Name = "UnZip 5.51" }
)

foreach ($pkg in $packages) {
    Install-WingetPackage -Id $pkg.Id -Name $pkg.Name
}

# Optional packages (install if detected as desired)
Write-Host ""
Write-Host "[Phase 1] Optional packages" -ForegroundColor Cyan
$optional = @(
    @{ Id = "Rustlang.Rustup"; Name = "Rust (rustup)" }
    @{ Id = "OpenJS.NodeJS.24"; Name = "Node.js 24" }
)
foreach ($pkg in $optional) {
    $alreadyInstalled = $env:Path -split ';' | Where-Object { $_ -match $pkg.Name -or $_.Contains($pkg.Id) }
    if ($alreadyInstalled) {
        Write-Host "[SKIP] $pkg.Name already available in PATH" -ForegroundColor DarkGray
    } else {
        $answer = Read-Host "[INSTALL] Install $($pkg.Name)? (y/N)"
        if ($answer -match '^[Yy]') {
            Install-WingetPackage -Id $pkg.Id -Name $pkg.Name
        } else {
            Write-Host "[SKIP] $pkg.Name (skipped by user)" -ForegroundColor DarkGray
        }
    }
}

# ─────────────────────────────────────────
# Phase 1.5: Oh-My-Posh prompt setup
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 1.5] Oh-My-Posh prompt (onehalf.minimal)" -ForegroundColor Cyan

$poshVersion = oh-my-posh version 2>$null
if (-not $poshVersion) {
    Write-Host "[SKIP] oh-my-posh not found (did not install in Phase 1?)" -ForegroundColor Yellow
    Write-Host "        Re-run Phase 1 to install JanDeDobbeleer.OhMyPosh." -ForegroundColor Yellow
} else {
    Write-Host "[OK]  oh-my-posh version $poshVersion detected" -ForegroundColor Green
    $themeCheck = oh-my-posh debug --config onehalf.minimal 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "[WARN] Theme 'onehalf.minimal' not found — consider upgrading oh-my-posh"
    } else {
        Write-Host "[OK]  Theme 'onehalf.minimal' verified" -ForegroundColor Green
    }
}

# Ensure prompt is in $PROFILE
$loadLine = "oh-my-posh init --config 'onehalf.minimal' pwsh | Invoke-Expression"
$profileDir = Split-Path -Parent $PROFILE
if (-not (Test-Path $profileDir)) {
    New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
}
if (-not (Test-Path $PROFILE)) {
    New-Item -ItemType File -Path $PROFILE -Force | Out-Null
}
if (-not (Select-String -Path $PROFILE -SimpleMatch "oh-my-posh" -Quiet)) {
    Add-Content -Path $PROFILE -Value "`n$loadLine"
    Write-Host "[OK]  Oh-My-Posh prompt added to $PROFILE" -ForegroundColor Green
} else {
    Write-Host "[OK]  Oh-My-Posh already configured in $PROFILE" -ForegroundColor DarkGray
}

# ─────────────────────────────────────────
# Phase 2: Miniconda3 install
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 2] Miniconda3 (Python 3.13)" -ForegroundColor Cyan

$condaPath = Join-Path $HOME "miniconda3"
if (Test-Path $condaPath) {
    Write-Host "[SKIP] Miniconda3 already installed at $condaPath" -ForegroundColor DarkGray
} else {
    Write-Host "[INSTALL] Downloading and installing Miniconda3..." -ForegroundColor Yellow
    $minicondaScript = Join-Path $env:TEMP "miniconda.ps1"
    $minicondaUrl = "https://repo.anaconda.com/miniconda/Miniconda3-latest-Windows-x86_64.exe"
    $minicondaExe = Join-Path $env:TEMP "Miniconda3-latest.exe"

    if (-not (Test-Path $minicondaExe)) {
        Write-Host "[  ] Downloading from $minicondaUrl ..." -ForegroundColor DarkGray
        Invoke-WebRequest -Uri $minicondaUrl -OutFile $minicondaExe -UseBasicParsing
        Write-Host "[OK]  Downloaded $(("{0:N2}" -f ((Get-Item $minicondaExe).Length / 1MB))) MB" -ForegroundColor Green
    }

    Write-Host "[  ] Installing silently to $condaPath ..." -ForegroundColor DarkGray
    Start-Process -FilePath $minicondaExe -ArgumentList @("/S", "/D=$condaPath") -Wait
    Remove-Item $minicondaExe -Force -ErrorAction SilentlyContinue
    Write-Host "[OK]  Miniconda3 installed at $condaPath" -ForegroundColor Green
}

# Add conda to PATH for this session
$condaBin = Join-Path $condaPath "Scripts"
$condaCondabin = Join-Path $condaPath "condabin"
if ($env:Path -notlike "*$condaBin*" -and (Test-Path $condaBin)) {
    $env:PATH = "$condaBin;$condaCondabin;$env:PATH"
    Write-Host "[OK]  Conda added to current PATH" -ForegroundColor Green
}

# ─────────────────────────────────────────
# Phase 3: Python tools
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 3] Python toolchain (ruff, pre-commit, mypy, pylint, black)" -ForegroundColor Cyan

$pythonCmd = if (Get-Command conda -ErrorAction SilentlyContinue) {
    Join-Path $condaPath "python.exe"
} elseif (Get-Command python3 -ErrorAction SilentlyContinue) {
    "python3"
} elseif (Get-Command python -ErrorAction SilentlyContinue) {
    "python"
} else {
    $null
}

if ($pythonCmd) {
    $pipCmd = if ($pythonCmd -like "python.exe") { $pythonCmd } else { "pip3" }
    Write-Host "[  ] Checking pip..." -ForegroundColor DarkGray
    & $pipCmd --version
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK]  pip available" -ForegroundColor Green
        $tools = @("ruff", "pre-commit", "mypy", "pylint", "black")
        foreach ($tool in $tools) {
            $check = & $pipCmd show $tool 2>$null | Select-String "Name:"
            if ($check) {
                Write-Host "[OK]  $tool already installed" -ForegroundColor DarkGray
            } else {
                Write-Host "[INSTALL] $tool ..." -ForegroundColor Yellow
                & $pipCmd install $tool
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "[OK]  $tool installed" -ForegroundColor Green
                }
            }
        }
    }
} else {
    Write-Host "[SKIP] No Python found — install Miniconda3 first (Phase 2)" -ForegroundColor Yellow
}

# ─────────────────────────────────────────
# Phase 4: Deploy vcsh.ps1
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 4] Deploy vcsh.ps1 wrapper" -ForegroundColor Cyan

$vcshSrc = Join-Path $PSScriptRoot "vcsh.ps1"
$localBin = Join-Path $HOME ".local\bin"
New-Item -ItemType Directory -Path $localBin -Force | Out-Null
$vcshDst = Join-Path $localBin "vcsh.ps1"

if (Test-Path $vcshSrc) {
    Copy-Item -Path $vcshSrc -Destination $vcshDst -Force
    Write-Host "[OK]  vcsh.ps1 deployed to $vcshDst" -ForegroundColor Green
} else {
    Write-Warning "[FAIL] vcsh.ps1 source not found at $vcshSrc"
    Write-Warning "        Run this script from the bootstrap directory or copy vcsh.ps1 manually."
}

# Ensure vcsh is sourced in $PROFILE
$vcshLoadLine = '. "$HOME\.local\bin\vcsh.ps1"'
if (-not (Select-String -Path $PROFILE -SimpleMatch "vcsh.ps1" -Quiet)) {
    Add-Content -Path $PROFILE -Value "`n$vcshLoadLine"
    Write-Host "[OK]  vcsh.ps1 source line added to $PROFILE" -ForegroundColor Green
} else {
    Write-Host "[OK]  vcsh.ps1 already in $PROFILE" -ForegroundColor DarkGray
}

# ─────────────────────────────────────────
# Phase 5: Docker via WSL2
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 5] Docker via WSL2 (Ubuntu 24.04 LTS)" -ForegroundColor Cyan

# Check if native Docker Desktop is installed
$dockerDesktopInstalled = winget list --id Docker.DockerDesktop -e --accept-source-agreements 2>$null
if ($dockerDesktopInstalled) {
    Write-Host "[WARN] Native Docker Desktop is installed. Uninstalling for WSL2 setup..." -ForegroundColor Yellow
    winget uninstall --id Docker.DockerDesktop --accept-source-agreements 2>&1
    Write-Host "[OK]  Docker Desktop uninstalled" -ForegroundColor Green
} else {
    Write-Host "[OK]  Docker Desktop not installed (nothing to uninstall)" -ForegroundColor DarkGray
}

# Ensure WSL2 is enabled
Write-Host "[  ] Checking WSL2..." -ForegroundColor DarkGray
$wslAvailable = wsl --status 2>&1
if ($LASTEXITCODE -eq 0 -or $wslAvailable -match "WSL") {
    Write-Host "[OK]  WSL is available" -ForegroundColor Green
} else {
    Write-Host "[INSTALL] Enabling WSL2 ..." -ForegroundColor Yellow
    wsl --install 2>&1
    Write-Host "[OK]  WSL enabled (restart may be required)" -ForegroundColor Green
}

# Ensure Ubuntu 24.04 LTS
$ubuntuInstalled = wsl -l -q 2>&1
if ($ubuntuInstalled -match "Ubuntu-24.04") {
    Write-Host "[OK]  Ubuntu 24.04 LTS already installed" -ForegroundColor Green
} elseif ($ubuntuInstalled -match "Ubuntu") {
    Write-Host "[OK]  An Ubuntu distro is installed (version unknown, may need upgrade to 24.04)" -ForegroundColor Yellow
} else {
    Write-Host "[INSTALL] Installing Ubuntu 24.04 LTS ..." -ForegroundColor Yellow
    wsl --install Ubuntu-24.04 2>&1
    Write-Host "[OK]  Ubuntu 24.04 LTS installed (first run will create your username)" -ForegroundColor Green
}

# Install Docker Engine inside WSL2
Write-Host "[  ] Installing Docker Engine in WSL2..." -ForegroundColor DarkGray
wsl -d Ubuntu-24.04 -e bash -c '
    if command -v docker &>/dev/null; then
        echo "[OK] Docker already installed in WSL2"
    else
        echo "[INSTALL] Installing Docker Engine..."
        curl -fsSL https://get.docker.com | sh
        echo "[OK] Docker Engine installed"
    fi
'

# Add user to docker group
wsl -d Ubuntu-24.04 -e bash -c '
    if id -nG | grep -qw docker; then
        echo "[OK] User already in docker group"
    else
        echo "[INSTALL] Adding user to docker group..."
        sudo usermod -aG docker $USER
        echo "[OK] Added to docker group (requires logout/relogin)"
    fi
'

Write-Host ""
Write-Host "[  ] Docker Engine verification (inside WSL2):" -ForegroundColor Cyan
wsl -d Ubuntu-24.04 -e bash -c 'docker --version && echo "[OK] Docker works"'

# ─────────────────────────────────────────
# Phase 6: Verification checklist
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 6] Verification checklist" -ForegroundColor Cyan
Write-Host ""

$checks = @(
    @{ Name = "Git"; Cmd = { git --version }; MinVer = "2.52" },
    @{ Name = "GitHub CLI"; Cmd = { gh --version }; MinVer = "gh version" },
    @{ Name = "PowerShell 7"; Cmd = { $PSVersionTable.PSVersion.ToString() }; MinVer = "7.6" },
    @{ Name = "RipGrep"; Cmd = { rg --version }; MinVer = "rg 15" },
    @{ Name = "Oh-My-Posh"; Cmd = { oh-my-posh version }; MinVer = "28.3" },
    @{ Name = "Miniconda3"; Cmd = { & $condaPath\python.exe --version }; MinVer = "3.13" },
    @{ Name = "ruff"; Cmd = { & $condaPath\Scripts\ruff.exe --version }; MinVer = "ruff 0" },
    @{ Name = "pre-commit"; Cmd = { & $condaPath\Scripts\pre-commit.exe --version }; MinVer = "pre-commit" },
    @{ Name = "mypy"; Cmd = { & $condaPath\Scripts\mypy.exe --version }; MinVer = "mypy " },
    @{ Name = "vcsh.ps1"; Cmd = { Test-Path (Join-Path $HOME ".local\bin\vcsh.ps1") }; MinVer = $true },
    @{ Name = "Wsl2"; Cmd = { wsl --status 2>&1 -ne $null }; MinVer = $null },
    @{ Name = "Docker (WSL2)"; Cmd = { wsl -d Ubuntu-24.04 -e bash -c 'docker --version' }; MinVer = "Docker version" }
)

$allPass = $true
foreach ($check in $checks) {
    try {
        $result = & $check.Cmd 2>&1 | Select-Object -First 1
        $verMatches = $false
        if ($check.MinVer) {
            $verMatches = $result -match [regex]::Escape($check.MinVer)
        } else {
            $verMatches = $result -ne $null -and $result -ne ""
        }
        if ($verMatches) {
            Write-Host "[PASS] $($check.Name)" -ForegroundColor Green
        } else {
            Write-Host "[FAIL] $($check.Name) — result: $result" -ForegroundColor Red
            $allPass = $false
        }
    } catch {
        Write-Host "[FAIL] $($check.Name) — $($_.Exception.Message)" -ForegroundColor Red
        $allPass = $false
    }
}

Write-Host ""
if ($allPass) {
    Write-Host "========================================" -ForegroundColor Green
    Write-Host "  ALL CHECKS PASSED ✓" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Green
} else {
    Write-Host "========================================" -ForegroundColor Yellow
    Write-Host "  SOME CHECKS FAILED — review above" -ForegroundColor Yellow
    Write-Host "========================================" -ForegroundColor Yellow
}
Write-Host ""
Write-Host "[DONE] Bootstrap complete. Run: source $PROFILE to load new session." -ForegroundColor Cyan
