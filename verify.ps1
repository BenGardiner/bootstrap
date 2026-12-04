<#
.SYNOPSIS
    Bootstrap verification script — checks all 12 checklist items.
.DESCRIPTION
    Run after bootstrap to verify all components are correctly installed.
    Outputs PASS/FAIL for each check with color coding.
.EXAMPLE
    .\verify.ps1
    .\verify.ps1 | Out-String | Select-String "FAIL"
#>

$ErrorActionPreference = "SilentlyContinue"
$PASS = [System.ConsoleColor]::Green
$FAIL = [System.ConsoleColor]::Red
$OK = [System.ConsoleColor]::DarkGray

$checks = @(
    @{ Name = "Git"; Test = { git --version }; Pattern = "^git version 2\.(5[2-9]|[6-9])|2\.(5[2-9])" }
    @{ Name = "GitHub CLI"; Test = { gh --version }; Pattern = "^gh version" }
    @{ Name = "PowerShell 7"; Test = { $PSVersionTable.PSVersion.ToString() }; Pattern = "^7\.(6|7)" }
    @{ Name = "RipGrep"; Test = { rg --version }; Pattern = "^rg 15\." }
    @{ Name = "Oh-My-Posh"; Test = { oh-my-posh version }; Pattern = "28\.|29\." }
    @{ Name = "Miniconda3"; Test = { & "$env:USERPROFILE\miniconda3\python.exe" --version }; Pattern = "^Python 3\.1[3-9]" }
    @{ Name = "ruff"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\ruff.exe" --version }; Pattern = "^ruff" }
    @{ Name = "pre-commit"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\pre-commit.exe" --version }; Pattern = "^pre-commit" }
    @{ Name = "mypy"; Test = { & "$env:USERPROFILE\miniconda3\Scripts\mypy.exe" --version }; Pattern = "^mypy " }
    @{ Name = "vcsh.ps1"; Test = { Test-Path "$HOME\.local\bin\vcsh.ps1" }; Pattern = $null }
    @{ Name = "WSL2"; Test = { wsl --status 2>&1 }; Pattern = "WSL" }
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
            $matches = $result -match $check.Pattern
        } else {
            $matches = $result -ne $null -and $result -ne ""
        }

        if ($matches) {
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
