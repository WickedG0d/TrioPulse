<#
Tests trio without spending any quota: fake agy, codex, claude and tmux stand in for the real ones.
Run:  powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1
They prove trio's own logic. To check the CLIs you have installed, run: trio doctor
#>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$shell = 'powershell'; if ($PSVersionTable.PSEdition -eq 'Core') { $shell = 'pwsh' }
$sep = [IO.Path]::PathSeparator
$tmp = Join-Path ([IO.Path]::GetTempPath()) "trio tests $PID"   # the space is deliberate
$proj = Join-Path $tmp 'my app'
$state = Join-Path $proj '.trio'
New-Item -ItemType Directory -Force $proj | Out-Null
$saved = @{}; foreach ($k in 'PATH', 'FAKE_DIR', 'FAKE_BROKEN', 'FAKE_DENIED', 'FAKE_LEFT', 'CODEX_HOME', 'TRIO_PROJECT') { $saved[$k] = [Environment]::GetEnvironmentVariable($k) }
$env:PATH = (Join-Path $PSScriptRoot 'fakes') + $sep + $env:PATH
$env:FAKE_DIR = $tmp; $env:FAKE_BROKEN = $null; $env:FAKE_DENIED = $null; $env:FAKE_LEFT = $null; $env:CODEX_HOME = Join-Path $tmp 'codex'; $env:TRIO_PROJECT = $proj

$script:pass = 0; $script:fail = 0
function Check([string]$what, [bool]$ok, $got) {
    if ($ok) { $script:pass++; Write-Host "  ok    $what" -ForegroundColor Green }
    else { $script:fail++; Write-Host "  FAIL  $what" -ForegroundColor Red; Write-Host "        got: $got" -ForegroundColor DarkGray }
}
function Trio { $script:out = ((& $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'trio.ps1') @args 2>&1) | Out-String); $script:code = $LASTEXITCODE }
function AgentPath([string]$n) { Join-Path (Join-Path $state 'agents') "$n.json" }
function Agent([string]$n) { Get-Content (AgentPath $n) -Raw | ConvertFrom-Json }
function Edit-Agent([string]$n, [hashtable]$v) { $a = Agent $n; foreach ($k in $v.Keys) { $a.$k = $v[$k] }; $a | ConvertTo-Json | Set-Content (AgentPath $n) }
function Run-Pane {   # runs what trio put in the last pane
    $c = Get-Content (Join-Path $tmp 'last-command.txt') -Raw
    $b64 = [regex]::Match($c, '-EncodedCommand (\S+)').Groups[1].Value
    & $shell -NoProfile -ExecutionPolicy Bypass -EncodedCommand $b64 2>&1 | Out-String
}

try {
    git -C $proj init -q; Set-Content (Join-Path $proj 'notes.txt') 'PLUM'
    git -C $proj add notes.txt; git -C $proj -c user.name=t -c user.email=t@example.com commit -q -m init
    $day = Join-Path $env:CODEX_HOME 'sessions/2029/12/31'; New-Item -ItemType Directory -Force $day | Out-Null
    Set-Content (Join-Path $day 's.jsonl') '{"timestamp":"2029-12-31T10:00:00Z","payload":{"rate_limits":{"primary":{"used_percent":25,"window_minutes":300,"resets_at":1893474000},"secondary":{"used_percent":40,"window_minutes":10080,"resets_at":1893819600}}}}'

    if ($env:OS -eq 'Windows_NT') {
        $bin = Join-Path $root 'bin'
        $o = & (Join-Path $bin 'trio.cmd') help | Out-String
        Check 'the trio command works and no script policy can block it' ($o -match 'trio start' -and -not (Get-ChildItem $bin -Filter *.ps1)) $o
        $bash = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
        if (Test-Path $bash) {
            $o = & $bash ((Join-Path $bin 'trio') -replace '\\', '/') help 2>&1 | Out-String
            Check 'trio works from Git Bash, which Claude Code uses' ($o -match 'trio start') $o
        }
    }

    $t = Get-Content (Join-Path $root 'trio.ps1') -Raw
    Check 'the Claude tab is told to lead with trio' ($t -match 'append-system-prompt' -and (Get-Content (Join-Path $root 'lib/lead-prompt.md') -Raw) -match 'trio spawn') ''
    Check 'trio is the default for every prompt' ((Get-Content (Join-Path $root 'lib/lead-prompt.md') -Raw) -match 'default for every prompt' -and (Get-Content (Join-Path $root 'lib/default-rule.md') -Raw) -match '(?s)^<!-- TRIOPULSE DEFAULT START -->.*<!-- TRIOPULSE DEFAULT END -->') ''

    Write-Host 'Reading the CLIs'
    Trio doctor
    Check 'doctor reads models and limits' ($out -match 'agy models\s+4 found' -and $out -match 'agy limits\s+2 found' -and $out -match 'codex models\s+2 found' -and $out -match 'codex limits\s+2 found') $out
    $m = Get-Content (Join-Path $state 'models.json') -Raw | ConvertFrom-Json
    Check 'models are parsed, hidden ones dropped' ("$($m.agy[0]) $($m.codex -join ',') $($m.claude[0])" -eq 'gemini-helium-high gpt-a,gpt-b fable') ($m | ConvertTo-Json)
    Trio usage
    Check 'usage shows what is left' ($out -match '5h\s+83\s?%' -and $out -match 'codex.*5h\s+75\s?%' -and $out -match 'codex.*week\s+60\s?%') $out
    $later = Join-Path $env:CODEX_HOME 'sessions/2030/01/01'; New-Item -ItemType Directory -Force $later | Out-Null
    1..20 | ForEach-Object { Set-Content (Join-Path $later "$_.jsonl") '{"payload":{"rate_limits":null}}' }
    Set-Content (Join-Path $later 'empty.jsonl') '{"payload":{"rate_limits":{"primary":null,"secondary":null}}}'
    Trio usage
    Check 'codex limits are found behind newer sessions without any' ($out -match 'codex.*5h\s+75\s?%' -and $out -match 'codex.*week\s+60\s?%') $out
    Remove-Item -Recurse $later
    $env:FAKE_BROKEN = '1'; Trio doctor; $env:FAKE_BROKEN = $null
    Check 'doctor notices a changed CLI format' (([regex]::Matches($out, 'format changed')).Count -ge 3) $out

    Write-Host 'Running agents'
    Trio models -Refresh
    Trio spawn -Name trace -Task 'find the word'
    Check 'spawn picks the best model at medium effort' ((Agent trace).state -eq 'queued' -and (Agent trace).model -eq 'gemini-helium-medium') $out
    $brief = { param($n) Get-Content (Agent $n).briefFile -Raw }
    Check 'workers are told they have no shell' ((& $brief trace) -match 'No shell in this run') ''
    Trio spawn -Name trace -Task again
    Check 'a running name cannot be spawned twice' ($out -match 'still running') $out
    $pane = Run-Pane
    Check 'worker finishes with tokens and conversation' ((Agent trace).state -eq 'done' -and (Agent trace).tokens -eq 1200 -and (Agent trace).conversation_id -eq 'conv-agy-1') $pane
    Trio result -Name trace
    Check 'result is saved' ($out -match 'PLUM') $out
    Check 'memory is saved' ((Get-Content (Join-Path $state 'memory/trace.md') -Raw).Trim() -eq 'notes live in notes.txt') ''
    Trio spawn -Name trace -Resume -Task more; $pane = Run-Pane
    Check 'resume continues the conversation' ((Get-Content (Join-Path $tmp 'agy-args.txt') -Tail 1) -match '--conversation conv-agy-1') $pane
    $env:FAKE_DENIED = 'once'; Trio spawn -Name recovers -Task x; $pane = Run-Pane
    Check 'a worker recovers from one denied tool' ((Agent recovers).state -eq 'done' -and (Agent recovers).tokens -eq 1210) $pane
    $env:FAKE_DENIED = 'always'; Trio spawn -Name denied -Task x; $pane = Run-Pane; $env:FAKE_DENIED = $null
    Check 'a denied run fails and names the tool' ((Agent denied).state -eq 'failed' -and $pane -match 'denied: McpTool') $pane
    $env:FAKE_BROKEN = '1'; Trio spawn -Name broken -Task x; $pane = Run-Pane; $env:FAKE_BROKEN = $null
    Check 'an unreadable run fails and says why' ((Agent broken).state -eq 'failed' -and $pane -match 'trio doctor') $pane
    Trio ask -Task review; $pane = Run-Pane
    Check 'advisor runs read-only' ((Agent advisor).state -eq 'done' -and (Agent advisor).tokens -eq 1234 -and (Get-Content (Join-Path $tmp 'codex-args.txt') -Tail 1) -match '-s read-only') $pane
    Trio spawn -Name advisor -Role agy -Resume -Task x; $pane = Run-Pane
    Check 'agy does not resume a codex conversation' ((Get-Content (Join-Path $tmp 'agy-args.txt') -Tail 1) -notmatch '--conversation') $pane

    Write-Host 'Saving quota'
    Trio spawn -Name finder -Mode plan -Task x; $pane = Run-Pane
    Check 'plan mode defaults to low effort' ((Agent finder).model -eq 'gemini-helium-low') $out
    Trio spawn -Name hard -Mode plan -Effort high -Task x; $pane = Run-Pane
    Check '-Effort still wins' ((Agent hard).model -eq 'gemini-helium-high') $out
    Check 'advisor defaults to high effort' ((Get-Content (Join-Path $tmp 'codex-args.txt') -Tail 1) -match 'model_reasoning_effort=high') ''
    $long = "## Result`n" + ((1..60 | ForEach-Object { "line $_" }) -join "`n") + "`n`n## Memory`nsecret note"
    Set-Content (Join-Path $state 'results/hard.md') $long
    Trio result -Name hard
    Check 'result is shortened and leaves out memory' ($out -match 'line 29' -and $out -notmatch 'line 30' -and $out -match '31 more lines' -and $out -notmatch 'secret') $out
    Trio result -Name hard -Full
    Check '-Full prints everything' ($out -match 'line 60' -and $out -match 'secret note') $out
    $env:FAKE_LEFT = '0.10'; Trio usage
    Trio spawn -Name guarded -Task x
    Check 'a low limit blocks new workers' ($out -match 'only 10\s?%' -and -not (Test-Path (AgentPath guarded))) $out
    Trio ask -Name second -Task x; $pane = Run-Pane
    Check 'agy running low does not block codex' ((Agent second).state -eq 'done') $out
    Trio spawn -Name guarded -Force -Task x; $pane = Run-Pane
    Check '-Force overrides the guard' ((Agent guarded).state -eq 'done') $out
    $env:FAKE_LEFT = $null; Trio usage
    Trio stats
    Check 'stats count runs, failures and tokens' ($out -match 'trace\s+agy\s+2\s+0\s+0\s?%\s+2[.,]4k\s+1[.,]2k' -and $out -match 'broken\s+agy\s+1\s+1\s+100\s?%') $out

    Write-Host 'Lost agents'
    $old = (Get-Date).AddMinutes(-5).ToString('s')
    Edit-Agent trace @{ state = 'running'; started = $old; finished = $null; pane = '%99' }
    $t = Get-Date; Trio wait -Names 'trace,denied' -TimeoutMin 1
    Check 'wait stops when a pane was closed' ((Agent trace).state -eq 'lost' -and $code -eq 0 -and ((Get-Date) - $t).TotalSeconds -lt 30) $out
    Edit-Agent trace @{ state = 'running'; started = $old; finished = $null; pane = '%1' }
    Remove-Item (Join-Path $tmp 'panes.txt')
    Trio spawn -Name trace -Task 'after a reboot'
    Check 'a name is free again after a reboot' ($out -match 'spawned trace') $out
    $pane = Run-Pane

    Write-Host 'Worktrees'
    Trio spawn -Name ui -Worktree -Task x; $wt = (Agent ui).cwd; $pane = Run-Pane
    Check 'worktree is created on its own branch' ((git -C $wt branch --show-current) -eq 'trio/ui') $out
    git -C $wt -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m 'agent work'; $sha = git -C $wt rev-parse HEAD
    Remove-Item -Recurse -Force $wt
    Trio spawn -Name ui -Worktree -Task x; $pane = Run-Pane
    Check 'a deleted worktree comes back with its commits' ((Test-Path $wt) -and (git -C $wt rev-parse HEAD) -eq $sha) $out

    Write-Host 'Project config'
    $cfgFile = Join-Path $state 'config.json'
    Set-Content (Join-Path $proj 'team-rules.md') 'RULE: be kind'
    Set-Content $cfgFile '{"session":"my.team:1","briefHeader":"team-rules.md","worktreeRoot":"../lanes","claudeDir":".."}'
    Trio status
    Check 'session sets the tmux session name, made safe for tmux' ($out -match 'session my-team-1\s') $out
    Trio spawn -Name lane -Worktree -Task x; $pane = Run-Pane
    Check 'briefHeader replaces the rules' ((& $brief lane) -match 'RULE: be kind') $out
    Check 'worktreeRoot is relative to the project' ((Agent lane).cwd -eq (Join-Path (Join-Path $tmp 'lanes') 'lane') -and (Test-Path (Agent lane).cwd)) (Agent lane).cwd
    if ($env:OS -eq 'Windows_NT') {
        Trio start; $wtArgs = Get-Content (Join-Path $tmp 'wt-args.txt') -Raw
        Check 'claudeDir is relative to the project' ($wtArgs -match ('--title Claude --suppressApplicationTitle -d ' + [regex]::Escape($tmp) + '\\? (powershell|pwsh) ')) $wtArgs
    }
    Set-Content $cfgFile '{"briefHeader":"missing.md"}'
    Trio spawn -Name norules -Task x
    Check 'a missing briefHeader stops the spawn' ($out -match 'briefHeader not found' -and -not (Test-Path (AgentPath norules))) $out
    Remove-Item $cfgFile, (Join-Path $proj 'team-rules.md')

    Write-Host 'Cleaning'
    Trio clean
    Check 'clean archives finished agents and keeps memory' (-not (Test-Path (AgentPath trace)) -and (Test-Path (Join-Path $state 'archive/trace.json')) -and (Test-Path (Join-Path $state 'memory/trace.md'))) $out
    Check '.trio stays out of git' (-not (git -C $proj status --porcelain)) (git -C $proj status --porcelain)
} finally {
    foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host "$pass passed, $fail failed"
if ($fail) { exit 1 }
