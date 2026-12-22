# Runs one agent inside its tmux / psmux pane. Started by trio.ps1; not meant to be run by hand.
param([Parameter(Mandatory = $true)][string]$AgentFile)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$NL = [Environment]::NewLine
$State = Split-Path -Parent (Split-Path -Parent $AgentFile)
$a = [IO.File]::ReadAllText($AgentFile) | ConvertFrom-Json
$tokensBefore = [int]$a.tokens
$Name = $a.name

# The runner owns these fields; everything else (the pane id trio writes after opening the pane) is kept from the file.
# Retry: the board may be reading the file at the same moment, and Windows locks it.
function Save-Agent {
    $cur = $null
    try { $cur = [IO.File]::ReadAllText($AgentFile) | ConvertFrom-Json } catch { }
    if ($cur) { foreach ($k in 'state', 'started', 'finished', 'conversation_id', 'tokens') { $cur.$k = $a.$k } } else { $cur = $a }
    $json = $cur | ConvertTo-Json -Depth 6
    for ($i = 0; $i -lt 40; $i++) {
        try { [IO.File]::WriteAllText($AgentFile, $json, (New-Object System.Text.UTF8Encoding $false)); return } catch { Start-Sleep -Milliseconds 250 }
    }
    Write-Host "=== could not save $AgentFile after 10 s" -ForegroundColor Red
}
function Short([string]$s, [int]$n = 110) { if ($null -eq $s) { return '' }; $s = ($s -replace '\s+', ' ').Trim(); if ($s.Length -gt $n) { return $s.Substring(0, $n) + '...' }; return $s }

$model = "$($a.model)"; if (-not $model) { $model = 'default model' }
try { $host.UI.RawUI.WindowTitle = "$Name ($model)" } catch { }
$log = Join-Path $State "logs\$Name.log"
$resultFile = Join-Path $State "results\$Name.md"
if (Test-Path $resultFile) { Remove-Item $resultFile -Force }
$prompt = "Read the file $($a.briefFile) and follow its instructions exactly. It holds your rules, your memory and your task."

Write-Host "  $Name" -ForegroundColor Magenta -NoNewline
Write-Host "  $($a.role)  $model  $($a.mode)" -ForegroundColor Gray
Write-Host "  brief $($a.briefFile)" -ForegroundColor DarkGray
$a.state = 'running'; $a.started = (Get-Date).ToString('s'); $a.finished = $null; Save-Agent
Set-Location $a.cwd
Add-Content $log ($NL + "===== run $(Get-Date -Format s) =====")

$ok = $false
if ($a.role -eq 'agy') {
    # A denied tool ends an agy run with no answer, often after the work is done: resume once and ask it to finish without that tool
    foreach ($attempt in 1, 2) {
        $argv = @('-p', $prompt, '--output-format', 'stream-json', '--print-timeout', '0s')
        if ($a.model) { $argv += @('--model', $a.model) }
        if ($a.mode) { $argv += @('--mode', $a.mode) }
        if (($a.resume -or $attempt -gt 1) -and $a.conversation_id) { $argv += @('--conversation', $a.conversation_id) }
        $final = $null; $script:events = 0; $script:denied = ''
        agy @argv 2>&1 | ForEach-Object {
            $line = "$_"
            Add-Content -Path $log -Value $line
            try { $e = $line | ConvertFrom-Json -ErrorAction Stop } catch { Write-Host $line -ForegroundColor DarkGray; return }
            if ($e.event) { $script:events++ }
            switch ($e.event) {
                'init' { $a.conversation_id = $e.conversation_id; Save-Agent }
                'step_update' {
                    $s = $e.step_update
                    if ($s.step_type -eq 'tool' -and $s.state -eq 'ACTIVE') {
                        $p = ''; if ($s.tool_info -and $s.tool_info.parameters) { $p = Short (($s.tool_info.parameters | ConvertTo-Json -Compress -Depth 3)) }
                        Write-Host ''
                        Write-Host "> $($s.tool_name) " -ForegroundColor Yellow -NoNewline
                        Write-Host $p -ForegroundColor DarkGray
                    } elseif ($s.step_type -eq 'agent_response' -and $s.text_delta) {
                        Write-Host -NoNewline $s.text_delta
                    }
                }
                'result' {
                    $r = $e.result; $final = $r.response
                    $script:denied = @($r.denied_actions | Where-Object { $_ } | ForEach-Object { $_.display_name }) -join ', '
                    if ($r.conversation_id) { $a.conversation_id = $r.conversation_id }
                    if ($r.usage) { $a.tokens = [int]$a.tokens + [int]$r.usage.total_tokens }
                    $script:ok = ($r.status -eq 'SUCCESS')
                    Write-Host ''
                    Write-Host "=== $($r.status) in $([math]::Round($r.duration_seconds))s, $($r.usage.total_tokens) tokens" -ForegroundColor Green
                }
                default { }
            }
        }
        if ($final -or -not $script:denied -or -not $a.conversation_id -or $attempt -eq 2) { break }
        Write-Host "=== agy was denied: $($script:denied). Resuming once without it" -ForegroundColor Yellow
        $prompt = 'Your last tool call was denied because nobody is present to approve it. That is final: do not run commands or call that tool again. Finish what you can with your file tools, then write your final message in the required sections. Say what you could not run, so the lead can run it.'
    }
    if ($final) { Set-Content -Path $resultFile -Value $final -Encoding UTF8 }
    # agy reports SUCCESS even when a denied tool left it with no answer: that is a failed run
    if (-not $final) {
        $ok = $false; $why = 'a denied tool? see the log'
        if ($script:denied) { $why = "agy was denied: $($script:denied). See the log" }
        if (-not $script:events) { $why = 'agy sent no events trio understands: is it signed in, or did an update change its output? Run trio doctor' }
        Write-Host "=== no final answer ($why)" -ForegroundColor Red
    }
} else {
    # Codex. Progress goes to stderr; 2>&1 merges it so the pane shows it and the log keeps it.
    $sandbox = $a.sandbox; if (-not $sandbox) { $sandbox = 'read-only' }
    $argv = @('exec')
    $resuming = ($a.resume -and $a.conversation_id)
    if ($resuming) { $argv += @('resume', $a.conversation_id) }
    if ($a.model) { $argv += @('-m', $a.model) }
    if ($a.effort) { $argv += @('-c', "model_reasoning_effort=$($a.effort)") }
    if ($resuming) { $argv += @('-c', "sandbox_mode=$sandbox") } else { $argv += @('-s', $sandbox, '-C', $a.cwd) }
    $argv += @('-o', $resultFile, '--skip-git-repo-check', $prompt)
    $tokenLine = $false
    codex @argv 2>&1 | ForEach-Object {
        # stderr arrives as error records; a blank one would print as its type name
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $line = $_.Exception.Message } else { $line = "$_" }
        if ($line -eq 'System.Management.Automation.RemoteException') { $line = '' }
        Add-Content -Path $log -Value $line
        if ($line -match 'session id:\s*([0-9a-f-]{36})') { $a.conversation_id = $Matches[1]; Save-Agent }
        if ($tokenLine -and $line -match '^[\d,]+$') { $a.tokens = [int]$a.tokens + [int]($line -replace ',', ''); $tokenLine = $false }
        if ($line -match '^tokens used') { $tokenLine = $true }
        Write-Host $line
    }
    $ok = ($LASTEXITCODE -eq 0) -and (Test-Path $resultFile)
}

# Persistent memory: the agent's "## Memory" section replaces its memory file unless it says "unchanged".
if (Test-Path $resultFile) {
    $text = Get-Content $resultFile -Raw
    $m = [regex]::Match($text, '(?ms)^##\s*Memory\s*\r?\n(.*)\z')
    if ($m.Success) {
        $mem = $m.Groups[1].Value.Trim()
        if ($mem -and $mem -notmatch '^(?i)\W*unchanged\W*$') {
            Set-Content -Path $a.memoryFile -Value $mem -Encoding UTF8
            Write-Host "=== memory updated: $($a.memoryFile)" -ForegroundColor DarkCyan
        }
    }
}

if ($ok) { $a.state = 'done' } else { $a.state = 'failed' }
$a.finished = (Get-Date).ToString('s'); Save-Agent
# one line per run for "trio stats"; retry, as another agent may be writing
$run = [ordered]@{ at = $a.finished; name = $Name; role = $a.role; model = $a.model; effort = $a.effort; state = $a.state; tokens = [int]$a.tokens - $tokensBefore; minutes = [math]::Round(((Get-Date) - [datetime]$a.started).TotalMinutes, 2) } | ConvertTo-Json -Compress
for ($i = 0; $i -lt 20; $i++) { try { [IO.File]::AppendAllText((Join-Path $State 'history.jsonl'), $run + $NL); break } catch { Start-Sleep -Milliseconds 100 } }
$color = 'Red'; if ($ok) { $color = 'Green' }
Write-Host "=== $Name $($a.state). Result: $resultFile   (this pane closes itself later; trio clean closes it now)" -ForegroundColor $color
