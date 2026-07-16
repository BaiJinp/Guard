# AI Guard Smoke Test Fixtures

Tests in `tests/run-ai-guard-smoke-tests.ps1` create temporary Git repositories under `$env:TEMP`, install AI Guard into them, create minimal docs and source files, and run gate commands to verify expected pass/fail behavior.

## How It Works

1. Test runner creates a temp directory
2. `git init` to make it a repo
3. `.\install.ps1` to install AI Guard
4. Create fixture docs/source files per scenario
5. Run gate commands
6. Assert expected results
7. Cleanup (unless `-KeepTemp`)

## Running Tests

```powershell
.\tests\run-ai-guard-smoke-tests.ps1
```

Keep temp dirs for debugging:

```powershell
.\tests\run-ai-guard-smoke-tests.ps1 -KeepTemp
```
