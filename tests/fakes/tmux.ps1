# Stands in for tmux / psmux. Live panes are the lines of panes.txt; no file means no session.
$panes = Join-Path $env:FAKE_DIR 'panes.txt'
$list = @(); if (Test-Path $panes) { $list = @(Get-Content $panes) }
switch ($args[0]) {
    'has-session' { if (Test-Path $panes) { exit 0 } else { exit 1 } }
    'new-session' { Set-Content $panes '%0' }
    'list-windows' { 'board 1'; if ($list.Count -gt 1) { "agents1 $($list.Count - 1)" } }
    'list-panes' { $list }
    { $_ -in 'split-window', 'new-window' } { $id = "%$($list.Count)"; Add-Content $panes $id; Set-Content (Join-Path $env:FAKE_DIR 'last-command.txt') $args[-1]; $id }
    'kill-pane' { Set-Content $panes @($list | Where-Object { $_ -ne $args[2] }) }
}
exit 0
