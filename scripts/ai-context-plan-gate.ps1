param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$PlanPath = "",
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

function New-ContextPlanResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "context-plan"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Create or complete .ai-guard/context-plan.md with all required sections before coding.") } else { @() }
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

# Resolve plan file path
$resolvedPlanPath = ""
if (-not [string]::IsNullOrWhiteSpace($PlanPath)) {
    $resolvedPlanPath = if ([System.IO.Path]::IsPathRooted($PlanPath)) {
        $PlanPath
    } else {
        Join-Path $repoRoot $PlanPath
    }
} else {
    $acceptedFiles = Get-ConfigListItems $configText "contextPlanGate" "acceptedFiles"
    if ($acceptedFiles.Count -eq 0) {
        $acceptedFiles = @(".ai-guard/context-plan.md", "docs/context-plan.md")
    }
    foreach ($candidate in $acceptedFiles) {
        $candidatePath = Join-Path $repoRoot $candidate
        if (Test-Path -LiteralPath $candidatePath) {
            $resolvedPlanPath = $candidatePath
            break
        }
    }
}

$blockingReasons = @()
$warnings = @()
$checkedSections = @()
$missingSections = @()

if ([string]::IsNullOrWhiteSpace($resolvedPlanPath) -or -not (Test-Path -LiteralPath $resolvedPlanPath)) {
    $message = "Context plan file not found. Searched accepted paths from config."
    if ($Strict) {
        Write-Fail $message
        $blockingReasons += $message
    } else {
        Write-Warn $message
        $warnings += $message
    }
    $evidence = [pscustomobject]@{
        planFile = ""
        checkedSections = @()
        missingSections = @($message)
    }
    if ($blockingReasons.Count -gt 0) {
        $result = New-ContextPlanResult "fail" $blockingReasons $warnings $evidence
    } else {
        $result = New-ContextPlanResult "warn" @() $warnings $evidence
    }
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
    exit 0
}

Write-Info "Checking context plan: $resolvedPlanPath"
$content = Get-Content -Raw -Encoding UTF8 -LiteralPath $resolvedPlanPath

$sectionChecks = @(
    @{
        Name = "current logic"
        Keywords = @("当前逻辑", "current logic")
    },
    @{
        Name = "planned files"
        Keywords = @("计划修改文件", "planned files")
    },
    @{
        Name = "reason"
        Keywords = @("修改原因", "reason")
    },
    @{
        Name = "out of scope"
        Keywords = @("不修改", "out of scope")
    },
    @{
        Name = "validation"
        Keywords = @("测试场景", "validation")
    }
)

foreach ($check in $sectionChecks) {
    $checkedSections += $check.Name
    if (Test-ContentHasAny $content $check.Keywords) {
        Write-Info "Context plan section found: $($check.Name)"
    } else {
        Write-Warn "Context plan section missing: $($check.Name)"
        $missingSections += $check.Name
    }
}

$evidence = [pscustomobject]@{
    planFile = $resolvedPlanPath
    checkedSections = $checkedSections
    missingSections = $missingSections
}

if ($missingSections.Count -gt 0) {
    $message = "Context plan missing sections: $($missingSections -join ', ')"
    if ($Strict) {
        Write-Fail $message
        $blockingReasons += $message
    } else {
        Write-Warn $message
        $warnings += $message
    }
}

if ($blockingReasons.Count -gt 0) {
    $result = New-ContextPlanResult "fail" $blockingReasons $warnings $evidence
} else {
    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    $result = New-ContextPlanResult $status @() $warnings $evidence
}

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
if ($result.status -eq "fail") { exit 1 }
exit 0
