# bootstrap

Idempotent machine bootstrap for my dev machines (Strix Halo — Ryzen
AI MAX+ 395). Everything checks before it acts, so re-running is safe.

## Layout

| Path | What |
|---|---|
| `runme.sh`, `install_miniconda.sh` | Linux bootstrap |
| `windows/runme.ps1` | Windows bootstrap (7 phases, below) |
| `windows/install_miniconda_win.ps1` | Standalone Miniconda installer for Windows |
| `windows/vcsh.ps1` | vcsh dotfile-manager wrapper, deployed by Phase 4 |
| `windows/install_msi_elevated.ps1` | Elevated installer for the Machine-scope MSI packages (see below) |
| `verify.ps1` | Post-bootstrap verification checklist (Windows) |

## Windows bootstrap

```powershell
# Desktop session, regular shell is fine for Phases 1–4 and 6.
.\windows\runme.ps1

# Phase 5 (WSL2/Docker) needs elevation and usually a reboot:
# run the whole script elevated, or skip Phase 5 and do it later.
.\windows\runme.ps1 -SkipWslDocker

# Afterwards, in a FRESH shell:
.\verify.ps1
```

Phases: **1** core CLI tools via winget (Git, GitHub CLI, PowerShell 7,
ripgrep, Oh-My-Posh, uutils coreutils, dos2unix, jq, Unison, act, WiX
CLI; plus Rust and Node.js 24, installed unconditionally — the script
never prompts, so it is safe over SSH) · **1.5** Oh-My-Posh
`onehalf.minimal` theme, written to *both* the Windows PowerShell 5.1
and PowerShell 7 profiles · **2** Miniconda3 · **3** Python tools via
pip (ruff, pre-commit, mypy, pylint, black) · **4** vcsh.ps1 deployed
to `~/.local/bin` and sourced from both profiles, then the
**llm-dotfiles** repo is cloned via vcsh (the Lemonade model
registry, recipe options, and agent configs; the repo is private, so
the clone needs working git credentials for GitHub and only warns
if it cannot complete) · **4.5** Windows user preferences carried
over from the desktop (DESKTOP-VS07P9J), approved item by item —
currently dark mode for apps and system, Explorer showing
hidden files and file extensions, and the Windows Inverted
(large) cursor scheme · **5** WSL2 +
Ubuntu 24.04 + Docker Engine inside WSL (native Docker Desktop is
uninstalled first) · **6** verification checklist (minimum-version
comparisons, not pins).

Each run writes a transcript to `~/bootstrap-run-<timestamp>.log`.

## MSI packages and elevation — read this before running over SSH

Three Phase 1 packages ship **Machine-scope MSIs**: GitHub CLI,
Node.js 24 and WiX Toolset CLI. Machine MSIs cannot install from the
contexts the bootstrap is often launched from:

- **Over SSH** (session 0): msiexec fails with error **1601**,
  "The Windows Installer Service could not be accessed".
- **Unelevated interactive session**: error **1603**
  (insufficient privileges for a machine-scope install).

Per-user MSIs and exe/zip installers are unaffected — everything else
in Phase 1 installs fine over SSH. When Phase 1 reports failures for
the three packages above, finish the job from an **elevated** shell
on the desktop:

```powershell
.\windows\install_msi_elevated.ps1
```

It downloads the exact installers winget would use and installs them
with per-package logs. (On NFORM this recovery was first done by
running the MSIs inside the logged-on user's session via one-shot
scheduled tasks; the per-user Lemonade MSI installed that way, but
Machine MSIs still failed 1603 until run elevated.)

## Field notes — first live run (NFORM, 2026-12-04/05)

The Windows script was first run end-to-end on the NFORM Z13. Bugs
found and fixed, each marked `FIELD FIX` in the source:

1. **Phase 3 never installed anything**: `$pipCmd` was set to the
   conda `python.exe` and then executed as `python.exe show/install
   <tool>` — Python, not pip. Now driven as `python -m pip`.
2. **Phase 3 died on first run under Windows PowerShell 5.1**: pip's
   routine `WARNING: Package(s) not found` on stderr became a
   terminating `NativeCommandError` under
   `$ErrorActionPreference = "Stop"`. Phase 3 now runs with
   `Continue` and checks `$LASTEXITCODE` explicitly.
3. **Phase 1 optional packages blocked non-interactive runs** on a
   `Read-Host` prompt, and their "already installed" pre-check
   matched display names against PATH entries (never true). They now
   install unconditionally and idempotently.
4. **Phase 5 would uninstall a Docker Desktop that wasn't there**:
   any `winget list` output, including the not-found table, counted
   as "installed". Detection now requires exit code 0 and the
   package id in the output. Phase 5 also skips cleanly when the
   shell isn't elevated, instead of failing obscurely.
5. **Phase 6 false failures**: version checks matched pinned
   substrings, so newer installs (Git 2.56 vs pin "2.52", ripgrep 16
   vs "15", oh-my-posh 33 vs "28.3") reported FAIL; the PowerShell 7
   check read `$PSVersionTable` from the *hosting* 5.1 shell and
   could never pass; the Miniconda pin ("3.13") predates current
   Miniconda shipping Python 3.14. All checks are now
   minimum-version comparisons, and `verify.ps1` uses matching
   version ranges.
6. **Stale session PATH**: the installing session never sees PATH
   entries added by winget, causing false "not found" results later
   in the run. The script rebuilds the session PATH from the
   registry after Phase 1 and before Phase 6. (Still open a fresh
   shell after the run.)
7. **Profile lines went only to the hosting shell's profile**, so
   pwsh started without the Oh-My-Posh prompt or vcsh. Both lines
   are now written to the 5.1 and 7 profile files.
8. **GnuWin32.UnZip removed**: its installer hangs forever on an
   invisible prompt in non-interactive sessions (it hung two runs
   and had to be killed). `Expand-Archive` and uutils cover the need.
9. `verify.ps1` assigned to `$matches`, a PowerShell automatic
   variable — renamed to `$isMatch`.

## Notes

- The scripts are UTF-8 with BOM so Windows PowerShell 5.1 parses
  the box-drawing characters and ✓ marks correctly.
- No Go installation, no conda env creation, no `~/src` repo cloning
  — by design.
