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
    # Only bin goes on PATH: PowerShell would pick trio.ps1 over trio.cmd, and Windows blocks scripts by default.
    $bin = Join-Path $here 'bin'
    # Read and write the raw registry value, so entries like %USERPROFILE%\... stay as they are.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    $entries = @("$($key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))" -split ';' | Where-Object { $_ })
    if ($entries -contains $bin -and $entries -notcontains $here) { Write-Host '  trio is already on your PATH.' -ForegroundColor Green }
    elseif (Ask "  Add $bin to your user PATH so 'trio' works everywhere?") {
        $entries = @($entries | Where-Object { $_ -ne $here -and $_ -ne $bin }) + $bin   # older installs added the main folder
        $key.SetValue('Path', ($entries -join ';'), 'ExpandString')
        [Environment]::SetEnvironmentVariable('TRIO_INSTALL_PING', $null, 'User')   # tells Windows that the environment changed
        Write-Host '  Added. Open a new terminal to use it.' -ForegroundColor Green
    }
    $key.Close()
} else {
    Write-Host "  macOS / Linux: link '$here/bin/trio' into a folder on your PATH." -ForegroundColor Yellow
}

$skillSrc = Join-Path $here 'skills\triopulse'
$skillDst = Join-Path $HOME '.claude\skills\triopulse'
if (Ask "  Install the Claude Code skill to $skillDst (teaches Claude to delegate with trio)?") {
    New-Item -ItemType Directory -Force -Path $skillDst | Out-Null
    Copy-Item (Join-Path $skillSrc '*') $skillDst -Recurse -Force
    Write-Host '  Skill installed.' -ForegroundColor Green
}

# A marked block, so running the installer again replaces it and never touches the rest of the file.
$claudeMd = Join-Path $HOME '.claude\CLAUDE.md'
if (Ask "  Make TrioPulse the default process for every Claude Code prompt (adds a section to $claudeMd)?") {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $rule = [IO.File]::ReadAllText((Join-Path $here 'lib\default-rule.md'), $utf8).Trim()
    $old = if (Test-Path $claudeMd) { [IO.File]::ReadAllText($claudeMd, $utf8) } else { '' }
    $rest = [regex]::Replace($old, '(?s)\s*<!-- TRIOPULSE DEFAULT START -->.*?<!-- TRIOPULSE DEFAULT END -->', '').TrimEnd()
    $new = if ($rest) { "$rest`n`n$rule`n" } else { "$rule`n" }
    New-Item -ItemType Directory -Force -Path (Split-Path $claudeMd) | Out-Null
    [IO.File]::WriteAllText($claudeMd, $new, $utf8)
    Write-Host '  TrioPulse is now the default. Delete that section to turn it off.' -ForegroundColor Green
}

Write-Host ''
Write-Host '  Next: sign in to each CLI once (agy login, codex login, claude), then in any project run:  trio start' -ForegroundColor Cyan
