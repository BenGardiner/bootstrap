<#
.SYNOPSIS
    Windows bootstrap script — full development toolchain setup.
.DESCRIPTION
    7-phase idempotent bootstrap for Strix Halo (Ryzen AI MAX+ 395):
      Phase 1  ─ Install core CLI via winget
      Phase 1.5 ─ Oh-My-Posh prompt setup (onehalf.minimal)
      Phase 2  ─ Install Miniconda3
      Phase 3  ─ Install Python tools (ruff, pre-commit, mypy, pylint, black)
      Phase 4  ─ Deploy vcsh.ps1 (list, init, clone, status, commit, push)
      Phase 4.5 ─ Windows user preferences (from the desktop, DESKTOP-VS07P9J)
      Phase 5  ─ Docker via WSL2 (uninstall native Docker Desktop → WSL2 Engine)
      Phase 6  ─ Final verification checklist
.PARAMETER SkipWslDocker
    Skip Phase 5 (WSL2/Docker). Use when a reboot is pending or WSL is
    managed separately; Phase 5 can be run later from an elevated shell.
.NOTES
    - Idempotent: every step checks existence before acting.
    - No Go installation, no conda env creation, no ~/src/ repo cloning.
    - Non-interactive: safe to run over SSH — nothing prompts. Optional
      packages (Rust, Node.js) always install; see README.
    - Run from a desktop session when possible. Machine-scope MSI
      packages (GitHub CLI, Node.js, WiX) fail over SSH with error
      1601 and fail unelevated with 1603; if Phase 1 reports failures
      for them, run install_msi_elevated.ps1 from an elevated shell
      afterwards (see README, "MSI packages and elevation").
    - Lessons from the first live run (NFORM, 2026-12-04/05) are marked
      with "FIELD FIX" comments.
#>
[CmdletBinding()]
param(
    [switch]$SkipWslDocker
)

$ErrorActionPreference = "Stop"

# FIELD FIX: keep a transcript — the first live run had to be diagnosed
# from ad-hoc redirected logs.
try {
    $transcriptPath = Join-Path $HOME ("bootstrap-run-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
    Start-Transcript -Path $transcriptPath -ErrorAction SilentlyContinue | Out-Null
} catch { }

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Windows Bootstrap — Strix Halo Setup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

# FIELD FIX: winget installs update the machine/user PATH in the
# registry, but the session that ran the install never sees the new
# entries — later phases then report false "not found" failures.
# Rebuild the session PATH from the registry when needed.
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ─────────────────────────────────────────
# Phase 1: Install core CLI via winget
# ─────────────────────────────────────────
Write-Host "[Phase 1] Core CLI tools via winget" -ForegroundColor Cyan

$script:WingetFailures = @()

function Install-WingetPackage {
    param([Parameter(Mandatory = $true)][string]$Id, [string]$Name = "")
    $pkgName = if ($Name) { $Name } else { $Id }
    $installed = winget list --id $Id -e --accept-source-agreements 2>$null
    if ($LASTEXITCODE -eq 0 -and ($installed | Select-String -SimpleMatch $Id)) {
        Write-Host "[OK]  $pkgName already installed" -ForegroundColor DarkGray
        return
    }
    Write-Host "[INSTALL] $pkgName ($Id)" -ForegroundColor Yellow
    winget install --id $Id -e --accept-package-agreements --accept-source-agreements 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK]  $pkgName installed successfully" -ForegroundColor Green
    } else {
        Write-Warning "[WARN] $pkgName installation returned non-zero exit code ($LASTEXITCODE)"
        $script:WingetFailures += $Id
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
    # FIELD FIX: GnuWin32.UnZip removed. Its installer hangs forever on
    # an invisible prompt in non-interactive sessions (it hung both
    # NFORM runs and had to be killed). Expand-Archive and uutils
    # coreutils cover the need.
)

foreach ($pkg in $packages) {
    Install-WingetPackage -Id $pkg.Id -Name $pkg.Name
}

# Optional packages. FIELD FIX: the original used Read-Host, which
# blocks forever in a non-interactive (SSH) session, and its
# "already installed" pre-check matched display names against PATH
# entries, which can never match. Both tools are wanted on the dev
# machines, so they install unconditionally (idempotently).
Write-Host ""
Write-Host "[Phase 1] Optional packages" -ForegroundColor Cyan
$optional = @(
    @{ Id = "Rustlang.Rustup"; Name = "Rust (rustup)" }
    @{ Id = "OpenJS.NodeJS.24"; Name = "Node.js 24" }
)
foreach ($pkg in $optional) {
    Install-WingetPackage -Id $pkg.Id -Name $pkg.Name
}

Update-SessionPath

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

# FIELD FIX: profile lines must land in BOTH profile files — the
# Windows PowerShell 5.1 profile (Documents\WindowsPowerShell) and the
# PowerShell 7 profile (Documents\PowerShell). Writing only to the
# hosting shell's $PROFILE left pwsh without the prompt (and vcsh).
function Add-ProfileLine {
    param([Parameter(Mandatory = $true)][string]$Line, [Parameter(Mandatory = $true)][string]$Pattern)
    $documents = [Environment]::GetFolderPath("MyDocuments")
    $profiles = @(
        (Join-Path $documents "WindowsPowerShell\Microsoft.PowerShell_profile.ps1"),
        (Join-Path $documents "PowerShell\Microsoft.PowerShell_profile.ps1")
    )
    foreach ($profilePath in $profiles) {
        $profileDir = Split-Path -Parent $profilePath
        if (-not (Test-Path $profileDir)) {
            New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
        }
        if (-not (Test-Path $profilePath)) {
            New-Item -ItemType File -Path $profilePath -Force | Out-Null
        }
        if (-not (Select-String -Path $profilePath -SimpleMatch $Pattern -Quiet)) {
            Add-Content -Path $profilePath -Value "`n$Line"
            Write-Host "[OK]  Profile line added to $profilePath" -ForegroundColor Green
        } else {
            Write-Host "[OK]  Profile line already in $profilePath" -ForegroundColor DarkGray
        }
    }
}

$loadLine = "oh-my-posh init --config 'onehalf.minimal' pwsh | Invoke-Expression"
Add-ProfileLine -Line $loadLine -Pattern "oh-my-posh"

# ─────────────────────────────────────────
# Phase 2: Miniconda3 install
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 2] Miniconda3" -ForegroundColor Cyan

$condaPath = Join-Path $HOME "miniconda3"
if (Test-Path $condaPath) {
    Write-Host "[SKIP] Miniconda3 already installed at $condaPath" -ForegroundColor DarkGray
} else {
    Write-Host "[INSTALL] Downloading and installing Miniconda3..." -ForegroundColor Yellow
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
    # FIELD FIX (two bugs):
    # 1. The original set $pipCmd to the conda python.exe and then ran
    #    `python.exe show/install <tool>` — Python itself, not pip — so
    #    the tools silently never installed. Drive pip as a module.
    # 2. pip writes WARNING lines to stderr in normal operation (e.g.
    #    "Package(s) not found" from `pip show`). Under Windows
    #    PowerShell 5.1 with $ErrorActionPreference="Stop" that stderr
    #    becomes a terminating NativeCommandError and killed the first
    #    NFORM run at the first `pip show`. This phase checks
    #    $LASTEXITCODE explicitly, so it runs with EAP=Continue.
    $phase3PrevEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $useModulePip = $pythonCmd -like "*python.exe"
    function Invoke-BootstrapPip {
        if ($useModulePip) { & $pythonCmd -m pip @args } else { & pip3 @args }
    }
    Write-Host "[  ] Checking pip..." -ForegroundColor DarkGray
    Invoke-BootstrapPip --version
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK]  pip available" -ForegroundColor Green
        $tools = @("ruff", "pre-commit", "mypy", "pylint", "black")
        foreach ($tool in $tools) {
            $check = Invoke-BootstrapPip show $tool 2>$null | Select-String "Name:"
            if ($check) {
                Write-Host "[OK]  $tool already installed" -ForegroundColor DarkGray
            } else {
                Write-Host "[INSTALL] $tool ..." -ForegroundColor Yellow
                Invoke-BootstrapPip install $tool
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "[OK]  $tool installed" -ForegroundColor Green
                }
            }
        }
    }
    $ErrorActionPreference = $phase3PrevEAP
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

$vcshLoadLine = '. "$HOME\.local\bin\vcsh.ps1"'
Add-ProfileLine -Line $vcshLoadLine -Pattern "vcsh.ps1"

# USER DECISION 2026-12-05: llm-dotfiles belongs in the bootstrap.
# Clone it via the wrapper just deployed (the wrapper skips the clone
# when the repo already exists). The repo is private, so on a fresh
# machine this needs working git credentials for GitHub; a failure
# here warns and the bootstrap continues — clone it by hand later
# with: vcsh clone https://github.com/BenGardiner/llm-dotfiles.git llm-dotfiles
if (Test-Path $vcshDst) {
    . $vcshDst
    try {
        vcsh clone https://github.com/BenGardiner/llm-dotfiles.git llm-dotfiles
    } catch {
        Write-Warning "[WARN] llm-dotfiles clone failed: $($_.Exception.Message)"
        Write-Warning "        Check git credentials for GitHub, then run: vcsh clone https://github.com/BenGardiner/llm-dotfiles.git llm-dotfiles"
    }
}

# ─────────────────────────────────────────
# Phase 4.5: Windows user preferences
# ─────────────────────────────────────────
# Preferences carried over from the user's desktop (DESKTOP-VS07P9J,
# Windows 10), read live 2026-12-05 and approved item by item.
# Per-user registry only — no elevation needed. Apps pick most of
# these up on next launch; all are in force after the next logon.
Write-Host ""
Write-Host "[Phase 4.5] Windows user preferences" -ForegroundColor Cyan

# Dark mode for apps and system (desktop: both 0; stock default is 1)
$personalizeKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
Set-ItemProperty -Path $personalizeKey -Name AppsUseLightTheme -Value 0 -Type DWord
Set-ItemProperty -Path $personalizeKey -Name SystemUsesLightTheme -Value 0 -Type DWord
Write-Host "[OK]  Dark mode (apps + system)" -ForegroundColor Green

# Explorer: show hidden files and file extensions (desktop: Hidden=1,
# HideFileExt=0; stock defaults hide both)
$explorerKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
Set-ItemProperty -Path $explorerKey -Name Hidden -Value 1 -Type DWord
Set-ItemProperty -Path $explorerKey -Name HideFileExt -Value 0 -Type DWord
Write-Host "[OK]  Explorer shows hidden files and file extensions" -ForegroundColor Green

# Cursor scheme: Windows Inverted (large) — the desktop's exact role
# files (the *_im.cur set in C:\Windows\Cursors) and base size 32.
$cursorKey = "HKCU:\Control Panel\Cursors"
$cursorScheme = [ordered]@{
    Arrow       = "C:\WINDOWS\cursors\arrow_im.cur"
    Help        = "C:\WINDOWS\cursors\help_im.cur"
    AppStarting = "C:\WINDOWS\cursors\wait_im.cur"
    Wait        = "C:\WINDOWS\cursors\busy_im.cur"
    Crosshair   = "C:\WINDOWS\cursors\cross_im.cur"
    IBeam       = "C:\WINDOWS\cursors\beam_im.cur"
    NWPen       = "C:\WINDOWS\cursors\pen_im.cur"
    No          = "C:\WINDOWS\cursors\no_im.cur"
    SizeNS      = "C:\WINDOWS\cursors\size4_im.cur"
    SizeWE      = "C:\WINDOWS\cursors\size3_im.cur"
    SizeNWSE    = "C:\WINDOWS\cursors\size2_im.cur"
    SizeNESW    = "C:\WINDOWS\cursors\size1_im.cur"
    SizeAll     = "C:\WINDOWS\cursors\move_im.cur"
    UpArrow     = "C:\WINDOWS\cursors\up_im.cur"
    Hand        = "C:\WINDOWS\cursors\aero_link_im.cur"
}
foreach ($cursorName in $cursorScheme.Keys) {
    Set-ItemProperty -Path $cursorKey -Name $cursorName -Value $cursorScheme[$cursorName] -Type String
}
Set-ItemProperty -Path $cursorKey -Name CursorBaseSize -Value 32 -Type DWord
Set-Item -Path $cursorKey -Value "Windows Inverted (large)"
Write-Host "[OK]  Cursor scheme: Windows Inverted (large)" -ForegroundColor Green

# ─────────────────────────────────────────
# Phase 5: Docker via WSL2
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 5] Docker via WSL2 (Ubuntu 24.04 LTS)" -ForegroundColor Cyan

if ($SkipWslDocker) {
    Write-Host "[SKIP] Phase 5 skipped (-SkipWslDocker). Re-run without the switch from an elevated shell." -ForegroundColor Yellow
} elseif (-not (Test-IsAdmin)) {
    # FIELD FIX: WSL feature changes need elevation; the original ran
    # them anyway and failed obscurely. Say so up front instead.
    Write-Host "[SKIP] Phase 5 needs an elevated (admin) shell — WSL changes are system-level." -ForegroundColor Yellow
    Write-Host "        Re-run from an elevated shell to complete Phase 5." -ForegroundColor Yellow
} else {
    # FIELD FIX: the original treated ANY `winget list` output
    # (including the "not found" table) as "Docker Desktop installed"
    # and would uninstall a package that was never there. Require a
    # zero exit code AND the package id in the output.
    $dockerDesktopList = winget list --id Docker.DockerDesktop -e --accept-source-agreements 2>$null
    if ($LASTEXITCODE -eq 0 -and ($dockerDesktopList | Select-String -SimpleMatch "Docker.DockerDesktop")) {
        Write-Host "[WARN] Native Docker Desktop is installed. Uninstalling for WSL2 setup..." -ForegroundColor Yellow
        winget uninstall --id Docker.DockerDesktop --accept-source-agreements 2>&1
        Write-Host "[OK]  Docker Desktop uninstalled" -ForegroundColor Green
    } else {
        Write-Host "[OK]  Docker Desktop not installed (nothing to uninstall)" -ForegroundColor DarkGray
    }

    # Ensure WSL2 is enabled. FIELD FIX: the original status test was
    # malformed (`{ wsl --status 2>&1 -ne $null }` in the checklist and
    # a localized-string match here); the exit code is the reliable
    # signal.
    Write-Host "[  ] Checking WSL2..." -ForegroundColor DarkGray
    $null = wsl --status 2>&1
    if ($LASTEXITCODE -eq 0) {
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
}

# ─────────────────────────────────────────
# Phase 6: Verification checklist
# ─────────────────────────────────────────
Write-Host ""
Write-Host "[Phase 6] Verification checklist" -ForegroundColor Cyan
Write-Host ""

Update-SessionPath

# FIELD FIX: the original checks matched pinned version SUBSTRINGS
# ("2.52", "28.3"), so any newer install reported FAIL — the first
# live run "failed" Git 2.56, ripgrep 16 and oh-my-posh 33.4.2, all
# correctly installed. Checks are now minimum-version comparisons;
# $null MinVersion means "any output = present". The PowerShell 7
# check must invoke pwsh itself — $PSVersionTable reports the
# HOSTING shell (5.1), so the original check could never pass.
function Get-FirstVersion {
    param([string]$Text)
    if ($Text -match '(\d+)\.(\d+)(?:\.(\d+))?') {
        $patch = if ($Matches[3]) { [int]$Matches[3] } else { 0 }
        return [version]::new([int]$Matches[1], [int]$Matches[2], $patch)
    }
    return $null
}

$checks = @(
    @{ Name = "Git"; Cmd = { git --version }; MinVersion = [version]"2.52.0" },
    @{ Name = "GitHub CLI"; Cmd = { gh --version }; MinVersion = $null },
    @{ Name = "PowerShell 7"; Cmd = { pwsh --version }; MinVersion = [version]"7.0.0" },
    @{ Name = "RipGrep"; Cmd = { rg --version }; MinVersion = [version]"15.1.0" },
    @{ Name = "Oh-My-Posh"; Cmd = { oh-my-posh version }; MinVersion = [version]"28.3.0" },
    @{ Name = "Miniconda3"; Cmd = { & $condaPath\python.exe --version }; MinVersion = [version]"3.13.0" },
    @{ Name = "ruff"; Cmd = { & $condaPath\Scripts\ruff.exe --version }; MinVersion = $null },
    @{ Name = "pre-commit"; Cmd = { & $condaPath\Scripts\pre-commit.exe --version }; MinVersion = $null },
    @{ Name = "mypy"; Cmd = { & $condaPath\Scripts\mypy.exe --version }; MinVersion = $null },
    @{ Name = "pylint"; Cmd = { & $condaPath\Scripts\pylint.exe --version }; MinVersion = $null },
    @{ Name = "black"; Cmd = { & $condaPath\Scripts\black.exe --version }; MinVersion = $null },
    @{ Name = "vcsh.ps1"; Cmd = { Test-Path (Join-Path $HOME ".local\bin\vcsh.ps1") }; MinVersion = $null }
)
if (-not $SkipWslDocker) {
    $checks += @{ Name = "WSL2"; Cmd = { wsl --status }; MinVersion = $null }
    $checks += @{ Name = "Docker (WSL2)"; Cmd = { wsl -d Ubuntu-24.04 -e bash -c 'docker --version' }; MinVersion = $null }
}

$allPass = $true
foreach ($check in $checks) {
    try {
        $result = & $check.Cmd 2>&1 | Select-Object -First 1
        $pass = $false
        if ($null -ne $result -and "$result" -ne "") {
            if ($check.MinVersion) {
                $found = Get-FirstVersion "$result"
                $pass = $null -ne $found -and $found -ge $check.MinVersion
            } else {
                $pass = $true
            }
        }
        if ($pass) {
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

if ($script:WingetFailures.Count -gt 0) {
    Write-Host ""
    Write-Host "Some winget packages failed to install: $($script:WingetFailures -join ', ')" -ForegroundColor Yellow
    Write-Host "Machine-scope MSI packages (GitHub CLI, Node.js, WiX) fail over SSH (error 1601)" -ForegroundColor Yellow
    Write-Host "and unelevated (error 1603). From an ELEVATED shell, run:" -ForegroundColor Yellow
    Write-Host "    .\windows\install_msi_elevated.ps1" -ForegroundColor Yellow
    Write-Host "to download and install the failed packages with elevation." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "[DONE] Bootstrap complete. Open a new shell to pick up PATH and profile changes." -ForegroundColor Cyan
try { Stop-Transcript | Out-Null } catch { }
