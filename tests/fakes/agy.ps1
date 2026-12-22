# Stands in for the Antigravity CLI. Output copied in shape from agy 1.6.2.
$all = $args -join ' '
if ($all -eq '--version') { '1.6.2'; exit 0 }
if ($env:FAKE_BROKEN) { 'something completely different'; exit 0 }
if ($all -eq 'models') { "gemini-helium-high`tHelium"; "gemini-helium-medium`tHelium"; "gemini-helium-low`tHelium"; "gemini-4-hydrogen-high`tHydrogen"; exit 0 }
if ($all -like '-p /usage*') {
    $left = '0.83'; if ($env:FAKE_LEFT) { $left = $env:FAKE_LEFT }
    '{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.83,"reset_time":"2030-01-01T05:00:00Z"},{"window":"weekly","remaining_fraction":0.9,"reset_time":"2030-01-05T05:00:00Z"}]}]}}}'.Replace('0.83', $left)
    exit 0
}
Add-Content (Join-Path $env:FAKE_DIR 'agy-args.txt') $all
'{"event":"init","conversation_id":"conv-agy-1","init":{"model":"gemini-helium-high"}}'
if ($env:FAKE_DENIED -eq 'always' -or ($env:FAKE_DENIED -eq 'once' -and $all -notlike '*--conversation*')) { '{"event":"result","result":{"status":"SUCCESS","response":"","duration_seconds":1,"usage":{"total_tokens":10},"denied_actions":[{"action":"mcp","display_name":"McpTool"}]}}'; exit 0 }
'{"event":"result","result":{"conversation_id":"conv-agy-1","status":"SUCCESS","response":"## Result\nPLUM\n\n## Memory\nnotes live in notes.txt\n","duration_seconds":1.5,"usage":{"total_tokens":1200}}}'
exit 0
