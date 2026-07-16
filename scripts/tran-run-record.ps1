param(
    [string]$GuardResultJson,
    [string]$OutputDirectory = ".\.ai-guard\runs",
    [string]$RunId = "",
    [int]$RetentionDays = 0,
    [switch]$Markdown
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($GuardResultJson)) {
    Write-Host "[FAIL] GuardResultJson is required." -ForegroundColor Red
    exit 1
}

if (Test-Path -LiteralPath $GuardResultJson) {
    $raw = Get-Content -Raw -Encoding UTF8 -LiteralPath $GuardResultJson
} else {
    $raw = $GuardResultJson
}

$guard = $raw | ConvertFrom-Json
$trace = if ($guard.trace) {
    $guard.trace
} else {
    [pscustomobject]@{
        changeId = ""
        specPath = ""
        requirementPath = ""
        taskPlanPath = ""
        trigger = "manual"
        reGate = $false
        requestedStage = ""
        stage = "full"
    }
}
if ([string]::IsNullOrWhiteSpace($RunId)) {
    $RunId = Get-Date -Format "yyyyMMdd-HHmmss"
}

if ($RetentionDays -gt 0 -and (Test-Path -LiteralPath $OutputDirectory)) {
    $cutoff = (Get-Date).AddDays(-1 * $RetentionDays)
    Get-ChildItem -LiteralPath $OutputDirectory -Directory -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match '^\d{8}-\d{6}$' -and $_.LastWriteTime -lt $cutoff
    } | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force
    }
}

$runDir = Join-Path $OutputDirectory $RunId
New-Item -ItemType Directory -Path $runDir -Force | Out-Null

$changedFiles = @()
if ($guard.risk -and $guard.risk.evidence -and $guard.risk.evidence.changedFiles) {
    $changedFiles = @($guard.risk.evidence.changedFiles)
} elseif ($guard.evidence -and $guard.evidence.changedFiles) {
    $changedFiles = @($guard.evidence.changedFiles)
}

$blockingReasons = @()
$warnings = @()
foreach ($gate in @($guard.gates)) {
    if ($gate.blockingReasons) { $blockingReasons += @($gate.blockingReasons) }
    if ($gate.warnings) { $warnings += @($gate.warnings) }
}
if ($guard.blockingReasons) { $blockingReasons += @($guard.blockingReasons) }
if ($guard.warnings) { $warnings += @($guard.warnings) }

$record = [pscustomobject]@{
    schemaVersion = "1.0"
    version = if ($guard.version) { $guard.version } else { "unknown" }
    runId = $RunId
    tool = "ai-guard"
    effectiveLevel = $guard.effectiveLevel
    status = $guard.status
    changeId = $trace.changeId
    specPath = $trace.specPath
    requirementPath = $trace.requirementPath
    taskPlanPath = $trace.taskPlanPath
    trigger = $trace.trigger
    reGate = $trace.reGate
    requestedStage = if ($trace.PSObject.Properties["requestedStage"]) { $trace.requestedStage } else { "" }
    stage = if ($trace.PSObject.Properties["stage"]) { $trace.stage } else { "full" }
    gates = @($guard.gates)
    changedFiles = @($changedFiles | Sort-Object -Unique)
    blockingReasons = @($blockingReasons | Where-Object { $_ } | Sort-Object -Unique)
    warnings = @($warnings | Where-Object { $_ } | Sort-Object -Unique)
    createdAt = (Get-Date).ToString("o")
}

$jsonPath = Join-Path $runDir "run-record.json"
$record | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $jsonPath -Encoding UTF8

if ($Markdown) {
    $summaryPath = Join-Path $runDir "summary.md"
    $lines = @(
        "# AI Guard Run Record",
        "",
        "- Run ID: $RunId",
        "- Version: $($record.version)",
        "- Status: $($record.status)",
        "- Effective Level: $($record.effectiveLevel)",
        "- Change ID: $($record.changeId)",
        "- Trigger: $($record.trigger)",
        "- Re-Gate: $($record.reGate)",
        "- Stage: $($record.stage)",
        "- Requested Stage: $($record.requestedStage)",
        "- Spec Path: $($record.specPath)",
        "- Requirement Path: $($record.requirementPath)",
        "- Task Plan Path: $($record.taskPlanPath)",
        "",
        "## Blocking Reasons",
        ""
    )
    if ($record.blockingReasons.Count -eq 0) {
        $lines += "- None"
    } else {
        $lines += @($record.blockingReasons | ForEach-Object { "- $_" })
    }
    $lines += @("", "## Warnings", "")
    if ($record.warnings.Count -eq 0) {
        $lines += "- None"
    } else {
        $lines += @($record.warnings | ForEach-Object { "- $_" })
    }
    $lines | Set-Content -LiteralPath $summaryPath -Encoding UTF8
}

[pscustomobject]@{
    status = "pass"
    runId = $RunId
    runRecordPath = $jsonPath
} | ConvertTo-Json -Depth 4
