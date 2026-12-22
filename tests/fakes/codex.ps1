# Stands in for the Codex CLI.
$all = $args -join ' '
if ($all -eq '--version') { 'codex-cli 0.177.4'; exit 0 }
if ($env:FAKE_BROKEN) { 'something completely different'; exit 0 }
if ($all -eq 'debug models') { '{"models":[{"slug":"gpt-a","visibility":"list"},{"slug":"gpt-hidden","visibility":"hide"},{"slug":"gpt-b","visibility":"list"}]}'; exit 0 }
Add-Content (Join-Path $env:FAKE_DIR 'codex-args.txt') $all
$out = $args[[array]::IndexOf($args, '-o') + 1]
'session id: 01234567-89ab-cdef-0123-456789abcdef'
Set-Content $out "## Result`nLGTM`n`n## Memory`nunchanged"
'tokens used'
'1,234'
exit 0
