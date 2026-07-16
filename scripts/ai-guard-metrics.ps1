param(
    [string]$ProjectPath = ".",
    [string]$RunsPath = "",
    [switch]$OutputJson,
    [switch]$Strict
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function Add-Count($Table, $Key) {
    if ([string]::IsNullOrWhiteSpace($Key)) { return }
    if (-not $Table.ContainsKey($Key)) { $Table[$Key] = 0 }
    $Table[$Key]++
}

function Convert-CountTable($Table) {
    $ordered = [ordered]@{}
    foreach ($key in @($Table.Keys | Sort-Object)) {
        $ordered[$key] = $Table[$key]
    }
    return [pscustomobject]$ordered
}

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
if ([string]::IsNullOrWhiteSpace($RunsPath)) {
    $RunsPath = Join-Path $root ".ai-guard\runs"
} elseif (-not [IO.Path]::IsPathRooted($RunsPath)) {
    $RunsPath = Join-Path $root $RunsPath
}

$warnings = @()
$blockingReasons = @()
$records = @()

if (Test-Path -LiteralPath $RunsPath) {
    $recordFiles = @(Get-ChildItem -LiteralPath $RunsPath -Filter "run-record.json" -File -Recurse -ErrorAction SilentlyContinue)
    foreach ($file in $recordFiles) {
        try {
            $records += Get-Content -Raw -Encoding UTF8 -LiteralPath $file.FullName | ConvertFrom-Json
        } catch {
            $warnings += "Invalid run record JSON: $($file.FullName)"
        }
    }
} else {
    $warnings += "Run records directory not found: $RunsPath"
}

if ($Strict -and $records.Count -eq 0) {
    $blockingReasons += "No run records found for metrics."
}

$statusCounts = @{}
$levelCounts = @{}
$triggerCounts = @{}
$blockingReasonCounts = @{}
$warningCounts = @{}
$gateBlockingCounts = @{}

foreach ($record in $records) {
    Add-Count $statusCounts $record.status
    Add-Count $levelCounts $record.effectiveLevel
    Add-Count $triggerCounts $record.trigger

    foreach ($reason in @($record.blockingReasons)) {
        Add-Count $blockingReasonCounts $reason
    }
    foreach ($warning in @($record.warnings)) {
        Add-Count $warningCounts $warning
    }
    foreach ($gate in @($record.gates)) {
        $gateName = if ($gate.gate) { $gate.gate } else { "unknown" }
        if ($gate.blocking -eq $true -or $gate.status -eq "fail") {
            Add-Count $gateBlockingCounts $gateName
        }
    }
}

foreach ($reason in $blockingReasons) { Write-Fail $reason }
foreach ($warning in $warnings) { Write-Warn $warning }

$status = if ($blockingReasons.Count -gt 0) { "fail" } else { "pass" }
$result = [pscustomobject]@{
    schemaVersion = "1.0"
    gate = "metrics"
    status = $status
    blocking = $blockingReasons.Count -gt 0
    blockingReasons = @($blockingReasons)
    warnings = @($warnings)
    evidence = [pscustomobject]@{
        projectPath = $root
        runsPath = $RunsPath
        totalRuns = $records.Count
        statusCounts = Convert-CountTable $statusCounts
        levelCounts = Convert-CountTable $levelCounts
        triggerCounts = Convert-CountTable $triggerCounts
        gateBlockingCounts = Convert-CountTable $gateBlockingCounts
        blockingReasonCounts = Convert-CountTable $blockingReasonCounts
        warningCounts = Convert-CountTable $warningCounts
    }
    startedAt = $startedAt
    finishedAt = (Get-Date).ToString("o")
}

if ($OutputJson) {
    $result | ConvertTo-Json -Depth 8
} else {
    Write-Info "Run records scanned: $($records.Count)"
    Write-Info "Metrics status: $status"
}

if ($status -eq "fail") { exit 1 }
exit 0
