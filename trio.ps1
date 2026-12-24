<#
TrioPulse: Claude Code leads, Codex advises, Antigravity (agy) workers do the work.
Each agent runs in its own tmux / psmux pane so you can watch it, and a live board
shows who is running, their limits and the models each CLI offers.

Run "trio help" for the command list.
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('start', 'spawn', 'ask', 'board', 'attach', 'status', 'wait', 'result', 'stop', 'clean', 'stats', 'usage', 'models', 'doctor', 'help', '_limits')]
    [string]$Command = 'help',
    [string]$Name,
    [ValidateSet('agy', 'codex')][string]$Role = 'agy',
    [string]$Task,
    [string]$Brief,
    [ValidateSet('', 'low', 'medium', 'high', 'xhigh', 'max')][string]$Effort = '',
    [string]$Model,
    [ValidateSet('', 'plan', 'accept-edits', 'auto')][string]$Mode = '',
    [ValidateSet('read-only', 'workspace-write')][string]$Sandbox = 'read-only',
    [switch]$Worktree,
    [switch]$Resume,
    [switch]$Watch,
    [switch]$All,
    [switch]$Refresh,
    [switch]$NoClaude,
    [switch]$Force,
    [switch]$Full,
    [string[]]$Names,
    [int]$TimeoutMin = 60,
    [double]$OlderThanHours = 0,
    [string]$Project
)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$Tool = $PSScriptRoot
$Shell = 'powershell'; if ($PSVersionTable.PSEdition -eq 'Core') { $Shell = 'pwsh' }
$OnWindows = ($env:OS -eq 'Windows_NT')
$NL = [Environment]::NewLine

# ---------- helpers ----------
function Has([string]$c) { [bool](Get-Command $c -ErrorAction SilentlyContinue) }
function W([string]$t, [string]$c = 'Gray', [switch]$n) { if ($n) { Write-Host $t -ForegroundColor $c -NoNewline } else { Write-Host $t -ForegroundColor $c } }
function G([int]$code) { [string][char]$code }
function Read-Json([string]$p) {
    if (-not (Test-Path $p)) { return $null }
    for ($i = 0; $i -lt 20; $i++) { try { return ([IO.File]::ReadAllText($p) | ConvertFrom-Json) } catch { Start-Sleep -Milliseconds 200 } }
    return $null
}
function Write-Json([string]$p, $obj) {
    $json = $obj | ConvertTo-Json -Depth 6
    for ($i = 0; $i -lt 40; $i++) { try { [IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding $false)); return } catch { Start-Sleep -Milliseconds 250 } }
    throw "could not write $p"
}
# A fresh Windows Terminal tab may hold an old PATH (right after winget installs)
if ($OnWindows -and -not (Has 'tmux')) {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

# ---------- project, state and config ----------
function Resolve-Project {
    if ($Project) { return (Resolve-Path $Project).Path }
    if ($env:TRIO_PROJECT) { return (Resolve-Path $env:TRIO_PROJECT).Path }
    $top = "$(git rev-parse --show-toplevel 2>$null)".Trim()
    if ($LASTEXITCODE -eq 0 -and $top) { return (Resolve-Path $top).Path }
    return (Get-Location).Path
}
$Proj = Resolve-Project
$State = Join-Path $Proj '.trio'
foreach ($d in 'agents', 'archive', 'briefs', 'logs', 'results', 'memory') { New-Item -ItemType Directory -Force -Path (Join-Path $State $d) | Out-Null }
$ignore = Join-Path $State '.gitignore'
if (-not (Test-Path $ignore)) { Set-Content -Path $ignore -Value '*' -Encoding ASCII }   # keeps .trio out of git with no edit to your .gitignore
$TeamMemory = Join-Path $State 'memory\TEAM.md'
if (-not (Test-Path $TeamMemory)) { Set-Content -Path $TeamMemory -Encoding UTF8 -Value ('# Team memory (read by every agent; the lead curates it)' + $NL) }

$Cfg = @{
    panesPerWindow       = 6
    keepFinished         = 6
    autoClosePaneMinutes = 30
    archiveAfterHours    = 72
    limitsRefreshSeconds = 120
    codexModel           = ''
    agyModels            = @('gemini-helium-{effort}', 'gemini-4-hydrogen-{effort}')
    effortPlan           = 'low'
    effortWork           = 'medium'
    effortAdvisor        = 'high'
    minLimitPercent      = 15
    resultLines          = 30
    claudeDir            = ''
    worktreeRoot         = ''
    session              = ''
    briefHeader          = ''
}
foreach ($p in (Join-Path $Tool 'config.json'), (Join-Path $State 'config.json')) {
    $j = Read-Json $p
    if ($j) { foreach ($k in $j.PSObject.Properties) { $Cfg[$k.Name] = $k.Value } }
}
$leaf = ((Split-Path -Leaf $Proj).ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
if ($leaf.Length -gt 24) { $leaf = $leaf.Substring(0, 24).Trim('-') }
if (-not $leaf) { $leaf = 'project' }
$Session = "trio-$leaf"
# tmux reads dots and colons in a session name as window and pane separators
if ($Cfg.session) { $Session = $Cfg.session -replace '[^\w-]+', '-' }
# paths in the config may be relative to the project
function Resolve-InProject([string]$p) { if (-not $p) { return '' }; if ([IO.Path]::IsPathRooted($p)) { return $p }; return [IO.Path]::GetFullPath((Join-Path $Proj $p)) }

# ---------- agents ----------
function Get-AgentFile([string]$n) { Join-Path $State "agents\$n.json" }
function Get-Agent([string]$n) { Read-Json (Get-AgentFile $n) }
function Get-Agents { @(Get-ChildItem (Join-Path $State 'agents') -Filter *.json | ForEach-Object { Read-Json $_.FullName } | Where-Object { $_ }) }
function Is-Live($a) { $a.state -in 'queued', 'running' }
function Finished-Minutes($a) { if (-not $a.finished) { return 1e9 }; ((Get-Date) - [datetime]$a.finished).TotalMinutes }

# ---------- tmux / psmux ----------
# psmux drops the quotes around a -File path, so a path with spaces makes the pane exit at once.
# -EncodedCommand carries the call as base64, with no quotes or spaces to lose.
function Q([string]$s) { "'" + ($s -replace "'", "''") + "'" }
function Get-PaneCommand([string]$script, [string]$arguments) {
    $call = "& $(Q $script) $arguments"
    $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($call))
    return "$Shell -NoExit -ExecutionPolicy Bypass -EncodedCommand $b64"
}
function Ensure-Session {
    if (-not (Has 'tmux')) { throw 'tmux not found. Windows: winget install marlocarlo.psmux   macOS: brew install tmux   Linux: apt install tmux' }
    tmux has-session -t $Session 2>$null
    if ($LASTEXITCODE -ne 0) {
        tmux new-session -d -s $Session -n board -c $Proj (Get-PaneCommand $PSCommandPath "-Project $(Q $Proj) status -Watch") | Out-Null
    }
}
function Get-AgentWindows { @(tmux list-windows -t $Session -F '#{window_name} #{window_panes}' 2>$null | Where-Object { $_ -like 'agents*' }) }
function Open-Pane([string]$cwd, [string]$cmd) {
    Ensure-Session
    $wins = Get-AgentWindows
    foreach ($w in $wins) {
        $p = $w.Split(' ')
        if ([int]$p[1] -lt [int]$Cfg.panesPerWindow) {
            $target = $Session + ':' + $p[0]
            $pane = tmux split-window -t $target -c $cwd -P -F '#{pane_id}' $cmd
            tmux select-layout -t $target tiled | Out-Null
            return "$pane".Trim()
        }
    }
    $used = @($wins | ForEach-Object { $_.Split(' ')[0] })
    $i = 1; while ($used -contains "agents$i") { $i++ }
    $pane = tmux new-window -t $Session -n "agents$i" -c $cwd -P -F '#{pane_id}' $cmd
    return "$pane".Trim()
}
function Retile { foreach ($w in Get-AgentWindows) { tmux select-layout -t ($Session + ':' + $w.Split(' ')[0]) tiled 2>$null | Out-Null } }

# ---------- models ----------
function Get-Models([switch]$Force) {
    $f = Join-Path $State 'models.json'
    if (-not $Force -and (Test-Path $f)) {
        $c = Read-Json $f
        # an installed CLI with no models was signed out or offline: ask again soon, not in 12 hours
        $maxMin = 720; foreach ($t in 'agy', 'codex') { if ($c -and $c.versions.$t -and -not @($c.$t).Count) { $maxMin = 10 } }
        if ($c -and ((Get-Date) - (Get-Item $f).LastWriteTime).TotalMinutes -lt $maxMin) { return $c }
    }
    $m = [ordered]@{ at = (Get-Date).ToString('s'); agy = @(); codex = @(); claude = @(); versions = [ordered]@{ agy = ''; codex = ''; claude = '' } }
    if (Has 'agy') {
        # agy waits on stdin when it is not a terminal, so feed it an empty line
        $m.versions.agy = "$('' | agy --version 2>$null)".Trim()
        $m.agy = @('' | agy models 2>$null | ForEach-Object { "$_" } | Where-Object { $_ -match '^[\w.-]+\t' } | ForEach-Object { ($_ -split '\t')[0] })
    }
    if (Has 'codex') {
        $m.versions.codex = ("$(codex --version 2>$null)" -replace '^codex-cli\s*', '').Trim()
        try {
            $j = (('' | codex debug models 2>$null) -join $NL) | ConvertFrom-Json
            $m.codex = @($j.models | Where-Object { $_.visibility -eq 'list' } | ForEach-Object { $_.slug })
        } catch { }
    }
    if (Has 'claude') {
        $m.versions.claude = ("$(claude --version 2>$null)" -replace '\s*\(Claude Code\)', '').Trim()
        # Claude Code has no model list command; its --help names the current aliases
        $help = ((claude --help 2>$null) -join ' ') -replace '\s+', ' '
        $aliases = @()
        $mm = [regex]::Match($help, 'alias for the latest model \(e\.g\. ([^)]*)\)')
        if ($mm.Success) { $aliases = @([regex]::Matches($mm.Groups[1].Value, "'([\w.-]+)'") | ForEach-Object { $_.Groups[1].Value }) }
        $m.claude = @(@($aliases) + @('opus', 'sonnet', 'haiku') | Select-Object -Unique)
    }
    Write-Json $f $m
    return (Read-Json $f)
}
function Resolve-AgyModel([string]$effort) {
    if ($effort -eq 'max') { $effort = 'xhigh' }
    $have = @((Get-Models).agy)
    foreach ($pat in @($Cfg.agyModels)) {
        $c = $pat -replace '\{effort\}', $effort
        if ($have.Count -eq 0 -or $have -contains $c) { return $c }
    }
    if ($have.Count) { return $have[0] }
    return ''
}
function Resolve-CodexModel {
    if ($Cfg.codexModel) { return $Cfg.codexModel }
    $have = @((Get-Models).codex)
    if ($have.Count) { return $have[0] }
    return ''   # let codex use its own default
}
# gemini-helium-low, -medium, -high -> gemini-helium-{low,medium,high}
function Compress-Models([string[]]$list) {
    $order = @('none', 'low', 'medium', 'high', 'xhigh', 'max')
    $groups = [ordered]@{}
    foreach ($m in $list) {
        if ($m -match '^(.+)-(none|low|medium|high|xhigh|max)$') { $b = $Matches[1]; $e = $Matches[2] } else { $b = $m; $e = '' }
        if (-not $groups.Contains($b)) { $groups[$b] = New-Object System.Collections.ArrayList }
        if ($e) { [void]$groups[$b].Add($e) }
    }
    foreach ($b in $groups.Keys) {
        $es = @($groups[$b] | Sort-Object { $order.IndexOf($_) })
        if ($es.Count) { $b + '-{' + ($es -join ',') + '}' } else { $b }
    }
}

# ---------- limits ----------
function Get-AgyLimits {
    if (-not (Has 'agy')) { return @() }
    # /usage is a local slash command: it costs no tokens
    $raw = ('' | agy -p '/usage' --output-format json 2>$null) -join ''
    try { $j = $raw | ConvertFrom-Json } catch { return @() }
    foreach ($g in $j.command.data.groups) {
        foreach ($b in $g.buckets) {
            $win = 'week'; if ($b.window -eq '5h') { $win = '5h' }
            [pscustomobject]@{ tool = 'agy'; group = $g.name; window = $win; left = [double]$b.remaining_fraction; reset = ([datetime]$b.reset_time).ToString('s'); asOf = (Get-Date).ToString('s') }
        }
    }
}
function Get-CodexLimits {
    # Codex prints no limits without a model call, but every session file records the last rate-limit snapshot.
    $root = $env:CODEX_HOME; if (-not $root) { $root = Join-Path $HOME '.codex' }
    $dir = Join-Path $root 'sessions'
    if (-not (Test-Path $dir)) { return @() }
    $files = @()
    foreach ($y in (Get-ChildItem $dir -Directory | Sort-Object Name -Descending)) {
        foreach ($mo in (Get-ChildItem $y.FullName -Directory | Sort-Object Name -Descending)) {
            foreach ($d in (Get-ChildItem $mo.FullName -Directory | Sort-Object Name -Descending)) {
                $files = @(Get-ChildItem $d.FullName -Filter '*.jsonl' | Sort-Object LastWriteTime -Descending)
                if ($files.Count) { break }
            }
            if ($files.Count) { break }
        }
        if ($files.Count) { break }
    }
    foreach ($f in ($files | Select-Object -First 3)) {
        # Get-Content -Tail crawls on multi-MB files with long lines; read the last chunk of bytes instead
        $lines = @()
        foreach ($kb in 256, 4096) {
            $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
            try {
                $n = [math]::Min($fs.Length, [long]$kb * 1024); [void]$fs.Seek(-$n, 'End')
                $buf = New-Object byte[] $n; [void]$fs.Read($buf, 0, $n)
            } finally { $fs.Dispose() }
            $lines = @([Text.Encoding]::UTF8.GetString($buf) -split '\r?\n')
            if ($lines -match '"rate_limits":\{') { break }
        }
        for ($i = $lines.Count - 1; $i -ge 0; $i--) {
            if ($lines[$i] -notmatch '"rate_limits":\{') { continue }
            try { $o = $lines[$i] | ConvertFrom-Json } catch { continue }
            $rl = $o.payload.rate_limits; if (-not $rl) { $rl = $o.rate_limits }
            if (-not $rl) { continue }
            $asOf = $f.LastWriteTime; if ($o.timestamp) { $asOf = [datetime]$o.timestamp }
            foreach ($k in 'primary', 'secondary') {
                $x = $rl.$k; if (-not $x) { continue }
                $reset = [DateTimeOffset]::FromUnixTimeSeconds([long]$x.resets_at).LocalDateTime
                $left = 1 - ([double]$x.used_percent / 100)
                if ($reset -lt (Get-Date)) { $left = 1.0 }   # that window has reset since the snapshot
                $win = 'week'; if ([int]$x.window_minutes -lt 1440) { $win = "$([math]::Round([int]$x.window_minutes / 60))h" }
                [pscustomobject]@{ tool = 'codex'; group = 'ChatGPT plan'; window = $win; left = $left; reset = $reset.ToString('s'); asOf = $asOf.ToString('s') }
            }
            return
        }
    }
}
function Update-Limits {
    $rows = @(Get-AgyLimits) + @(Get-CodexLimits)
    Write-Json (Join-Path $State 'limits.json') ([ordered]@{ at = (Get-Date).ToString('s'); rows = $rows })
}
function Get-Limits { Read-Json (Join-Path $State 'limits.json') }
# Refuses to start an agent when its plan is nearly used up. Unknown limits never block.
function Assert-Quota([string]$tool, [string]$modelName) {
    $min = [double]$Cfg.minLimitPercent
    if ($Force -or $min -le 0) { return }
    $l = Get-Limits
    if (-not $l -or ((Get-Date) - [datetime]$l.at).TotalMinutes -gt 10) { Update-Limits; $l = Get-Limits }
    $rows = @($l.rows | Where-Object { $_ -and $_.tool -eq $tool })
    # agy has a quota per model family: "gemini-..." uses the "Gemini Models" group
    $family = ($modelName -split '-')[0]
    if ($family) { $own = @($rows | Where-Object { $_.group -like "*$family*" }); if ($own.Count) { $rows = $own } }
    $low = @($rows | Where-Object { [datetime]$_.reset -gt (Get-Date) -and ([double]$_.left * 100) -lt $min } | Sort-Object { [double]$_.left })
    if ($low.Count) {
        $x = $low[0]
        throw ('{0} has only {1:P0} of its {2} limit left (resets {3}). Not started: wait, do it yourself, or pass -Force. The floor is minLimitPercent ({4}) in config.json' -f $tool, [double]$x.left, $x.window, (Format-When $x.reset), $min)
    }
}

# ---------- history ----------
# One line per finished run; "trio stats" adds them up. The runner writes its own line when it ends.
function Get-HistoryFile { Join-Path $State 'history.jsonl' }
function Add-History($a) {
    $mins = 0; if ($a.started) { $mins = [math]::Round(((Get-Date) - [datetime]$a.started).TotalMinutes, 2) }
    $line = [ordered]@{ at = (Get-Date).ToString('s'); name = $a.name; role = $a.role; model = $a.model; effort = $a.effort; state = $a.state; tokens = 0; minutes = $mins } | ConvertTo-Json -Compress
    for ($i = 0; $i -lt 20; $i++) { try { [IO.File]::AppendAllText((Get-HistoryFile), $line + $NL); return } catch { Start-Sleep -Milliseconds 100 } }
}
function Show-Stats {
    $f = Get-HistoryFile
    $runs = @(); if (Test-Path $f) { $runs = @(Get-Content $f | ForEach-Object { try { $_ | ConvertFrom-Json } catch { } } | Where-Object { $_ }) }
    if (-not $runs.Count) { 'No finished runs recorded yet.'; return }
    $fmt = '  {0,-16} {1,-6} {2,5} {3,7} {4,8} {5,9} {6,9} {7,8}'
    $row = {
        param($label, $role, $g)
        $bad = @($g | Where-Object { $_.state -in 'failed', 'lost' })
        $tok = [double]($g | Measure-Object tokens -Sum).Sum
        $fmt -f $label, $role, $g.Count, $bad.Count, ('{0:P0}' -f ($bad.Count / $g.Count)), (Format-Tokens $tok), (Format-Tokens ($tok / $g.Count)), ('{0:0.0}m' -f ($g | Measure-Object minutes -Average).Average)
    }
    $fmt -f 'agent', 'tool', 'runs', 'failed', 'fail %', 'tokens', 'per run', 'avg time'
    $groups = @($runs | Group-Object name, role | Sort-Object { ($_.Group | Measure-Object tokens -Sum).Sum } -Descending)
    foreach ($g in $groups) { & $row $g.Group[0].name $g.Group[0].role @($g.Group) }
    & $row 'TOTAL' '' $runs
    $wasted = [double](@($runs | Where-Object { $_.state -eq 'failed' }) | Measure-Object tokens -Sum).Sum
    if ($wasted) { "  $(Format-Tokens $wasted) tokens went to failed runs. Their logs say why: .trio\logs" }
    foreach ($g in $groups) {
        $ok = @($g.Group | Where-Object { $_.role -eq 'agy' -and $_.state -eq 'done' })
        if ($ok.Count -and ($ok | Measure-Object tokens -Average).Average -lt 35000) { "  $($g.Group[0].name): small runs. Most of an agy run under 35k tokens is startup cost, so put more work in each brief." }
    }
}

# ---------- cleanup ----------
# Closes the panes of finished agents and moves old records to .trio/archive, so the board stays short.
# Memory, results and logs stay; an archived name keeps its memory and can still -Resume.
# Marks agents whose pane is gone (closed by hand, or the whole session ended in a reboot) as lost.
function Update-Lost {
    if (-not (Has 'tmux')) { return 0 }
    $lost = 0; $live = @()
    tmux has-session -t $Session 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        $live = @(tmux list-panes -s -t $Session -F '#{pane_id}' 2>$null | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
        if (-not $live.Count) { return 0 }   # a live session always has a pane, so the query itself failed
    }
    foreach ($a in Get-Agents) {
        if (-not (Is-Live $a) -or -not $a.pane -or ($live -contains $a.pane)) { continue }
        $f = Get-AgentFile $a.name
        $since = (Get-Item $f).LastWriteTime; if ($a.started) { $since = [datetime]$a.started }
        if (((Get-Date) - $since).TotalMinutes -le 1) { continue }
        $a.state = 'lost'; $a.finished = (Get-Date).ToString('s'); $a.pane = $null; Write-Json $f $a; Add-History $a; $lost++
    }
    return $lost
}
function Invoke-Clean([switch]$Manual) {
    $closed = 0; $archived = 0
    $lost = Update-Lost
    foreach ($a in Get-Agents) {
        $f = Get-AgentFile $a.name
        if (Is-Live $a) { continue }
        $mins = Finished-Minutes $a
        if ($a.pane -and ($Manual -or $mins -ge [double]$Cfg.autoClosePaneMinutes)) {
            tmux kill-pane -t $a.pane 2>$null | Out-Null
            $a.pane = $null; Write-Json $f $a; $closed++
        }
        $limitH = [double]$Cfg.archiveAfterHours; if ($Manual) { $limitH = $OlderThanHours }
        if ($All -or ($mins / 60) -ge $limitH) {
            Move-Item -Force $f (Join-Path $State "archive\$($a.name).json"); $archived++
        }
    }
    if ($closed -and (Has 'tmux')) { Retile }
    if ($Manual) {
        $msg = "closed $closed pane(s), archived $archived agent(s)"
        if ($lost) { $msg += ", marked $lost lost" }
        $msg + '. Memory, results and logs are kept.'
    }
}

# ---------- spawn ----------
function New-Worktree([string]$n) {
    $root = Resolve-InProject $Cfg.worktreeRoot
    if (-not $root) { $root = Join-Path (Split-Path -Parent $Proj) "$(Split-Path -Leaf $Proj)-trio" }
    $path = Join-Path $root $n
    if (-not (Test-Path $path)) {
        New-Item -ItemType Directory -Force -Path $root | Out-Null
        git -C $Proj worktree prune 2>&1 | Out-Null   # forget worktrees whose folder was deleted by hand
        git -C $Proj show-ref --verify --quiet "refs/heads/trio/$n"
        # keep an existing branch: resetting it to HEAD would drop the commits on it
        if ($LASTEXITCODE -eq 0) { $out = git -C $Proj worktree add $path "trio/$n" 2>&1 }
        else { $out = git -C $Proj worktree add -b "trio/$n" $path HEAD 2>&1 }
        if (-not (Test-Path $path)) { throw "git worktree add failed for ${path}: $out" }
    }
    return $path
}
function Start-Agent {
    if (-not $Name) { throw '-Name is required (name agents by speciality, e.g. ui, trace, tests: each name keeps its own memory)' }
    if ($Name -notmatch '^[\w.-]+$') { throw '-Name may hold only letters, digits, dot, dash and underscore' }
    if (-not $Task -and -not $Brief) { throw 'Give -Task "..." or -Brief path.md' }
    # searching needs less thinking than editing, and advice needs the most
    if (-not $Effort) { if ($Role -eq 'codex') { $Effort = $Cfg.effortAdvisor } elseif ($Mode -eq 'plan') { $Effort = $Cfg.effortPlan } else { $Effort = $Cfg.effortWork } }
    Invoke-Clean
    $old = Get-Agent $Name
    if ($old -and (Is-Live $old)) { throw "$Name is still running (trio stop -Name $Name)" }
    if (-not $old) { $old = Read-Json (Join-Path $State "archive\$Name.json") }

    $taskText = $Task
    if ($Brief) { $taskText = Get-Content (Resolve-Path $Brief) -Raw }
    $memFile = Join-Path $State "memory\$Name.md"
    if (-not (Test-Path $memFile)) { Set-Content -Path $memFile -Encoding UTF8 -Value '(empty: this is your first task)' }

    if ($Model) { $agentModel = $Model } elseif ($Role -eq 'codex') { $agentModel = Resolve-CodexModel } else { $agentModel = Resolve-AgyModel $Effort }
    if ($Role -eq 'agy' -and -not $agentModel) { throw 'No agy model found: run "agy models" and pass -Model' }
    Assert-Quota $Role $agentModel

    $cwd = $Proj
    if ($Worktree) { $cwd = New-Worktree $Name }
    elseif ($Resume -and $old -and $old.cwd -and (Test-Path $old.cwd) -and $old.cwd -ne $Proj) { $cwd = $old.cwd }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $briefFile = Join-Path $State "briefs\$Name-$stamp.md"
    $headerFile = Resolve-InProject $Cfg.briefHeader
    if ($headerFile -and -not (Test-Path $headerFile)) { throw "briefHeader not found: $headerFile" }
    if (-not $headerFile) { $headerFile = Join-Path $State 'brief-header.md' }
    if (-not (Test-Path $headerFile)) { $headerFile = Join-Path $Tool 'lib\brief-header.md' }
    $where = "Your working directory is $cwd."
    if ($cwd -ne $Proj) { $where += " It is your own git worktree on branch trio/$Name; change files only there." }
    $roleText = 'Antigravity worker'; if ($Role -eq 'codex') { $roleText = 'Codex advisor' }
    $shown = $agentModel; if (-not $shown) { $shown = 'codex default' }
    # headless agy denies every shell command outside auto mode, and a denial ends the run; this goes last so it wins over the task
    $limits = ''
    if ($Role -eq 'agy' -and $Mode -ne 'auto') { $limits = "## No shell in this run`nDo not run any command, not even to check a version or run your tests, whatever the task says. It would be denied and end your run. Use only your tools for reading, searching and writing files. Under Result, list the commands the lead should run to check your work." }
    $body = @"
$(Get-Content $headerFile -Raw)

## Who you are
Agent name: $Name. Role: $roleText. Model: $shown. $where

## Team memory (shared)
$(Get-Content $TeamMemory -Raw)

## Your memory ($memFile)
$(Get-Content $memFile -Raw)

## Your task
$taskText

$limits
"@
    Set-Content -Path $briefFile -Value $body -Encoding UTF8

    $conv = $null; $tokens = 0
    if ($old) { $tokens = [int]$old.tokens; if ($old.role -eq $Role) { $conv = $old.conversation_id } }   # agy and codex can't resume each other
    if ($Resume -and -not $conv) { W "  no earlier $Role conversation for ${Name}: starting a new one" 'Yellow' }
    $agent = [ordered]@{
        name = $Name; role = $Role; model = $agentModel; effort = $Effort; mode = $Mode; sandbox = $Sandbox; cwd = $cwd
        resume = [bool]$Resume; conversation_id = $conv; tokens = $tokens
        briefFile = $briefFile; memoryFile = $memFile; state = 'queued'; started = $null; finished = $null; pane = $null
    }
    $af = Get-AgentFile $Name
    Write-Json $af $agent
    Remove-Item (Join-Path $State "archive\$Name.json") -ErrorAction SilentlyContinue

    $pane = Open-Pane $cwd (Get-PaneCommand (Join-Path $Tool 'lib\run-agent.ps1') "-AgentFile $(Q $af)")
    $a = Get-Agent $Name; $a.pane = $pane; Write-Json $af $a
    "spawned $Name ($shown) in pane $pane. Watch: trio attach   Result later: trio result -Name $Name"
}

# ---------- board ----------
function Format-Tokens($t) {
    $n = [double]$t
    if ($n -ge 1000000) { return '{0:0.#}M' -f ($n / 1000000) }
    if ($n -ge 1000) { return '{0:0.#}k' -f ($n / 1000) }
    return [string][int]$n
}
function Format-When([string]$s) {
    if (-not $s) { return '' }
    $t = [datetime]$s
    if ($t.Date -eq (Get-Date).Date) { return $t.ToString('HH:mm') }
    return $t.ToString('ddd HH:mm')
}
function Write-Rule([string]$title) {
    $w = 78
    W "  $title " 'Cyan' -n
    W ((G 0x2500) * [math]::Max(3, $w - $title.Length - 3)) 'DarkGray'
}
function Write-Bar([double]$frac, [int]$width = 12) {
    $frac = [math]::Max([double]0, [math]::Min([double]1, $frac))   # int literals would pick the int overload and round
    $n = [int][math]::Round($frac * $width)
    $c = 'Green'; if ($frac -lt 0.5) { $c = 'Yellow' }; if ($frac -lt 0.2) { $c = 'Red' }
    W ((G 0x2588) * $n) $c -n; W ((G 0x2591) * ($width - $n)) 'DarkGray' -n
    W (' {0,4:P0}' -f $frac) $c -n
}
function Show-Limits {
    Write-Rule 'Limits'
    $l = Get-Limits
    if (-not $l) { W '    fetching... (trio usage)' 'DarkGray'; return }
    foreach ($t in 'agy', 'codex') {
        $rows = @($l.rows | Where-Object { $_.tool -eq $t } | Sort-Object { $_.window -ne '5h' })
        W ('    {0,-7}' -f $t) 'White' -n
        if (-not $rows.Count) {
            $hint = 'no data'; if ($t -eq 'codex') { $hint = 'no data yet (shows after the first codex run)' }
            W $hint 'DarkGray'; continue
        }
        foreach ($r in $rows) {
            W (' {0,-5}' -f $r.window) 'Gray' -n
            Write-Bar $r.left
            if ([datetime]$r.reset -lt (Get-Date)) { W ('  {0,-17}' -f 'reset since') 'DarkGray' -n } else { W ('  resets {0,-10}' -f (Format-When $r.reset)) 'DarkGray' -n }
        }
        if ($t -eq 'codex') { W ('  as of ' + (Format-When $rows[0].asOf)) 'DarkGray' -n }
        W ''
    }
    W ('    {0,-7} ' -f 'claude') 'White' -n; W 'type /usage inside Claude Code' 'DarkGray'
}
function Show-Models {
    Write-Rule 'Models'
    $m = Get-Models
    foreach ($t in 'agy', 'codex', 'claude') {
        $list = @($m.$t)
        $ver = $m.versions.$t
        W ('    {0,-7}' -f $t) 'White' -n
        if (-not $list.Count) { if ($ver) { W ' (model list unavailable)' 'DarkGray' } else { W ' not installed' 'DarkGray' }; continue }
        $parts = @(Compress-Models $list)
        if ($t -eq 'codex' -and $parts.Count -gt 5) { $parts = @($parts[0..4]) + "+$($parts.Count - 5) more" }
        W (' ' + ($parts -join '  ')) 'Gray' -n
        if ($ver) { W "   v$ver" 'DarkGray' -n }
        W ''
    }
    $d = '    default worker ' + (Resolve-AgyModel $Cfg.effortWork)
    $dc = Resolve-CodexModel; if ($dc) { $d += "   advisor $dc" }
    W $d 'DarkCyan'
}
function Write-AgentRow($a) {
    $glyph = @{ running = (G 0x25CF); queued = (G 0x25CB); done = (G 0x2713); failed = (G 0x2717); stopped = (G 0x25A0); lost = '?' }[$a.state]
    $color = @{ running = 'Yellow'; queued = 'DarkYellow'; done = 'Green'; failed = 'Red'; stopped = 'DarkGray'; lost = 'Magenta' }[$a.state]
    if (-not $glyph) { $glyph = ' '; $color = 'Gray' }
    $mins = ''
    if ($a.started) { $end = Get-Date; if ($a.finished) { $end = [datetime]$a.finished }; $mins = '{0:0.0}m' -f ($end - [datetime]$a.started).TotalMinutes }
    $when = ''; if ($a.finished) { $when = Format-When $a.finished }
    $model = "$($a.model)"; if (-not $model) { $model = 'default' }
    W "    $glyph " $color -n
    W ('{0,-16}' -f $a.name) 'White' -n
    W ('{0,-6}{1,-26}' -f $a.role, $model) 'Gray' -n
    W ('{0,-8}' -f $a.state) $color -n
    W ('{0,7} {1,7}  {2,-6}{3}' -f $mins, (Format-Tokens $a.tokens), "$($a.pane)", $when) 'DarkGray'
}
function Show-Agents {
    $all = Get-Agents
    $active = @($all | Where-Object { Is-Live $_ } | Sort-Object name)
    $done = @($all | Where-Object { -not (Is-Live $_) } | Sort-Object { if ($_.finished) { [datetime]$_.finished } else { [datetime]0 } } -Descending)
    $archivedCount = @(Get-ChildItem (Join-Path $State 'archive') -Filter *.json).Count
    Write-Rule "Running ($($active.Count))"
    if ($active.Count) { $active | ForEach-Object { Write-AgentRow $_ } } else { W '    nobody is running' 'DarkGray' }
    $keep = [int]$Cfg.keepFinished
    Write-Rule "Recent ($([math]::Min($keep, $done.Count)) of $($done.Count))"
    if ($done.Count) { $done | Select-Object -First $keep | ForEach-Object { Write-AgentRow $_ } } else { W '    none yet' 'DarkGray' }
    $note = @()
    if ($done.Count -gt $keep) { $note += "$($done.Count - $keep) older hidden" }
    if ($archivedCount) { $note += "$archivedCount archived" }
    if ($note.Count) { W ('    ' + ($note -join ', ') + '  (trio clean tidies up; names keep their memory)') 'DarkGray' }
}
function Show-Board([switch]$Live) {
    W ''
    W '  TrioPulse' 'Magenta' -n
    W ("  $(G 0x00B7)  $(Split-Path -Leaf $Proj)  $(G 0x00B7)  session $Session") 'Gray' -n
    W ('   ' + (Get-Date -Format 'HH:mm:ss')) 'DarkGray'
    W ''
    Show-Limits; W ''
    Show-Models; W ''
    Show-Agents
    if ($Live) { W ''; W '  Ctrl+b n / p  next / previous window    Ctrl+b d  detach    trio clean  tidy up' 'DarkGray' }
}

# ---------- terminal launcher ----------
# Tells the Claude tab that it leads a trio team; without this it tends to use its own subagents, which the board can't show.
function Get-LeadCommand {
    $prompt = Join-Path $Tool 'lib\lead-prompt.md'
    # double quotes and line breaks don't survive every way of launching claude, so drop them
    $call = "claude --append-system-prompt ((Get-Content -Raw -Encoding UTF8 $(Q $prompt)) -replace '`"', '' -replace '\s+', ' ')"
    return @($Shell, '-NoExit', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($call)))
}
function Start-Terminal {
    Ensure-Session
    $attach = (Get-PaneCommand $PSCommandPath "-Project $(Q $Proj) attach") -split ' '
    if ($OnWindows -and (Has 'wt')) {
        $claudeDir = Resolve-InProject $Cfg.claudeDir; if (-not $claudeDir) { $claudeDir = $Proj }
        $a = @('-w', $Session)
        if (-not $NoClaude -and (Has 'claude')) { $a += @('new-tab', '--title', 'Claude', '--suppressApplicationTitle', '-d', $claudeDir) + (Get-LeadCommand) + ';' }
        $a += @('new-tab', '--title', 'Board', '--suppressApplicationTitle', '-d', $Proj) + $attach
        $a += @(';', 'new-tab', '--title', 'Shell', '-d', $Proj, $Shell, '-NoExit')
        & wt @a
        $tabs = 'Board, Shell'; if ($a -contains 'Claude') { $tabs = 'Claude, ' + $tabs }
        "Opened Windows Terminal window '$Session' with tabs: $tabs."
    } else {
        W 'Windows Terminal not found: opening the board here. Run claude in another terminal.' 'Yellow'
        tmux attach -t $Session
    }
}

function Show-Doctor {
    $rows = @(
        @{ c = 'tmux'; why = 'panes (psmux on Windows)'; fix = 'winget install marlocarlo.psmux  |  brew install tmux  |  apt install tmux' },
        @{ c = 'agy'; why = 'Antigravity workers'; fix = 'winget install Google.AntigravityCLI, then: agy login' },
        @{ c = 'codex'; why = 'Codex advisor'; fix = 'npm install -g @openai/codex, then: codex login' },
        @{ c = 'claude'; why = 'the lead'; fix = 'see https://claude.com/claude-code' },
        @{ c = 'git'; why = 'project root, worktrees'; fix = 'https://git-scm.com' },
        @{ c = 'wt'; why = 'trio start tabs (optional)'; fix = 'winget install Microsoft.WindowsTerminal' }
    )
    foreach ($r in $rows) {
        $ok = Has $r.c
        if ($ok) { W "  $(G 0x2713) " 'Green' -n } else { W "  $(G 0x2717) " 'Red' -n }
        W ('{0,-8}{1,-28}' -f $r.c, $r.why) 'Gray' -n
        if ($ok) { W '' } else { W $r.fix 'Yellow' }
    }
    W "  project  $Proj" 'DarkGray'
    # trio reads each CLI's own output. An update can change that format, so check that it still parses.
    W ''; W '  Checking that trio can still read each CLI...' 'DarkGray'
    $m = Get-Models -Force
    $checks = @()
    if (Has 'agy') {
        $checks += @{ t = 'agy models'; n = @($m.agy).Count; fix = 'run "agy models". Signed in? If it lists models, its format changed' }
        $checks += @{ t = 'agy limits'; n = @(Get-AgyLimits).Count; fix = 'run "agy -p /usage". Signed in? If it shows limits, its format changed' }
    }
    if (Has 'codex') {
        $checks += @{ t = 'codex models'; n = @($m.codex).Count; fix = 'run "codex debug models". If it prints JSON, its format changed' }
        $checks += @{ t = 'codex limits'; n = @(Get-CodexLimits).Count; fix = 'normal before your first Codex run. Otherwise the session format changed' }
    }
    foreach ($k in $checks) {
        if ($k.n) { W "  $(G 0x2713) " 'Green' -n; W ('{0,-14}{1} found' -f $k.t, $k.n) 'Gray' } else { W '  ! ' 'Yellow' -n; W ('{0,-14}' -f $k.t) 'Gray' -n; W $k.fix 'Yellow' }
    }
}

function Show-Help {
@"
TrioPulse  -  Claude leads, Codex advises, Antigravity works. Each agent in its own pane.

  trio start [-NoClaude]          open Windows Terminal: Claude, Board, Shell tabs
  trio attach                     open the board in this terminal (Ctrl+b d to leave)
  trio spawn -Name ui -Task "..." | -Brief brief.md
             [-Role agy|codex] [-Model m] [-Effort low|medium|high|xhigh|max]
             [-Mode plan|accept-edits|auto] [-Sandbox read-only|workspace-write]
             [-Worktree] [-Resume] [-Force]   -Force ignores the low-limit guard
  trio ask   -Task "..." | -Brief brief.md [-Name advisor] [-Resume]   Codex, read-only
  trio wait  -Names ui,tests [-TimeoutMin 60]
  trio result -Name ui [-Full]    the agent's final message, shortened unless -Full
  trio stop  -Name ui
  trio status                     the board, once
  trio clean [-All] [-OlderThanHours 0]   close finished panes, archive finished agents
  trio stats                      runs, failures and tokens per agent
  trio usage                      agy and codex limits
  trio models [-Refresh]          models each CLI offers right now
  trio doctor                     check what is installed

Project: the git root of the current folder (or -Project / TRIO_PROJECT). State: <project>\.trio
"@
}

switch ($Command) {
    'help' { Show-Help }
    'doctor' { Show-Doctor }
    'start' { Start-Terminal }
    'board' { Ensure-Session; "Session $Session ready. Watch: trio attach" }
    'attach' { Ensure-Session; tmux attach -t $Session }
    'spawn' { Start-Agent }
    'ask' { if (-not $Name) { $Name = 'advisor' }; $Role = 'codex'; Start-Agent }
    'models' {
        $m = Get-Models -Force:$Refresh
        foreach ($t in 'agy', 'codex', 'claude') {
            $v = ''; if ($m.versions.$t) { $v = 'v' + $m.versions.$t }
            "$t $v"
            @($m.$t) | ForEach-Object { "  $_" }
        }
    }
    'stats' { Show-Stats }
    '_limits' { Update-Limits }
    'usage' {
        Update-Limits
        $l = Get-Limits
        foreach ($r in $l.rows) {
            $asOf = ''; if ($r.tool -eq 'codex') { $asOf = ' (as of ' + (Format-When $r.asOf) + ')' }
            '{0,-6} {1,-14} {2,-5} {3,4:P0} left, resets {4}{5}' -f $r.tool, $r.group, $r.window, $r.left, (Format-When $r.reset), $asOf
        }
        if (-not $l.rows) { 'No limits found (are agy / codex signed in?)' }
    }
    'status' {
        if (-not $Watch) { Show-Board; return }
        # The board pane: query the models once at start, then refresh limits in the background
        W '  Querying models from agy, codex and claude...' 'DarkGray'
        Get-Models -Force | Out-Null
        $job = $null; $lastClean = [datetime]0
        while ($true) {
            $l = Get-Limits
            $stale = (-not $l) -or (((Get-Date) - [datetime]$l.at).TotalSeconds -ge [int]$Cfg.limitsRefreshSeconds)
            if ($stale -and (-not $job -or $job.State -ne 'Running')) {
                if ($job) { Remove-Job $job -Force -ErrorAction SilentlyContinue }
                $job = Start-Job -ScriptBlock { param($s, $p) & $s -Project $p _limits | Out-Null } -ArgumentList $PSCommandPath, $Proj
            }
            if (((Get-Date) - $lastClean).TotalSeconds -ge 60) { Invoke-Clean; $lastClean = Get-Date }
            Clear-Host
            Show-Board -Live
            Start-Sleep 5
        }
    }
    'wait' {
        if (-not $Names) { throw '-Names is required' }
        $Names = @($Names | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $deadline = (Get-Date).AddMinutes($TimeoutMin)
        do {
            Update-Lost | Out-Null   # a closed pane never finishes: don't wait for it
            $pending = @($Names | Where-Object { $x = Get-Agent $_; $x -and (Is-Live $x) })
            if ($pending.Count -eq 0) { break }
            Start-Sleep 3
        } while ((Get-Date) -lt $deadline)
        foreach ($n in $Names) {
            $x = Get-Agent $n
            if ($x) { '{0,-16} {1,-8} {2}' -f $n, $x.state, (Join-Path $State "results\$n.md") } else { '{0,-16} unknown' -f $n }
        }
        if ($pending.Count -gt 0) { "Still running after $TimeoutMin min: $($pending -join ', ')"; exit 2 }
    }
    'result' {
        if (-not $Name) { throw '-Name is required' }
        $f = Join-Path $State "results\$Name.md"
        if (Test-Path $f) {
            if ($Full) { Get-Content $f -Raw -Encoding UTF8; return }
            # the memory section is already saved, and a long answer costs the lead quota to read
            $text = [regex]::Replace((Get-Content $f -Raw -Encoding UTF8), '(?ms)^##\s*Memory\s*\r?\n.*\z', '').TrimEnd()
            $lines = @($text -split '\r?\n'); $max = [int]$Cfg.resultLines
            if ($max -gt 0 -and $lines.Count -gt $max) { $lines[0..($max - 1)]; "... $($lines.Count - $max) more lines: trio result -Name $Name -Full" } else { $lines }
        } else { "No result for $Name yet. Log: " + (Join-Path $State "logs\$Name.log") }
    }
    'stop' {
        if (-not $Name) { throw '-Name is required' }
        $a = Get-Agent $Name
        if (-not $a) { "no agent named $Name"; return }
        $wasLive = Is-Live $a
        if ($a.pane) { tmux kill-pane -t $a.pane 2>$null | Out-Null; Retile }
        $a.state = 'stopped'; $a.pane = $null; $a.finished = (Get-Date).ToString('s'); Write-Json (Get-AgentFile $Name) $a
        if ($wasLive) { Add-History $a }
        "stopped $Name"
    }
    'clean' { Invoke-Clean -Manual }
}
