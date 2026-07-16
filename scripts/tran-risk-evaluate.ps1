param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [ValidateSet("L0", "L1", "L2", "L3", "L4")]
    [string]$RequestedLevel = "L2",
    [switch]$Staged,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"

function Get-NowIso { return (Get-Date).ToString("o") }

function New-GateResult($Status, $RiskLevel, $EffectiveLevel, $Repo, $BlockingReasons, $Warnings, $Evidence, $SuggestedActions) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "risk"
        status = $Status
        riskLevel = $RiskLevel
        requestedLevel = $RequestedLevel
        effectiveLevel = $EffectiveLevel
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = @($SuggestedActions)
        startedAt = $script:StartedAt
        finishedAt = Get-NowIso
    }
}

function Write-Json($Value) {
    $Value | ConvertTo-Json -Depth 8
}

function Write-Human($Result) {
    Write-Host "[INFO] Risk Gate: $($Result.status)"
    Write-Host "[INFO] Requested level: $($Result.requestedLevel)"
    Write-Host "[INFO] Effective level: $($Result.effectiveLevel)"
    Write-Host "[INFO] Repository: $($Result.evidence.repoPath)"
    Write-Host "[INFO] Changed files: $($Result.evidence.changedFileCount)"
    foreach ($warning in $Result.warnings) {
        Write-Host "[WARN] $warning" -ForegroundColor Yellow
    }
    foreach ($reason in $Result.blockingReasons) {
        Write-Host "[FAIL] $reason" -ForegroundColor Red
    }
}

function Get-LevelRank($Level) {
    switch ($Level) {
        "L0" { return 0 }
        "L1" { return 1 }
        "L2" { return 2 }
        "L3" { return 3 }
        "L4" { return 4 }
    }
}

function Get-LevelByRank($Rank) {
    switch ($Rank) {
        0 { return "L0" }
        1 { return "L1" }
        2 { return "L2" }
        3 { return "L3" }
        default { return "L4" }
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

function Get-RepoTargets($Path) {
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    if (Test-GitRepo $resolved) {
        return @($resolved)
    }

    return @(
        Get-ChildItem -LiteralPath $resolved -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ".git") } |
            ForEach-Object { $_.FullName }
    )
}

function Get-ConfigText($Path) {
    if (Test-Path -LiteralPath $Path) {
        return Get-Content -Raw -Encoding UTF8 -LiteralPath $Path
    }
    return ""
}

function Get-ConfigInt($Text, $Name, $Default) {
    $escapedName = [regex]::Escape($Name)
    if ($Text -match "(?m)^\s*$escapedName\s*:\s*(\d+)\s*$") {
        return [int]$Matches[1]
    }
    return $Default
}

function Get-ConfigList($Text, $SectionName, $Fallback) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Fallback }
    $lines = $Text -split "`r?`n"
    $inSection = $false
    $items = @()
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") {
            $inSection = $true
            continue
        }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") {
            break
        }
        if ($inSection -and $line -match "^\s{2}-\s+(.+?)\s*$") {
            $items += $Matches[1].Trim().Trim('"').Trim("'")
        }
    }
    if ($items.Count -eq 0) { return $Fallback }
    return $items
}

function Get-NestedConfigList($Text, $SectionName, $ListName, $Fallback) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $Fallback }
    $lines = $Text -split "`r?`n"
    $inSection = $false
    $inList = $false
    $items = @()
    foreach ($line in $lines) {
        if ($line -match "^$([regex]::Escape($SectionName)):\s*$") {
            $inSection = $true
            continue
        }
        if ($inSection -and $line -match "^[A-Za-z0-9_-]+:\s*" -and $line -notmatch "^\s") {
            break
        }
        if ($inSection -and $line -match "^\s{2}$([regex]::Escape($ListName)):\s*$") {
            $inList = $true
            continue
        }
        if ($inList -and $line -match "^\s{4}-\s+(.+?)\s*$") {
            $items += $Matches[1].Trim().Trim('"').Trim("'")
            continue
        }
        if ($inList -and $line -match "^\s{2}[A-Za-z0-9_-]+:\s*") {
            $inList = $false
        }
    }
    if ($items.Count -eq 0) { return $Fallback }
    return $items
}

function Get-ChangedFiles($Path, [bool]$OnlyStaged) {
    if ($OnlyStaged) {
        return @(git -C $Path diff --cached --name-only | Where-Object { $_ -and $_.Trim() } | Sort-Object -Unique)
    }
    $files = @(git -C $Path diff --name-only)
    $files += @(git -C $Path diff --cached --name-only)
    $files += @(git -C $Path ls-files --others --exclude-standard)
    return @($files | Where-Object { $_ -and $_.Trim() } | Sort-Object -Unique)
}

function Test-PathLike($File, [string[]]$Patterns) {
    $normalized = $File.Replace("\", "/")
    foreach ($pattern in $Patterns) {
        if ([string]::IsNullOrWhiteSpace($pattern)) { continue }
        $p = $pattern.Replace("\", "/")
        if ($normalized -like "*$p*") { return $true }
    }
    return $false
}

function Get-LargeDiffFiles($Path, $Limit, [bool]$OnlyStaged) {
    if ($OnlyStaged) {
        $numstat = git -C $Path diff --cached --numstat
    } else {
        $numstat = git -C $Path diff --numstat
    }
    return @(
        $numstat | ForEach-Object {
            $parts = $_ -split "\s+"
            if ($parts.Count -ge 3 -and $parts[0] -match "^\d+$" -and $parts[1] -match "^\d+$") {
                $total = [int]$parts[0] + [int]$parts[1]
                if ($total -gt $Limit) {
                    "$($parts[2]) ($total changed lines)"
                }
            }
        } | Where-Object { $_ }
    )
}

function Invoke-RiskEvaluation($Path, $ConfigText) {
    $repo = (Resolve-Path -LiteralPath $Path).Path
    $blockingReasons = @()
    $warnings = @()
    $suggestedActions = @()

    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $statusOutput = git -C $repo status --short 2>&1
    $statusExit = $LASTEXITCODE
    $ErrorActionPreference = $previous
    if ($statusExit -ne 0) {
        $blockingReasons += "Git status failed for repository: $repo"
        $evidence = [pscustomobject]@{
            repoPath = $repo
            gitOutput = @($statusOutput)
            changedFiles = @()
            changedFileCount = 0
            topLevelModules = @()
            sensitiveFiles = @()
            apiLikeFiles = @()
            largeDiffFiles = @()
        }
        return New-GateResult "fail" "L0" "L0" $repo $blockingReasons $warnings $evidence @("Fix Git repository access before running gates.")
    }

    $maxChangedFiles = Get-ConfigInt $ConfigText "maxChangedFiles" 12
    $maxTopLevelModules = Get-ConfigInt $ConfigText "maxTopLevelModules" 1
    $maxChangedLinesPerFile = Get-ConfigInt $ConfigText "maxChangedLinesPerFile" 300
    $riskPaths = Get-ConfigList $ConfigText "riskPaths" @("pom.xml", "package.json", ".gitlab-ci.yml", ".github/", "gateway", "interceptor", "security", "auth", "permission")
    $apiPatterns = Get-NestedConfigList $ConfigText "riskEvaluation" "apiLikePatterns" @("Controller.java", "DTO.java", "VO.java", "Request.java", "Response.java", "/api/", "openapi.json", "openapi.yaml", "swagger.json")
    $l4Patterns = Get-NestedConfigList $ConfigText "riskEvaluation" "l4Patterns" @("deploy", "release", "production", "emergency", "exceptions")

    $changedFiles = Get-ChangedFiles $repo $Staged.IsPresent
    $topLevelModules = @(
        $changedFiles |
            ForEach-Object { ($_ -split "/|\\")[0] } |
            Where-Object { $_ -and $_ -notin @(".gitignore", "README.md", "AGENTS.md", "CLAUDE.md") } |
            Sort-Object -Unique
    )
    $sensitiveFiles = @($changedFiles | Where-Object { Test-PathLike $_ $riskPaths } | Sort-Object -Unique)
    $apiLikeFiles = @($changedFiles | Where-Object { Test-PathLike $_ $apiPatterns } | Sort-Object -Unique)
    $l4Files = @($changedFiles | Where-Object { Test-PathLike $_ $l4Patterns } | Sort-Object -Unique)
    $largeDiffFiles = Get-LargeDiffFiles $repo $maxChangedLinesPerFile $Staged.IsPresent

    $computedRank = 2
    if ($changedFiles.Count -eq 0) {
        $computedRank = 0
    } elseif ($changedFiles.Count -le 3 -and $topLevelModules.Count -le 1 -and $sensitiveFiles.Count -eq 0 -and $apiLikeFiles.Count -eq 0 -and $largeDiffFiles.Count -eq 0) {
        $computedRank = 1
    }
    if ($changedFiles.Count -gt $maxChangedFiles -or $topLevelModules.Count -gt $maxTopLevelModules -or $largeDiffFiles.Count -gt 0 -or $sensitiveFiles.Count -gt 0 -or $apiLikeFiles.Count -gt 0) {
        $computedRank = [Math]::Max($computedRank, 3)
    }
    if ($l4Files.Count -gt 0 -or $RequestedLevel -eq "L4") {
        $computedRank = 4
    }

    $requestedRank = Get-LevelRank $RequestedLevel
    $effectiveRank = [Math]::Max($requestedRank, $computedRank)
    $riskLevel = Get-LevelByRank $computedRank
    $effectiveLevel = Get-LevelByRank $effectiveRank

    if ($requestedRank -lt $computedRank) {
        $warnings += "Requested level $RequestedLevel is lower than computed level $riskLevel. Effective level is $effectiveLevel."
    }
    if ($effectiveRank -ge 3) {
        $suggestedActions += "Run strict gates for $effectiveLevel."
    }

    $evidence = [pscustomobject]@{
        repoPath = $repo
        changedFiles = @($changedFiles)
        changedFileCount = $changedFiles.Count
        topLevelModules = @($topLevelModules)
        sensitiveFiles = @($sensitiveFiles)
        apiLikeFiles = @($apiLikeFiles)
        l4Files = @($l4Files)
        largeDiffFiles = @($largeDiffFiles)
        thresholds = [pscustomobject]@{
            maxChangedFiles = $maxChangedFiles
            maxTopLevelModules = $maxTopLevelModules
            maxChangedLinesPerFile = $maxChangedLinesPerFile
        }
    }

    return New-GateResult "pass" $riskLevel $effectiveLevel $repo $blockingReasons $warnings $evidence $suggestedActions
}

$script:StartedAt = Get-NowIso
$configText = Get-ConfigText $ConfigPath
$targets = Get-RepoTargets $RepoPath

if ($targets.Count -eq 0) {
    $resolved = (Resolve-Path -LiteralPath $RepoPath).Path
    $result = New-GateResult "fail" "L0" "L0" $resolved @("No Git repository found at '$resolved' or its first-level child directories.") @() ([pscustomobject]@{
        repoPath = $resolved
        changedFiles = @()
        changedFileCount = 0
        topLevelModules = @()
        sensitiveFiles = @()
        apiLikeFiles = @()
        largeDiffFiles = @()
    }) @("Run AI Guard inside a Git repository or pass -RepoPath explicitly.")
    if ($OutputJson) { Write-Json $result } else { Write-Human $result }
    exit 1
}

$results = @($targets | ForEach-Object { Invoke-RiskEvaluation $_ $configText })
$final = if ($results.Count -eq 1) {
    $results[0]
} else {
    $maxRank = 0
    foreach ($result in $results) {
        $maxRank = [Math]::Max($maxRank, (Get-LevelRank $result.effectiveLevel))
    }
    [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "risk"
        status = if (@($results | Where-Object { $_.status -eq "fail" }).Count -gt 0) { "fail" } else { "pass" }
        riskLevel = Get-LevelByRank $maxRank
        requestedLevel = $RequestedLevel
        effectiveLevel = Get-LevelByRank $maxRank
        blocking = @($results | Where-Object { $_.blocking }).Count -gt 0
        blockingReasons = @($results | ForEach-Object { $_.blockingReasons } | Where-Object { $_ })
        warnings = @($results | ForEach-Object { $_.warnings } | Where-Object { $_ })
        evidence = [pscustomobject]@{
            repoPath = (Resolve-Path -LiteralPath $RepoPath).Path
            repositories = @($results)
            changedFiles = @($results | ForEach-Object { $_.evidence.changedFiles } | Where-Object { $_ } | Sort-Object -Unique)
            changedFileCount = (@($results | ForEach-Object { $_.evidence.changedFiles } | Where-Object { $_ } | Sort-Object -Unique)).Count
        }
        suggestedActions = @($results | ForEach-Object { $_.suggestedActions } | Where-Object { $_ } | Sort-Object -Unique)
        startedAt = $script:StartedAt
        finishedAt = Get-NowIso
    }
}

if ($OutputJson) {
    Write-Json $final
} else {
    if ($results.Count -gt 1) {
        foreach ($result in $results) { Write-Human $result }
        Write-Host "[INFO] Effective workspace level: $($final.effectiveLevel)"
    } else {
        Write-Human $final
    }
}

if ($final.status -eq "fail") { exit 1 }
exit 0
