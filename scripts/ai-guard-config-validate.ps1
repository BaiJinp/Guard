param(
    [string]$ProjectPath = ".",
    [string]$ConfigPath = "",
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-ValidationResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "config-validate"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Fix .ai-guard/config.yml before enabling CI or hooks.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Get-ConfigText($Path) {
    if (Test-Path -LiteralPath $Path) {
        return Get-Content -Raw -Encoding UTF8 -LiteralPath $Path
    }
    return ""
}

function Get-DuplicateTopLevelKeys($Text) {
    $duplicates = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $duplicates }
    $seen = @{}
    $lines = $Text -split "`r?`n"
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line -match "^([A-Za-z0-9_-]+):\s*") {
            $key = $Matches[1]
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = New-Object System.Collections.Generic.List[int]
            }
            $seen[$key].Add($index + 1)
        }
    }
    foreach ($entry in $seen.GetEnumerator()) {
        if ($entry.Value.Count -gt 1) {
            $duplicates += [pscustomobject]@{
                key = $entry.Key
                lines = @($entry.Value)
            }
        }
    }
    return @($duplicates | Sort-Object key)
}

function Get-TopLevelValue($Text, $Name, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $pattern = "(?m)^$([regex]::Escape($Name)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))"
    if ($Text -match $pattern) {
        foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
            if ($null -ne $group) { return $group.Trim() }
        }
    }
    return $Default
}

function Get-NestedValue($Text, $SectionName, $KeyName, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $lines = $Text -split "`r?`n"
    $inSection = $false
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") {
            $inSection = $true
            continue
        }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") {
            break
        }
        if ($inSection -and $line -match "^\s{2}$([regex]::Escape($KeyName)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))") {
            foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
                if ($null -ne $group) { return $group.Trim() }
            }
        }
    }
    return $Default
}

function Get-DeepValue($Text, $SectionName, $SubSection, $KeyName, $Default) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Default }
    $lines = $Text -split "`r?`n"
    $inSection = $false
    $inSubSection = $false
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") {
            $inSection = $true
            $inSubSection = $false
            continue
        }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") {
            break
        }
        if ($inSection -and $line -match "^\s{2}$([regex]::Escape($SubSection)):\s*$") {
            $inSubSection = $true
            continue
        }
        if ($inSubSection -and $line -match "^\s{2}[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s{4}") {
            $inSubSection = $false
            continue
        }
        if ($inSubSection -and $line -match "^\s{4}$([regex]::Escape($KeyName)):\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))") {
            foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
                if ($null -ne $group) { return $group.Trim() }
            }
        }
    }
    return $Default
}

function Test-BooleanValue($Value) {
    return ([string]$Value).Trim().ToLowerInvariant() -in @("true", "false", "1", "0", "yes", "no", "y", "n")
}

function Test-LevelValue($Value) {
    return ([string]$Value).Trim() -in @("L0", "L1", "L2", "L3", "L4")
}

function Test-EnforcementModeValue($Value) {
    return ([string]$Value).Trim().ToLowerInvariant() -in @("observe", "warn", "block")
}

function Test-PositiveIntValue($Value) {
    $parsed = 0
    return [int]::TryParse(([string]$Value).Trim(), [ref]$parsed) -and $parsed -gt 0
}

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $root ".ai-guard\config.yml"
} elseif (-not [IO.Path]::IsPathRooted($ConfigPath)) {
    $ConfigPath = Join-Path $root $ConfigPath
}

$blockingReasons = @()
$warnings = @()
$checkedKeys = New-Object System.Collections.Generic.List[string]
$duplicateTopLevelKeys = @()

if (-not (Test-Path -LiteralPath $ConfigPath)) {
    $blockingReasons += "Config file missing: $ConfigPath"
} else {
    $configText = Get-ConfigText $ConfigPath
    if ([string]::IsNullOrWhiteSpace($configText)) {
        $blockingReasons += "Config file is empty: $ConfigPath"
    }

    $duplicateTopLevelKeys = Get-DuplicateTopLevelKeys $configText
    foreach ($duplicate in $duplicateTopLevelKeys) {
        $blockingReasons += "Duplicate top-level config key: $($duplicate.key) at lines $($duplicate.lines -join ', ')"
    }

    $version = Get-TopLevelValue $configText "version" ""
    $checkedKeys.Add("version")
    if ([string]::IsNullOrWhiteSpace($version)) { $blockingReasons += "Missing required key: version" }

    foreach ($key in @("defaultLevel")) {
        $value = Get-TopLevelValue $configText $key ""
        $checkedKeys.Add($key)
        if (-not (Test-LevelValue $value)) { $blockingReasons += "Invalid level for ${key}: $value" }
    }

    $rolloutMode = Get-NestedValue $configText "rollout" "enforcementMode" ""
    $checkedKeys.Add("rollout.enforcementMode")
    if (-not (Test-EnforcementModeValue $rolloutMode)) { $blockingReasons += "Invalid enforcement mode for rollout.enforcementMode: $rolloutMode" }

    foreach ($pair in @(@("ci", "defaultLevel"), @("specGate", "blockOnMissingProductInputFromLevel"), @("specGate", "blockOnMissingSpecFromLevel"), @("contextPlanGate", "requiredFromLevel"), @("deliveryGate", "requiredFromLevel"), @("codingStandards", "requiredFromLevel"))) {
        $value = Get-NestedValue $configText $pair[0] $pair[1] ""
        $checkedKeys.Add("$($pair[0]).$($pair[1])")
        if (-not (Test-LevelValue $value)) { $blockingReasons += "Invalid level for $($pair[0]).$($pair[1]): $value" }
    }

    $exceptionRequiredFromLevel = Get-NestedValue $configText "exceptionGate" "requiredFromLevel" ""
    $checkedKeys.Add("exceptionGate.requiredFromLevel")
    if (-not (Test-LevelValue $exceptionRequiredFromLevel)) { $blockingReasons += "Invalid level for exceptionGate.requiredFromLevel: $exceptionRequiredFromLevel" }

    foreach ($pair in @(@("ci", "requireTest"), @("contextPlanGate", "enabled"), @("deliveryGate", "enabled"), @("codingStandards", "enabled"), @("testMatrix", "enabled"))) {
        $value = Get-NestedValue $configText $pair[0] $pair[1] ""
        $checkedKeys.Add("$($pair[0]).$($pair[1])")
        if (-not (Test-BooleanValue $value)) { $blockingReasons += "Invalid boolean for $($pair[0]).$($pair[1]): $value" }
    }

    # Validate testMatrix rules have non-empty commands when enabled
    $testMatrixEnabled = Get-NestedValue $configText "testMatrix" "enabled" "false"
    if ($testMatrixEnabled -eq "true") {
        $lines = $configText -split "`r?`n"
        $inTestMatrix = $false
        $inRules = $false
        $currentRuleName = ""
        $currentCommand = ""
        $ruleIndex = 0
        
        foreach ($line in $lines) {
            if ($line -match "^testMatrix:\s*$") {
                $inTestMatrix = $true
                continue
            }
            if ($inTestMatrix -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") {
                break
            }
            if (-not $inTestMatrix) { continue }
            
            if ($line -match "^\s{2}rules:\s*$") {
                $inRules = $true
                continue
            }
            if ($inRules -and $line -match "^\s{2}[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s{4}") {
                $inRules = $false
                continue
            }
            if (-not $inRules) { continue }
            
            if ($line -match "^\s{4}-\s+name:\s*(.+?)\s*$") {
                if ($currentRuleName -and [string]::IsNullOrWhiteSpace($currentCommand)) {
                    $blockingReasons += "testMatrix.rules[$ruleIndex] ($currentRuleName) has empty command"
                }
                $currentRuleName = $Matches[1].Trim().Trim('"').Trim("'")
                $currentCommand = ""
                $ruleIndex++
                continue
            }
            if ($line -match "^\s{6}command:\s*(.+?)\s*$") {
                $currentCommand = $Matches[1].Trim().Trim('"').Trim("'")
                continue
            }
        }
        
        # Check last rule
        if ($currentRuleName -and [string]::IsNullOrWhiteSpace($currentCommand)) {
            $blockingReasons += "testMatrix.rules[$ruleIndex] ($currentRuleName) has empty command"
        }
    }

    $exceptionEnabled = Get-NestedValue $configText "exceptionGate" "enabled" ""
    $checkedKeys.Add("exceptionGate.enabled")
    if (-not (Test-BooleanValue $exceptionEnabled)) { $blockingReasons += "Invalid boolean for exceptionGate.enabled: $exceptionEnabled" }

    foreach ($pair in @(@("changeGate", "maxChangedFiles"), @("changeGate", "maxTopLevelModules"), @("changeGate", "maxChangedLinesPerFile"), @("runRecord", "retentionDays"), @("projectProfile", "maxAgeDays"))) {
        $value = Get-NestedValue $configText $pair[0] $pair[1] ""
        $checkedKeys.Add("$($pair[0]).$($pair[1])")
        if (-not (Test-PositiveIntValue $value)) { $blockingReasons += "Invalid positive integer for $($pair[0]).$($pair[1]): $value" }
    }

    foreach ($level in @("L1", "L2", "L3", "L4")) {
        foreach ($key in @("specStrict", "changeStrict", "testRequired")) {
            $value = Get-DeepValue $configText "gatePolicy" $level $key ""
            $checkedKeys.Add("gatePolicy.$level.$key")
            if (-not (Test-BooleanValue $value)) { $blockingReasons += "Invalid boolean for gatePolicy.$level.${key}: $value" }
        }
        $contract = Get-DeepValue $configText "gatePolicy" $level "contract" ""
        $checkedKeys.Add("gatePolicy.$level.contract")
        if ($contract -notin @("true", "false", "auto")) {
            $blockingReasons += "Invalid contract policy for gatePolicy.$level.contract: $contract"
        }
    }

    $allowedStageNames = @("full", "preCode", "inCode", "postCode", "reGate", "ci")
    $allowedGateNames = @("risk", "exception", "spec", "contextPlan", "change", "contract", "test", "delivery")

    $stagePolicySectionPattern = "(?ms)^stagePolicy:\s*(.*?)(?=^[A-Za-z0-9_-]+:\s*|\z)"
    if ($configText -match $stagePolicySectionPattern) {
        $stagePolicyText = $Matches[1]
        $stageLines = $stagePolicyText -split "`r?`n"
        $currentStageName = ""
        $inGatesBlock = $false
        $currentGates = New-Object System.Collections.Generic.List[string]

        foreach ($line in $stageLines) {
            if ($line -match "^\s{2}([A-Za-z0-9_-]+):\s*$") {
                if ($currentStageName -and $currentGates.Count -eq 0) {
                    $blockingReasons += "stagePolicy.${currentStageName} has empty gates list"
                }
                $currentStageName = $Matches[1]
                $checkedKeys.Add("stagePolicy.$currentStageName")
                if ($currentStageName -notin $allowedStageNames) {
                    $blockingReasons += "Invalid stagePolicy stage name: $currentStageName"
                }
                $inGatesBlock = $false
                $currentGates.Clear()
            } elseif ($currentStageName -and $line -match "^\s{4}gates:\s*$") {
                $inGatesBlock = $true
            } elseif ($inGatesBlock -and $line -match "^\s{6}-\s+([A-Za-z0-9_]+)\s*$") {
                $gate = $Matches[1]
                $currentGates.Add($gate)
                if ($gate -notin $allowedGateNames) {
                    $blockingReasons += "Invalid stagePolicy gate name in ${currentStageName}: $gate"
                }
            } elseif ($inGatesBlock -and $line -notmatch "^\s") {
                $inGatesBlock = $false
            }
        }

        if ($currentStageName -and $currentGates.Count -eq 0) {
            $blockingReasons += "stagePolicy.${currentStageName} has empty gates list"
        }

        foreach ($stage in @("full", "preCode", "inCode", "postCode", "reGate", "ci")) {
            $stagePattern = "(?ms)^\s{2}$([regex]::Escape($stage)):\s*(.*?)(?=\n\s{2}[A-Za-z0-9_-]+:|\z)"
            if ($stagePolicyText -match $stagePattern) {
                $stageBlock = $Matches[1]
                if ($stageBlock -notmatch "-\s+risk") {
                    $warnings += "stagePolicy.${stage} does not include 'risk' gate (recommended)"
                }
            }
        }
    } else {
        $warnings += "stagePolicy section not found in config. Using built-in stage defaults."
    }
}

$scriptChecks = @(
    "tran-guard-check.ps1",
    "ai-guard-config-validate.ps1",
    "ai-guard-doctor.ps1",
    "ai-exception-gate.ps1",
    "codex-spec-gate.ps1",
    "codex-change-guard.ps1",
    "ai-test-gate.ps1"
)

$missingScripts = @()
foreach ($scriptName in $scriptChecks) {
    $scriptPath = Join-Path $root "scripts\$scriptName"
    if (-not (Test-Path -LiteralPath $scriptPath)) { $missingScripts += $scriptName }
}
if ($missingScripts.Count -gt 0) {
    $warnings += "Installed script set is incomplete: $($missingScripts -join ', ')"
}

foreach ($reason in $blockingReasons) { Write-Fail $reason }
foreach ($warning in $warnings) { Write-Warn $warning }

$status = if ($blockingReasons.Count -gt 0) { "fail" } else { "pass" }
$result = New-ValidationResult $status $blockingReasons $warnings ([pscustomobject]@{
    projectPath = $root
    configPath = $ConfigPath
    checkedKeys = @($checkedKeys)
    duplicateTopLevelKeys = @($duplicateTopLevelKeys)
    missingScripts = @($missingScripts)
})

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 } else { Write-Info "Config validation status: $status" }
if ($status -eq "fail") { exit 1 }
exit 0

