<#
.SYNOPSIS
    vcsh wrapper for PowerShell on Windows (full feature set).
.DESCRIPTION
    Emulates vcsh (Version Control System for $HOME) operations using
    bare Git repositories under ~/.config/vcsh/repo.d/<repo>.git with
    --work-tree set to $HOME. Also supports legacy ~/.vcsh/<repo>.git layout.
.NOTES
    - Supports: list, init, clone, status, commit, push, pull, log, diff
    - The bootstrap script copies this to ~/.local/bin/vcsh.ps1
    - Add the source line to $PROFILE: '. "$HOME\.local\bin\vcsh.ps1"'
.EXAMPLE
    vcsh list
    vcsh clone https://github.com/BenGardiner/llm-dotfiles.git llm-dotfiles
    vcsh llm-dotfiles status
    vcsh llm-dotfiles commit -am "Update recipe"
    vcsh llm-dotfiles push origin master
#>

function vcsh {
    param(
        [Parameter(Mandatory = $false, Position = 0)]
        [string]$Repo,

        [Parameter(ValueFromRemainingArguments = $true)]
        [string[]]$GitArgs
    )

    # Repository directories (primary + legacy)
    $repoDir = Join-Path $HOME ".config\vcsh\repo.d"
    $legacyDir = Join-Path $HOME ".vcsh"

    # Ensure primary directory exists
    if (-not (Test-Path $repoDir)) {
        New-Item -ItemType Directory -Path $repoDir -Force | Out-Null
    }

    # ── list: enumerate managed repos ──
    if (-not $Repo -or $Repo -eq "list") {
        $seen = @{}
        foreach ($dir in @($repoDir, $legacyDir)) {
            if (Test-Path $dir) {
                Get-ChildItem -Path $dir -Filter "*.git" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    if (-not $seen.ContainsKey($_.BaseName)) {
                        $seen[$_.BaseName] = $true
                        Write-Output $_.BaseName
                    }
                }
            }
        }
        return
    }

    # ── init: create a new managed repo ──
    if ($Repo -eq "init") {
        if (-not $GitArgs -or $GitArgs.Count -lt 1) {
            Write-Error "Usage: vcsh init <repo-name>"
            return
        }
        $newRepo = $GitArgs[0]
        $gitDir = Join-Path $repoDir "$newRepo.git"
        if (Test-Path $gitDir) {
            Write-Warning "Repository '$newRepo' already exists at $gitDir; skipping."
            return
        }
        & git init --bare $gitDir
        & git --git-dir="$gitDir" config core.bare false
        & git --git-dir="$gitDir" config core.worktree "$HOME"
        & git --git-dir="$gitDir" config status.showUntrackedFiles no
        Write-Host "[OK] Initialized vcsh repository: $newRepo" -ForegroundColor Green
        return
    }

    # ── clone: bare-clone remote + checkout to $HOME ──
    if ($Repo -eq "clone") {
        if (-not $GitArgs -or $GitArgs.Count -lt 1) {
            Write-Error "Usage: vcsh clone <url> [repo-name]"
            return
        }
        $url = $GitArgs[0]
        $repoName = if ($GitArgs.Count -ge 2) {
            $GitArgs[1]
        } else {
            [System.IO.Path]::GetFileNameWithoutExtension($url)
        }
        $gitDir = Join-Path $repoDir "$repoName.git"

        if (Test-Path $gitDir) {
            Write-Warning "Repository '$repoName' already exists at $gitDir; skipping clone."
            return
        }

        Write-Host "[  ] Cloning $url ..." -ForegroundColor DarkGray
        & git clone --bare $url $gitDir 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Failed to clone $url to $gitDir"
            return
        }

        & git --git-dir="$gitDir" config core.bare false
        & git --git-dir="$gitDir" config core.worktree "$HOME"
        & git --git-dir="$gitDir" config status.showUntrackedFiles no

        Write-Host "[  ] Checking out files to $HOME ..." -ForegroundColor DarkGray
        & git --git-dir="$gitDir" --work-tree="$HOME" checkout -f 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Checkout had conflicts with existing files in $HOME."
            Write-Warning "    Resolve manually or re-run: vcsh $repoName checkout -f"
        } else {
            Write-Host "[OK] Cloned vcsh repository: $repoName" -ForegroundColor Green
        }
        return
    }

    # ── main: delegate to git on the repo ──
    $gitDir = Join-Path $repoDir "$Repo.git"
    if (-not (Test-Path $gitDir)) {
        $altDir = Join-Path $legacyDir "$Repo.git"
        if (Test-Path $altDir) {
            $gitDir = $altDir
            Write-Host "[OK]  Using legacy layout: $altDir" -ForegroundColor DarkGray
        } else {
            Write-Error "Repository '$Repo' not found in $repoDir or $legacyDir."
            Write-Error "    Run 'vcsh list' to inspect available repos."
            return
        }
    }

    & git --git-dir="$gitDir" --work-tree="$HOME" @GitArgs
}
