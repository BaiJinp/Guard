param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$SummaryPath = "",
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function Get-ConfigText($Path) {
    if (Test-Path -LiteralPath $Path) {
        return Get-Content -Raw -Encoding UTF8 -LiteralPath $Path
    }
    return ""
}

function Get-NestedConfigValue($Text, $SectionName, $KeyName, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $sectionPattern = "(?ms)^$([regex]::Escape($SectionName)):\s*(.*?)(?=^[A-Za-z0-9_-]+:\s*|\z)"
    if ($Text -notmatch $sectionPattern) { return $Default }
    $section = $Matches[1]
    $keyPattern = "(?m)^\s{2}$([regex]::Escape($KeyName)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))"
    if ($section -match $keyPattern) {
        foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
            if ($null -ne $group) { return $group.Trim() }
        }
    }
    return $Default
}

function Get-ConfigListItems($Text, $SectionName, $KeyName) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $sectionPattern = "(?ms)^$([regex]::Escape($SectionName)):\s*(.*?)(?=^[A-Za-z0-9_-]+:\s*|\z)"
    if ($Text -notmatch $sectionPattern) { return @() }
    $section = $Matches[1]
    $listPattern = "(?ms)^\s{2}$([regex]::Escape($KeyName)):\s*\r?\n((?:\s{4}-\s+.+\r?\n?)*)"
    if ($section -notmatch $listPattern) { return @() }
    $listBlock = $Matches[1]
    $items = @()
    foreach ($line in ($listBlock -split "`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -match "^-\s+(.+)$") {
            $items += $Matches[1].Trim()
        }
    }
    return $items
}

function New-DeliveryResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "delivery"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Create or complete .ai-guard/delivery-summary.md with all required sections after coding.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Test-ContentHasAny($Content, [string[]]$Keywords) {
    foreach ($keyword in $Keywords) {
        if ($Content -like "*$keyword*") {
            return $true
        }
    }
    return $false
}

$repoRoot = if ([System.IO.Path]::IsPathRooted($RepoPath)) { $RepoPath } else { (Resolve-Path -LiteralPath $RepoPath).Path }
$configText = Get-ConfigText $ConfigPath

# Resolve summary file path
$resolvedSummaryPath = ""
if (-not [string]::IsNullOrWhiteSpace($SummaryPath)) {
    $resolvedSummaryPath = if ([System.IO.Path]::IsPathRooted($SummaryPath)) {
        $SummaryPath
    } else {
        Join-Path $repoRoot $SummaryPath
    }
} else {
    $acceptedFiles = Get-ConfigListItems $configText "deliveryGate" "acceptedFiles"
    if ($acceptedFiles.Count -eq 0) {
        $acceptedFiles = @(".ai-guard/delivery-summary.md", "docs/change-summary.md")
    }
    foreach ($candidate in $acceptedFiles) {
        $candidatePath = Join-Path $repoRoot $candidate
        if (Test-Path -LiteralPath $candidatePath) {
            $resolvedSummaryPath = $candidatePath
            break
        }
    }
}

$blockingReasons = @()
$warnings = @()
$checkedSections = @()
$missingSections = @()

if ([string]::IsNullOrWhiteSpace($resolvedSummaryPath) -or -not (Test-Path -LiteralPath $resolvedSummaryPath)) {
    $message = "Delivery summary file not found. Searched accepted paths from config."
    if ($Strict) {
        Write-Fail $message
        $blockingReasons += $message
    } else {
        Write-Warn $message
        $warnings += $message
    }
    $evidence = [pscustomobject]@{
        summaryFile = ""
        checkedSections = @()
        missingSections = @($message)
    }
    if ($blockingReasons.Count -gt 0) {
        $result = New-DeliveryResult "fail" $blockingReasons $warnings $evidence
    } else {
        $result = New-DeliveryResult "warn" @() $warnings $evidence
    }
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
    exit 0
}

Write-Info "Checking delivery summary: $resolvedSummaryPath"
$content = Get-Content -Raw -Encoding UTF8 -LiteralPath $resolvedSummaryPath

$sectionChecks = @(
    @{
        Name = "change summary"
        Keywords = @("修改说明", "change summary")
    },
    @{
        Name = "impact scope"
        Keywords = @("影响范围", "impact scope")
    },
    @{
        Name = "test results"
        Keywords = @("测试结果", "测试建议", "test result", "test suggestion")
    },
    @{
        Name = "not executed"
        Keywords = @("未执行项", "not executed")
    },
    @{
        Name = "risks"
        Keywords = @("风险点", "risks")
    }
)

foreach ($check in $sectionChecks) {
    $checkedSections += $check.Name
    if (Test-ContentHasAny $content $check.Keywords) {
        Write-Info "Delivery summary section found: $($check.Name)"
    } else {
        Write-Warn "Delivery summary section missing: $($check.Name)"
        $missingSections += $check.Name
    }
}

$evidence = [pscustomobject]@{
    summaryFile = $resolvedSummaryPath
    checkedSections = $checkedSections
    missingSections = $missingSections
}

if ($missingSections.Count -gt 0) {
    $message = "Delivery summary missing sections: $($missingSections -join ', ')"
    if ($Strict) {
        Write-Fail $message
        $blockingReasons += $message
    } else {
        Write-Warn $message
        $warnings += $message
    }
}

if ($blockingReasons.Count -gt 0) {
    $result = New-DeliveryResult "fail" $blockingReasons $warnings $evidence
} else {
    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    $result = New-DeliveryResult $status @() $warnings $evidence
}

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
if ($result.status -eq "fail") { exit 1 }
exit 0
