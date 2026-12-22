# Contributing

**Report a problem:** open an issue with the output of `trio doctor`. If an agent failed, add the last lines of `.trio/logs/<name>.log`. Remove private code and paths first.

**Send a change:**

1. Keep it working in Windows PowerShell 5.1 as well as PowerShell 7.
2. Add or update a test in `tests/run-tests.ps1`. The fake CLIs in `tests/fakes` mean tests spend no quota.
3. Run `powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1`.
4. Open a pull request that says what changes for the user.

Reports from macOS and Linux are especially welcome, as those are untested.
