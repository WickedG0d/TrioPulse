# Stands in for Windows Terminal: records how it was called.
Set-Content (Join-Path $env:FAKE_DIR 'wt-args.txt') ($args -join ' ')
exit 0
