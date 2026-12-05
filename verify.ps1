<#
.SYNOPSIS
    Bootstrap verification script — checks all 12 checklist items.
.DESCRIPTION
    Run after bootstrap to verify all components are correctly installed.
    Outputs PASS/FAIL for each check with color coding.
    Run it in a FRESH shell so PATH reflects the installs.
.EXAMPLE
    .\verify.ps1
    .\verify.ps1 | Out-String | Select-String "FAIL"
.NOTES
    FIELD FIXES (NFORM live run, 2026-12-04/05):
    - Patterns are ranges, not exact pins: a newer Git/ripgrep/
      oh-my-posh than the bootstrap's minimum is a PASS, not a FAIL.
    - The PowerShell 7 check invokes pwsh itself; $PSVersionTable in
      a 5.1 host reports 5.1 and could never pass.
    - The result variable is $isMatch: $matches is a PowerShell
      automatic variable and assigning to it is a lint error.
#>

$ErrorActionPreference = "SilentlyContinue"
$PASS = [System.ConsoleColor]::Green
$FAIL = [System.ConsoleColor]::Red
$OK = [System.ConsoleColor]::DarkGray

$checks = @(
    @{ Name = "Git"; Test = { git --version }; Pattern = "^git version 2\.(5[2-9]|[6-9][0-9])" }
    @{ Name = "GitHub CLI"; Test = { gh --version }; Pattern = "^gh version" }
    @{ Name = "PowerShell 7"; Test = { pwsh --version }; Pattern = "^PowerShell 7\." }
    @{ Name = "RipGrep"; Test = { rg --version }; Pattern = "^rg (1[5-9]|[2-9][0-9])\." }
    @{ Name = "Oh-My-Posh"; Test = { oh-my-posh version }; Pattern = "(2[8-9]|[3-9][0-9])\." }
    @{ Name = "Miniconda3"; Test = { & "$env:USERPROFILE\miniconda3\python.exe" --version }; Pattern = "^Python 3\.1[3-9]" }
    @{ Name = "ruff"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\ruff.exe" --version }; Pattern = "^ruff" }
    @{ Name = "pre-commit"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\pre-commit.exe" --version }; Pattern = "^pre-commit" }
    @{ Name = "mypy"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\mypy.exe" --version }; Pattern = "^mypy " }
    @{ Name = "vcsh.ps1"; Test = { Test-Path "$HOME\.local\bin\vcsh.ps1" }; Pattern = $null }
    @{ Name = "WSL2"; Test = { wsl --status }; Pattern = $null }
    @{ Name = "Docker (WSL2)"; Test = { wsl -d Ubuntu-24.04 -e bash -c 'docker --version' }; Pattern = "^Docker version" }
)

Write-Host ""
Write-Host "Bootstrap Verification Checklist" -ForegroundColor Cyan
Write-Host "================================" -ForegroundColor Cyan
Write-Host ""

$allPass = $true
$failCount = 0

foreach ($check in $checks) {
    try {
        $result = & $check.Test 2>&1 | Select-Object -First 1
        $name = $check.Name

        if ($check.Pattern) {
            $isMatch = $result -match $check.Pattern
        } else {
            $isMatch = $result -ne $null -and $result -ne ""
        }

        if ($isMatch) {
            Write-Host "[PASS] $name" -ForegroundColor $PASS
        } else {
            $shortResult = if ($result.Length -gt 60) { $result.Substring(0, 60) + "..." } else { $result }
            Write-Host "[FAIL] $name — $shortResult" -ForegroundColor $FAIL
            $allPass = $false
            $failCount++
        }
    } catch {
        Write-Host "[FAIL] $($check.Name) — $($_.Exception.Message.Split("`n")[0])" -ForegroundColor $FAIL
        $allPass = $false
        $failCount++
    }
}

Write-Host ""
if ($allPass) {
    Write-Host "ALL $($checks.Count) checks passed ✓" -ForegroundColor $PASS
} else {
    Write-Host "$failCount of $($checks.Count) checks FAILED" -ForegroundColor $FAIL
}
Write-Host ""
