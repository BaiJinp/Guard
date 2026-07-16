param(
    [string]$RepoPath = ".",
    [string]$SpecPath = ".\docs",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$Level = "",
    [ValidateSet("", "full", "preCode", "inCode", "postCode", "reGate", "ci")]
    [string]$Stage = "",
    [ValidateSet("auto", "generic", "openspec")]
    [string]$Standard = "auto",
    [string]$TestCommand = "",
    [switch]$RequireTest,
    [switch]$Staged,
    [switch]$ReGate,
    [string]$ChangeId = "",
    [string]$RequirementPath = "",
    [string]$TaskPlanPath = "",
    [string]$ExceptionPath = "",
    [ValidateSet("", "observe", "warn", "block")]
    [string]$EnforcementMode = "",
    [ValidateSet("initial", "re-gate", "pre-commit", "ci", "manual")]
    [string]$Trigger = "manual",
    [switch]$OutputJson,
    [switch]$SkipSpec,
    [switch]$SkipChange,
    [switch]$SkipContract,
    [switch]$SkipTest
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$startedAt = (Get-Date).ToString("o")

function ConvertTo-Rank($LevelValue) {
    switch ($LevelValue) {
        "L0" { return 0 }
        "L1" { return 1 }
        "L2" { return 2 }
        "L3" { return 3 }
        default { return 4 }
    }
}

function Get-ConfigText($Path) {
    if (Test-Path -LiteralPath $Path) {
        return Get-Content -Raw -Encoding UTF8 -LiteralPath $Path
    }
    return ""
}

function Get-TopLevelConfigValue($Text, $Name, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $pattern = "(?m)^$([regex]::Escape($Name)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))"
    if ($Text -match $pattern) {
        foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
            if ($null -ne $group) { return $group.Trim() }
        }
    }
    return $Default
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

function Get-DeepNestedConfigValue($Text, $SectionName, $SubSection, $KeyName, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $sectionPattern = "(?ms)^$([regex]::Escape($SectionName)):\s*(.*?)(?=^[A-Za-z0-9_-]+:\s*|\z)"
    if ($Text -notmatch $sectionPattern) { return $Default }
    $section = $Matches[1]
    $subPattern = "(?ms)^\s{2}$([regex]::Escape($SubSection)):\s*(.*?)(?=\n\s{2}[A-Za-z0-9_-]+:|\z)"
    if ($section -notmatch $subPattern) { return $Default }
    $subsection = $Matches[1]
    $keyPattern = "(?m)^\s{4}$([regex]::Escape($KeyName)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))"
    if ($subsection -match $keyPattern) {
        foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
            if ($null -ne $group) { return $group.Trim() }
        }
    }
    return $Default
}

function ConvertTo-BooleanConfig($Value, [bool]$Default) {
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) { return $Default }
    switch -Regex (([string]$Value).Trim().ToLowerInvariant()) {
        "^(true|1|yes|y)$" { return $true }
        "^(false|0|no|n)$" { return $false }
        default { throw "Invalid boolean value '$Value'. Use true/false, 1/0, or yes/no." }
    }
}

function Resolve-Level($CliLevel, $ConfigText) {
    $candidate = $CliLevel
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = $env:AI_GUARD_LEVEL }
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = Get-NestedConfigValue $ConfigText "ci" "defaultLevel" "" }
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = Get-TopLevelConfigValue $ConfigText "defaultLevel" "" }
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = "L2" }
    $candidate = $candidate.Trim()
    if (@("L0", "L1", "L2", "L3", "L4") -notcontains $candidate) {
        throw "Invalid AI Guard level '$candidate'. Use L0, L1, L2, L3, or L4."
    }
    return $candidate
}

function Resolve-Stage($CliStage, [bool]$IsReGate, $TriggerValue) {
    if ($IsReGate) {
        if (-not [string]::IsNullOrWhiteSpace($CliStage) -and $CliStage -ne "reGate") {
            throw "-ReGate can only be combined with -Stage reGate or no -Stage."
        }
        return "reGate"
    }
    if (-not [string]::IsNullOrWhiteSpace($CliStage)) { return $CliStage }
    return "full"
}

function Get-DefaultStageGates($StageName) {
    switch ($StageName) {
        "preCode" { return @("risk", "exception", "spec", "contextPlan") }
        "inCode" { return @("risk", "change") }
        "postCode" { return @("risk", "change", "contract", "test", "delivery") }
        "reGate" { return @("risk", "change") }
        "ci" { return @("risk", "exception", "spec", "contextPlan", "change", "contract", "test", "delivery") }
        default { return @("risk", "exception", "spec", "contextPlan", "change", "contract", "test", "delivery") }
    }
}

function Resolve-StageGates($ConfigText, $StageName) {
    $gates = Get-DefaultStageGates $StageName
    return $gates
}

function Resolve-TestCommand($CliTestCommand, $ConfigText) {
    if (-not [string]::IsNullOrWhiteSpace($CliTestCommand)) { return $CliTestCommand }
    if (-not [string]::IsNullOrWhiteSpace($env:AI_GUARD_TEST_COMMAND)) { return $env:AI_GUARD_TEST_COMMAND }
    return Get-NestedConfigValue $ConfigText "ci" "testCommand" ""
}

function Resolve-RequireTest([bool]$CliRequireTest, $ConfigText) {
    if ($CliRequireTest) { return $true }
    if (-not [string]::IsNullOrWhiteSpace($env:AI_GUARD_REQUIRE_TEST)) {
        return ConvertTo-BooleanConfig $env:AI_GUARD_REQUIRE_TEST $false
    }
    return ConvertTo-BooleanConfig (Get-NestedConfigValue $ConfigText "ci" "requireTest" "") $false
}

function Resolve-EnforcementMode($CliMode, $ConfigText) {
    $candidate = $CliMode
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = $env:AI_GUARD_ENFORCEMENT_MODE }
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = Get-NestedConfigValue $ConfigText "rollout" "enforcementMode" "" }
    if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = "block" }
    $candidate = $candidate.Trim().ToLowerInvariant()
    if (@("observe", "warn", "block") -notcontains $candidate) {
        throw "Invalid enforcement mode '$candidate'. Use observe, warn, or block."
    }
    return $candidate
}

function Resolve-IntConfig($ConfigText, $SectionName, $KeyName, [int]$Default) {
    $value = Get-NestedConfigValue $ConfigText $SectionName $KeyName ""
    if ([string]::IsNullOrWhiteSpace($value)) { return $Default }
    $parsed = 0
    if (-not [int]::TryParse($value.Trim(), [ref]$parsed)) {
        throw "Invalid integer value for ${SectionName}.${KeyName}: $value"
    }
    return $parsed
}

function Resolve-ProjectProfileWarnings($RepoPath, $ConfigText) {
    $warnings = @()
    $profilePath = Get-NestedConfigValue $ConfigText "projectProfile" "path" ".ai-guard/project-profile.md"
    $maxAgeDays = Resolve-IntConfig $ConfigText "projectProfile" "maxAgeDays" 30
    $resolvedProfilePath = if ([System.IO.Path]::IsPathRooted($profilePath)) {
        $profilePath
    } else {
        Join-Path $RepoPath $profilePath
    }

    if (-not (Test-Path -LiteralPath $resolvedProfilePath)) {
        $warnings += "Project profile not found: $profilePath. Run /tran:init to generate it."
        return @($warnings)
    }

    if ($maxAgeDays -gt 0) {
        $age = (Get-Date) - (Get-Item -LiteralPath $resolvedProfilePath).LastWriteTime
        if ($age.TotalDays -gt $maxAgeDays) {
            $warnings += "Project profile is older than $maxAgeDays days: $profilePath. Run /tran:init . -Force after major project structure changes."
        }
    }

    return @($warnings)
}

function Invoke-JsonScript {
    param(
        [string]$ScriptPath,
        [hashtable]$Parameters
    )
    $output = & $ScriptPath @Parameters 2>&1
    $exit = $LASTEXITCODE
    $text = ($output | Out-String).Trim()
    try {
        $json = $text | ConvertFrom-Json
    } catch {
        $json = [pscustomobject]@{
            schemaVersion = "1.0"
            gate = [IO.Path]::GetFileNameWithoutExtension($ScriptPath)
            status = if ($exit -eq 0) { "pass" } else { "fail" }
            blocking = $exit -ne 0
            blockingReasons = if ($exit -eq 0) { @() } else { @("Script failed or did not return JSON: $ScriptPath") }
            warnings = @()
            evidence = [pscustomobject]@{ output = $text }
            suggestedActions = @()
        }
    }
    return [pscustomobject]@{
        exitCode = $exit
        result = $json
    }
}

function New-SkippedGate($Gate, $Reason) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = $Gate
        status = "pass"
        blocking = $false
        blockingReasons = @()
        warnings = @($Reason)
        evidence = [pscustomobject]@{}
        suggestedActions = @()
    }
}

function Write-HumanSummary($Result) {
    Write-Host "[INFO] AI Guard status: $($Result.status)"
    Write-Host "[INFO] Effective level: $($Result.effectiveLevel)"
    Write-Host "[INFO] Stage: $($Result.trace.stage)"
    foreach ($gate in @($Result.gates)) {
        Write-Host "[INFO] Gate $($gate.gate): $($gate.status)"
        foreach ($warning in @($gate.warnings)) {
            if ($warning) { Write-Host "[WARN] $warning" -ForegroundColor Yellow }
        }
        foreach ($reason in @($gate.blockingReasons)) {
            if ($reason) { Write-Host "[FAIL] $reason" -ForegroundColor Red }
        }
    }
    if ($Result.runRecordPath) {
        Write-Host "[INFO] Run record: $($Result.runRecordPath)"
    }
}

$configText = Get-ConfigText $ConfigPath
$guardVersion = Get-TopLevelConfigValue $configText "version" "unknown"
$requestedLevel = Resolve-Level $Level $configText
$resolvedTestCommand = Resolve-TestCommand $TestCommand $configText
$resolvedRequireTest = Resolve-RequireTest $RequireTest.IsPresent $configText
$resolvedEnforcementMode = Resolve-EnforcementMode $EnforcementMode $configText
$profileWarnings = Resolve-ProjectProfileWarnings $RepoPath $configText
$runRecordDirectory = Get-NestedConfigValue $configText "runRecord" "directory" ".ai-guard/runs"
$runRecordRetentionDays = Resolve-IntConfig $configText "runRecord" "retentionDays" 0

$resolvedStage = Resolve-Stage $Stage $ReGate.IsPresent $Trigger
$stageGates = @(Resolve-StageGates $configText $resolvedStage)

if (-not $OutputJson) {
    Write-Host "[INFO] Stage: $resolvedStage"
}

$riskScript = Join-Path $scriptRoot "tran-risk-evaluate.ps1"
$riskParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; RequestedLevel = $requestedLevel; OutputJson = $true }
if ($Staged) { $riskParams.Staged = $true }
$riskRun = Invoke-JsonScript -ScriptPath $riskScript -Parameters $riskParams
$risk = $riskRun.result
$effectiveLevel = if ($risk.effectiveLevel) { $risk.effectiveLevel } else { $requestedLevel }
$strict = (ConvertTo-Rank $effectiveLevel) -ge 3

# Spec gate strict threshold from config (separate from global $strict which triggers at L3+)
$specBlockProductLevel = Get-NestedConfigValue $configText "specGate" "blockOnMissingProductInputFromLevel" "L2"
$specBlockSpecLevel = Get-NestedConfigValue $configText "specGate" "blockOnMissingSpecFromLevel" "L2"
$effectiveRank = ConvertTo-Rank $effectiveLevel
$policyLevel = "L" + $effectiveRank
$specStrict = ($effectiveRank -ge (ConvertTo-Rank $specBlockProductLevel)) -or ($effectiveRank -ge (ConvertTo-Rank $specBlockSpecLevel))

$gates = @($risk)
$exitCode = if ($riskRun.exitCode -ne 0) { 1 } else { 0 }

if ($effectiveLevel -eq "L0") {
    $SkipSpec = $true
    $SkipChange = $true
    $SkipContract = $true
    $SkipTest = $true
} elseif ($effectiveLevel -eq "L1") {
    $SkipSpec = $true
}

if ($ReGate) {
    $SkipSpec = $true
    $SkipContract = $true
    $SkipTest = $true
    if ($Trigger -eq "manual") {
        $Trigger = "re-gate"
    }
}

$exceptionEnabled = Get-NestedConfigValue $configText "exceptionGate" "enabled" "true"
$exceptionFromLevel = Get-NestedConfigValue $configText "exceptionGate" "requiredFromLevel" "L4"
if (($stageGates -contains "exception") -and $exceptionEnabled -eq "true" -and $effectiveRank -ge (ConvertTo-Rank $exceptionFromLevel)) {
    $script = Join-Path $scriptRoot "ai-exception-gate.ps1"
    $gateParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; OutputJson = $true; Strict = $true }
    if (-not [string]::IsNullOrWhiteSpace($ExceptionPath)) { $gateParams.ExceptionPath = $ExceptionPath }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
}

if (($stageGates -contains "spec") -and -not $SkipSpec) {
    $script = Join-Path $scriptRoot "codex-spec-gate.ps1"
    $gateParams = @{ SpecPath = $SpecPath; Standard = $Standard; Gate = "all"; OutputJson = $true }
    if ($specStrict) { $gateParams.Strict = $true }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
} elseif (-not ($stageGates -contains "spec")) {
    $gates += New-SkippedGate "spec" "Spec Gate not selected for stage $resolvedStage."
}

# Context Plan Gate
$contextPlanEnabled = Get-NestedConfigValue $configText "contextPlanGate" "enabled" "true"
$contextPlanFromLevel = Get-NestedConfigValue $configText "contextPlanGate" "requiredFromLevel" "L1"
if (($stageGates -contains "contextPlan") -and $contextPlanEnabled -eq "true" -and $effectiveRank -ge (ConvertTo-Rank $contextPlanFromLevel)) {
    $script = Join-Path $scriptRoot "ai-context-plan-gate.ps1"
    $gateParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; OutputJson = $true }
    $cpStrict = $strict -or ($effectiveRank -ge 3)
    if ($cpStrict) { $gateParams.Strict = $true }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
}

if (($stageGates -contains "change") -and -not $SkipChange) {
    $script = Join-Path $scriptRoot "codex-change-guard.ps1"
    $gateParams = @{ RepoPath = $RepoPath; OutputJson = $true }
    if ($Staged) { $gateParams.Staged = $true }
    # Read thresholds from config
    $maxChangedFiles = Get-NestedConfigValue $configText "changeGate" "maxChangedFiles" "12"
    $maxTopLevelModules = Get-NestedConfigValue $configText "changeGate" "maxTopLevelModules" "1"
    $maxChangedLinesPerFile = Get-NestedConfigValue $configText "changeGate" "maxChangedLinesPerFile" "300"
    $gateParams.MaxChangedFiles = [int]$maxChangedFiles
    $gateParams.MaxTopLevelModules = [int]$maxTopLevelModules
    $gateParams.MaxChangedLinesPerFile = [int]$maxChangedLinesPerFile
    # Apply changeStrict from gatePolicy
    $changeStrictPolicy = Get-DeepNestedConfigValue $configText "gatePolicy" $policyLevel "changeStrict" "false"
    if ($changeStrictPolicy -eq "true" -or $strict) { $gateParams.Strict = $true }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
}

if (($stageGates -contains "contract") -and -not $SkipContract) {
    $contractPolicy = Get-DeepNestedConfigValue $configText "gatePolicy" $policyLevel "contract" "false"
    $runContract = $false
    if ($contractPolicy -eq "true") {
        $runContract = $true
    }
    elseif ($contractPolicy -eq "auto") {
        $runContract = ($risk -and $risk.evidence -and $risk.evidence.apiLikeFiles -and $risk.evidence.apiLikeFiles.Count -gt 0)
    }
    if ($runContract) {
        $script = Join-Path $scriptRoot "ai-contract-gate.ps1"
        $gateParams = @{ RepoPath = $RepoPath; OutputJson = $true }
        if ($Staged) { $gateParams.Staged = $true }
        if ($strict) { $gateParams.Strict = $true }
        $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
        $gates += $run.result
        if ($run.exitCode -ne 0) { $exitCode = 1 }
    } else {
        $gates += New-SkippedGate "contract" "Contract Gate skipped per gatePolicy for $policyLevel."
    }
} elseif (-not ($stageGates -contains "contract")) {
    $gates += New-SkippedGate "contract" "Contract Gate not selected for stage $resolvedStage."
}

if (($stageGates -contains "test") -and -not $SkipTest) {
    $script = Join-Path $scriptRoot "ai-test-gate.ps1"
    $gateParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; OutputJson = $true }
    if (-not [string]::IsNullOrWhiteSpace($resolvedTestCommand)) { $gateParams.TestCommand = $resolvedTestCommand }
    if ($resolvedRequireTest) { $gateParams.RequireTestCommand = $true }
    $testRequiredPolicy = Get-DeepNestedConfigValue $configText "gatePolicy" $policyLevel "testRequired" "false"
    if ($testRequiredPolicy -eq "true") { $gateParams.RequireTestCommand = $true }
    if ($Staged) { $gateParams.Staged = $true }
    if ($strict) { $gateParams.Strict = $true }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
} elseif (-not ($stageGates -contains "test")) {
    $gates += New-SkippedGate "test" "Test Gate not selected for stage $resolvedStage."
}

$deliveryEnabled = Get-NestedConfigValue $configText "deliveryGate" "enabled" "true"
$deliveryFromLevel = Get-NestedConfigValue $configText "deliveryGate" "requiredFromLevel" "L1"
if (($stageGates -contains "delivery") -and $deliveryEnabled -eq "true" -and $effectiveRank -ge (ConvertTo-Rank $deliveryFromLevel)) {
    $script = Join-Path $scriptRoot "ai-delivery-gate.ps1"
    $gateParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; OutputJson = $true }
    $dgStrict = $strict -or ($effectiveRank -ge 3)
    if ($dgStrict) { $gateParams.Strict = $true }
    $run = Invoke-JsonScript -ScriptPath $script -Parameters $gateParams
    $gates += $run.result
    if ($run.exitCode -ne 0) { $exitCode = 1 }
} elseif (-not ($stageGates -contains "delivery")) {
    $gates += New-SkippedGate "delivery" "Delivery Gate not selected for stage $resolvedStage."
}

$blockingReasons = @($gates | ForEach-Object { $_.blockingReasons } | Where-Object { $_ } | Sort-Object -Unique)
$warnings = @($gates | ForEach-Object { $_.warnings } | Where-Object { $_ } | Sort-Object -Unique)
$warnings += @($profileWarnings)
$rawStatus = if ($exitCode -ne 0 -or $blockingReasons.Count -gt 0) { "fail" } else { "pass" }
$isBlocking = $rawStatus -eq "fail" -and $resolvedEnforcementMode -eq "block"
if ($rawStatus -eq "fail" -and -not $isBlocking) {
    $warnings += "AI Guard enforcement mode '$resolvedEnforcementMode' recorded blocking reasons but did not fail the process."
}
$status = if ($isBlocking) { "fail" } elseif ($rawStatus -eq "fail") { "warn" } else { "pass" }
$trace = [pscustomobject]@{
    changeId = $ChangeId
    specPath = $SpecPath
    requirementPath = $RequirementPath
    taskPlanPath = $TaskPlanPath
    trigger = $Trigger
    reGate = $ReGate.IsPresent
    requestedStage = $Stage
    stage = $resolvedStage
}
$result = [pscustomobject]@{
    schemaVersion = "1.0"
    version = $guardVersion
    gate = "guard"
    status = $status
    rawStatus = $rawStatus
    enforcementMode = $resolvedEnforcementMode
    requestedLevel = $requestedLevel
    effectiveLevel = $effectiveLevel
    requestedStage = $Stage
    stage = $resolvedStage
    strict = $strict
    blocking = $isBlocking
    blockingReasons = @($blockingReasons)
    warnings = @($warnings)
    risk = $risk
    gates = @($gates)
    trace = $trace
    runRecordPath = ""
    startedAt = $startedAt
    finishedAt = (Get-Date).ToString("o")
}

$recordScript = Join-Path $scriptRoot "tran-run-record.ps1"
if (Test-Path -LiteralPath $recordScript) {
    $recordOutput = & $recordScript -GuardResultJson ($result | ConvertTo-Json -Depth 12) -OutputDirectory $runRecordDirectory -RetentionDays $runRecordRetentionDays 2>$null
    if ($LASTEXITCODE -eq 0 -and $recordOutput) {
        try {
            $record = (($recordOutput | Out-String).Trim() | ConvertFrom-Json)
            $result.runRecordPath = $record.runRecordPath
        } catch { }
    }
}

if ($OutputJson) {
    $result | ConvertTo-Json -Depth 12
} else {
    Write-HumanSummary $result
}

if ($isBlocking) { exit 1 }
exit 0
