# TrioPulse installer: checks the tools, then asks before each change.
param([switch]$Yes)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
function Ask([string]$q) { if ($Yes) { return $true }; $a = Read-Host "$q [y/N]"; return ($a -match '^(y|yes)$') }

Write-Host ''
Write-Host '  TrioPulse setup' -ForegroundColor Magenta
Write-Host ''
& (Join-Path $here 'trio.ps1') doctor
Write-Host ''

if ($env:OS -eq 'Windows_NT') {
    $userPath = "$([Environment]::GetEnvironmentVariable('Path', 'User'))"   # may be unset
    if (($userPath -split ';') -contains $here) { Write-Host "  trio is already on your PATH." -ForegroundColor Green }
    elseif (Ask "  Add $here to your user PATH so 'trio' works everywhere?") {
        [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ';' + $here).TrimStart(';'), 'User')
        Write-Host '  Added. Open a new terminal to use it.' -ForegroundColor Green
    }
} else {
    Write-Host "  macOS / Linux: chmod +x '$here/trio' and link it into a folder on your PATH." -ForegroundColor Yellow
}

$skillSrc = Join-Path $here 'skills\triopulse'
$skillDst = Join-Path $HOME '.claude\skills\triopulse'
if (Ask "  Install the Claude Code skill to $skillDst (teaches Claude to delegate with trio)?") {
    New-Item -ItemType Directory -Force -Path $skillDst | Out-Null
    Copy-Item (Join-Path $skillSrc '*') $skillDst -Recurse -Force
    Write-Host '  Skill installed.' -ForegroundColor Green
}

Write-Host ''
Write-Host '  Next: sign in to each CLI once (agy login, codex login, claude), then in any project run:  trio start' -ForegroundColor Cyan
