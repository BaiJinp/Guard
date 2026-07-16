param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [switch]$Staged,
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-TestSelectionResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "test-selection"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Configure testSelection rules in .ai-guard/config.yml.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Test-GitRepo($Path) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        git -C $Path rev-parse --is-inside-work-tree *> $null
        return $LASTEXITCODE -eq 0
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Test-GitUsable($Path) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        git -C $Path status --short *> $null
        return $LASTEXITCODE -eq 0
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Get-ChangedFiles($Path, [bool]$OnlyStaged) {
    if ($OnlyStaged) {
        $files = git -C $Path diff --cached --name-only
    } else {
        $files = @(git -C $Path diff --name-only)
        $files += @(git -C $Path diff --cached --name-only)
        $files += @(git -C $Path ls-files --others --exclude-standard)
    }
    return @($files | Where-Object { $_ -and $_.Trim() } | Sort-Object -Unique)
}

function Convert-GlobToRegex($Pattern) {
    $normalized = $Pattern.Replace("\", "/")
    $escaped = [regex]::Escape($normalized)
    $escaped = $escaped.Replace("\*\*/", "(.*/)?")
    $escaped = $escaped.Replace("\*\*", ".*")
    $escaped = $escaped.Replace("\*", "[^/]*")
    return "^$escaped$"
}

function Test-GlobMatch($Path, $Pattern) {
    return $Path.Replace("\", "/") -match (Convert-GlobToRegex $Pattern)
}

function Get-ConfigText($Path) {
    if (Test-Path -LiteralPath $Path) { return Get-Content -Raw -Encoding UTF8 -LiteralPath $Path }
    return ""
}

function Get-TestRules($ConfigText, [string]$SectionName = "testSelection") {
    $rules = @()
    if ([string]::IsNullOrWhiteSpace($ConfigText)) { return $rules }
    $lines = $ConfigText -split "`r?`n"
    $inSection = $false
    $inRules = $false
    $current = $null
    $inWhenChanged = $false
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") { $inSection = $true; continue }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") { break }
        if (-not $inSection) { continue }
        if ($line -match "^\s{2}rules:\s*$") { $inRules = $true; continue }
        if (-not $inRules) { continue }
        if ($line -match "^\s{4}-\s+name:\s*(.+?)\s*$") {
            if ($null -ne $current) { $rules += [pscustomobject]$current }
            $current = @{ Name = $Matches[1].Trim().Trim('"').Trim("'"); Patterns = @(); Command = "" }
            $inWhenChanged = $false
            continue
        }
        if ($null -eq $current) { continue }
        if ($line -match "^\s{6}whenChanged:\s*$") { $inWhenChanged = $true; continue }
        if ($inWhenChanged -and $line -match "^\s{8}-\s+(.+?)\s*$") { $current.Patterns += $Matches[1].Trim().Trim('"').Trim("'"); continue }
        if ($line -match "^\s{6}command:\s*(.+?)\s*$") { $current.Command = $Matches[1].Trim().Trim('"').Trim("'"); $inWhenChanged = $false; continue }
    }
    if ($null -ne $current) { $rules += [pscustomobject]$current }
    return $rules
}

function Get-NestedBoolean($ConfigText, $SectionName, $KeyName, [bool]$Default) {
    if ([string]::IsNullOrWhiteSpace($ConfigText)) { return $Default }
    $lines = $ConfigText -split "`r?`n"
    $inSection = $false
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") { $inSection = $true; continue }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") { break }
        if ($inSection -and $line -match "^\s{2}$([regex]::Escape($KeyName)):\s*(.+?)\s*$") {
            switch -Regex ($Matches[1].Trim().Trim('"').Trim("'").ToLowerInvariant()) {
                "^(true|1|yes|y)$" { return $true }
                "^(false|0|no|n)$" { return $false }
            }
        }
    }
    return $Default
}

function Get-DefaultCommand($ConfigText) {
    if ($ConfigText -match "(?ms)^testSelection:\s*.*?^\s{2}defaultCommand:\s*(`"([^`"]*)`"|'([^']*)'|([^\r\n#]*))") {
        foreach ($group in @($Matches[2], $Matches[3], $Matches[4])) {
            if (-not [string]::IsNullOrWhiteSpace($group)) { return $group.Trim() }
        }
    }
    return ""
}

function Invoke-Selection($Path) {
    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    Write-Info "Selecting tests for: $fullPath"
    $blockingReasons = @()
    $warnings = @()
    if (-not (Test-GitUsable $fullPath)) {
        $blockingReasons += "Git status failed for repository: $fullPath"
        return New-TestSelectionResult "fail" $blockingReasons $warnings ([pscustomobject]@{ repoPath = $fullPath; changedFiles = @(); matchedRules = @(); selectedCommands = @() })
    }

    $changedFiles = Get-ChangedFiles $fullPath $Staged.IsPresent
    $configText = Get-ConfigText $ConfigPath
    $matrixEnabled = Get-NestedBoolean $configText "testMatrix" "enabled" $false
    $matrixRules = if ($matrixEnabled) { Get-TestRules $configText "testMatrix" } else { @() }
    $rules = Get-TestRules $configText "testSelection"
    $selected = @()
    $selectedFromMatrix = $false
    foreach ($rule in $matrixRules) {
        foreach ($file in $changedFiles) {
            if (@($rule.Patterns | Where-Object { Test-GlobMatch $file $_ }).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($rule.Command)) {
                $selected += [pscustomobject]@{ rule = $rule.Name; command = $rule.Command; file = $file; source = "testMatrix" }
                break
            }
        }
    }
    if ($selected.Count -gt 0) { $selectedFromMatrix = $true }
    if (-not $selectedFromMatrix) {
        foreach ($rule in $rules) {
            foreach ($file in $changedFiles) {
                if (@($rule.Patterns | Where-Object { Test-GlobMatch $file $_ }).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($rule.Command)) {
                    $selected += [pscustomobject]@{ rule = $rule.Name; command = $rule.Command; file = $file; source = "testSelection" }
                    break
                }
            }
        }
    }
    $commands = @($selected | Select-Object -ExpandProperty command -Unique)
    if ($commands.Count -eq 0) {
        $defaultCommand = Get-DefaultCommand $configText
        if (-not [string]::IsNullOrWhiteSpace($defaultCommand)) { $commands = @($defaultCommand) }
    }
    if ($commands.Count -eq 0 -and $changedFiles.Count -gt 0) {
        $message = "No matching test rule found."
        if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
    }
    foreach ($command in $commands) { Write-Info "Selected test command: $command" }
    $evidence = [pscustomobject]@{
        repoPath = $fullPath
        changedFiles = @($changedFiles)
        matchedRules = @($selected | Select-Object -ExpandProperty rule -Unique)
        matchedSources = @($selected | Select-Object -ExpandProperty source -Unique)
        selectedCommands = @($commands)
    }
    if ($blockingReasons.Count -gt 0) { return New-TestSelectionResult "fail" $blockingReasons $warnings $evidence }
    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    return New-TestSelectionResult $status @() $warnings $evidence
}

$resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path
if (Test-GitRepo $resolvedRepoPath) {
    $result = Invoke-Selection $resolvedRepoPath
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
    exit 0
}

$childRepos = @(Get-ChildItem -LiteralPath $resolvedRepoPath -Directory -Force | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ".git") })
if ($childRepos.Count -eq 0) {
    $result = New-TestSelectionResult "fail" @("No Git repository found at '$resolvedRepoPath' or its first-level child directories.") @() ([pscustomobject]@{ repoPath = $resolvedRepoPath; changedFiles = @(); matchedRules = @(); selectedCommands = @() })
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 } else { Write-Fail $result.blockingReasons[0] }
    exit 1
}

$results = @($childRepos | ForEach-Object { Invoke-Selection $_.FullName })
$exitCode = if (@($results | Where-Object { $_.status -eq "fail" }).Count -gt 0) { 1 } else { 0 }
$final = [pscustomobject]@{
    schemaVersion = "1.0"
    gate = "test-selection"
    status = if ($exitCode -ne 0) { "fail" } elseif (@($results | Where-Object { $_.status -eq "warn" }).Count -gt 0) { "warn" } else { "pass" }
    blocking = $exitCode -ne 0
    blockingReasons = @($results | ForEach-Object { $_.blockingReasons } | Where-Object { $_ } | Sort-Object -Unique)
    warnings = @($results | ForEach-Object { $_.warnings } | Where-Object { $_ } | Sort-Object -Unique)
    evidence = [pscustomobject]@{
        repoPath = $resolvedRepoPath
        repositories = @($results)
        matchedRules = @($results | ForEach-Object { $_.evidence.matchedRules } | Where-Object { $_ } | Sort-Object -Unique)
        selectedCommands = @($results | ForEach-Object { $_.evidence.selectedCommands } | Where-Object { $_ } | Sort-Object -Unique)
    }
    suggestedActions = if ($exitCode -ne 0) { @("Configure testSelection rules in .ai-guard/config.yml.") } else { @() }
    startedAt = $startedAt
    finishedAt = (Get-Date).ToString("o")
}
if ($OutputJson) { $final | ConvertTo-Json -Depth 10 }
exit $exitCode
