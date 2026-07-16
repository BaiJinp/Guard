param(
    [string]$TargetPath = ".",
    [string[]]$Tools = @("codex"),
    [ValidateSet("generic", "openspec")]
    [string]$Standard = "generic",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "scripts\install-ai-guard.ps1"
if (-not (Test-Path -LiteralPath $script)) {
    throw "Missing installer script: $script"
}

& $script -TargetPath $TargetPath -Tools $Tools -Standard $Standard -Force:$Force
exit $LASTEXITCODE
