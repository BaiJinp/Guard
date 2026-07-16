param(
    [string]$RepoPath = ".",
    [int]$MaxChangedFiles = 12,
    [int]$MaxTopLevelModules = 1,
    [int]$MaxChangedLinesPerFile = 300,
    [switch]$Staged,
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"

function Write-Fail($Message) {
    if ($OutputJson) { return }
    Write-Host "[FAIL] $Message" -ForegroundColor Red
}

function Write-Info($Message) {
    if ($OutputJson) { return }
    Write-Host "[INFO] $Message"
}

function Write-Warn($Message) {
    if ($OutputJson) { return }
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function New-ChangeResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "change"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Reduce change scope or create an exception record.") } else { @() }
        startedAt = $script:StartedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Test-GitRepo($Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        git -C $Path rev-parse --is-inside-work-tree *> $null
        return $LASTEXITCODE -eq 0
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Test-GitSafeDirectory($Path) {
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = git -C $Path status --short 2>&1
        if ($LASTEXITCODE -eq 0) {
            return $true
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    if (($output -join "`n") -like "*dubious ownership*") {
        Write-Fail "Git safe.directory blocks repository: $Path"
        Write-Host "Run this once if you trust the repository:"
        Write-Host "  git config --global --add safe.directory $Path"
        return $false
    }

    Write-Fail "Git status failed for repository: $Path"
    $output | ForEach-Object { Write-Host "  $_" }
    return $false
}

function Get-ChangedFiles($Path, [bool]$OnlyStaged) {
    if ($OnlyStaged) {
        $files = git -C $Path diff --cached --name-only
    } else {
        $files = git -C $Path diff --name-only
        $stagedFiles = git -C $Path diff --cached --name-only
        $untrackedFiles = git -C $Path ls-files --others --exclude-standard
        $files = @($files) + @($stagedFiles) + @($untrackedFiles)
    }

    return @($files | Where-Object { $_ -and $_.Trim() } | Sort-Object -Unique)
}

function Test-SourceLikeFile($File) {
    $normalized = $File.Replace("\", "/").ToLowerInvariant()
    $extensions = @(".java", ".kt", ".cs", ".go", ".js", ".jsx", ".ts", ".tsx", ".vue", ".py", ".rb", ".php")
    foreach ($extension in $extensions) {
        if ($normalized.EndsWith($extension)) { return $true }
    }
    return $false
}

function Get-CodingStandardsMustRuleIds($StandardsPath) {
    $ruleIds = @()
    if (-not (Test-Path -LiteralPath $StandardsPath)) { return $ruleIds }

    $currentRuleId = ""
    $currentRuleIsMust = $false
    $lines = Get-Content -LiteralPath $StandardsPath -Encoding UTF8
    foreach ($line in $lines) {
        if ($line -match "^\s*#{2,6}\s+(R\d{3,})\b") {
            if ($currentRuleId -and $currentRuleIsMust) { $ruleIds += $currentRuleId }
            $currentRuleId = $Matches[1]
            $currentRuleIsMust = $false
            continue
        }
        if ($currentRuleId -and $line -match "\bMUST\b") {
            $currentRuleIsMust = $true
        }
    }
    if ($currentRuleId -and $currentRuleIsMust) { $ruleIds += $currentRuleId }
    return @($ruleIds | Sort-Object -Unique)
}

function Get-DeliverySummaryEvidence($Path) {
    foreach ($relativePath in @(".ai-guard\delivery-summary.md", "docs\change-summary.md")) {
        $candidate = Join-Path $Path $relativePath
        if (Test-Path -LiteralPath $candidate) {
            return [pscustomobject]@{
                path = $relativePath
                text = Get-Content -LiteralPath $candidate -Raw -Encoding UTF8
            }
        }
    }
    return [pscustomobject]@{
        path = ""
        text = ""
    }
}

function New-GitUnavailableResult($Path, [bool]$ShouldBlock) {
    $message = "Not a Git repository: $Path. Change Gate cannot collect diff evidence."
    $evidence = [pscustomobject]@{
        repoPath = $Path
        changedFiles = @()
        highRiskFiles = @()
        largeDiffFiles = @()
        topLevelModules = @()
        suspiciousFiles = @()
        gitAvailable = $false
    }
    if ($ShouldBlock) {
        Write-Fail $message
        return New-ChangeResult "fail" @($message) @() $evidence
    }
    Write-Warn "$message Skipping change guard in non-strict mode."
    return New-ChangeResult "warn" @() @($message) $evidence
}

function Invoke-Guard($Path) {
    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    Write-Info "Checking repository: $fullPath"

    $warnings = @()
    $blockingReasons = @()

    if (-not (Test-GitSafeDirectory $fullPath)) {
        $blockingReasons += "Git status failed for repository: $fullPath"
        return New-ChangeResult "fail" $blockingReasons $warnings ([pscustomobject]@{
            repoPath = $fullPath
            changedFiles = @()
            highRiskFiles = @()
            largeDiffFiles = @()
            topLevelModules = @()
            suspiciousFiles = @()
        })
    }

    $changedFiles = Get-ChangedFiles $fullPath $Staged.IsPresent
    if ($changedFiles.Count -eq 0) {
        Write-Info "No changed files found."
        return New-ChangeResult "pass" @() @() ([pscustomobject]@{
            repoPath = $fullPath
            changedFiles = @()
            highRiskFiles = @()
            largeDiffFiles = @()
            topLevelModules = @()
            suspiciousFiles = @()
        })
    }

    Write-Info "Changed files: $($changedFiles.Count)"

    if ($changedFiles.Count -gt $MaxChangedFiles) {
        $blockingReasons += "Changed file count exceeds limit: $($changedFiles.Count) > $MaxChangedFiles"
        Write-Fail $blockingReasons[-1]
    }

    $topLevelModules = @(
        $changedFiles |
            ForEach-Object { ($_ -split "/|\\")[0] } |
            Where-Object { $_ -and $_ -notin @(".gitignore", "README.md", "AGENTS.md", "CLAUDE.md") } |
            Sort-Object -Unique
    )

    if ($topLevelModules.Count -gt $MaxTopLevelModules) {
        $blockingReasons += "Changed top-level modules exceed limit: $($topLevelModules -join ', ')"
        Write-Fail $blockingReasons[-1]
    }

    $highRiskPatterns = @(
        "pom.xml",
        "package.json",
        "pnpm-lock.yaml",
        "package-lock.json",
        "yarn.lock",
        ".gitlab-ci.yml",
        ".github/",
        "Dockerfile",
        "nginx",
        "gateway",
        "interceptor",
        "filter",
        "security",
        "auth",
        "permission"
    )

    $highRiskFiles = @(
        $changedFiles | Where-Object {
            $file = $_
            $highRiskPatterns | Where-Object { $file -like "*$_*" }
        } | Sort-Object -Unique
    )

    if ($highRiskFiles.Count -gt 0) {
        Write-Warn "High-risk files or paths changed:"
        $highRiskFiles | ForEach-Object { if (-not $OutputJson) { Write-Host "  - $_" } }
        if ($Strict) {
            $blockingReasons += "High-risk files changed in strict mode."
        } else {
            $warnings += "High-risk files or paths changed."
        }
    }

    $numstat = git -C $fullPath diff --numstat
    $largeFiles = @(
        $numstat | ForEach-Object {
            $parts = $_ -split "\s+"
            if ($parts.Count -ge 3 -and $parts[0] -match "^\d+$" -and $parts[1] -match "^\d+$") {
                $total = [int]$parts[0] + [int]$parts[1]
                if ($total -gt $MaxChangedLinesPerFile) {
                    "$($parts[2]) ($total changed lines)"
                }
            }
        } | Where-Object { $_ }
    )

    if ($largeFiles.Count -gt 0) {
        Write-Warn "Large file diffs detected:"
        $largeFiles | ForEach-Object { if (-not $OutputJson) { Write-Host "  - $_" } }
        if ($Strict) {
            $blockingReasons += "Large file diffs detected in strict mode."
        } else {
            $warnings += "Large file diffs detected."
        }
    }

    $suspiciousPatterns = @(
        "TODO AI",
        "generated by AI",
        "auto-generated by codex",
        "temporary workaround"
    )

    $suspiciousHits = @()
    foreach ($file in $changedFiles) {
        $filePath = Join-Path $fullPath $file
        if (-not (Test-Path -LiteralPath $filePath)) {
            continue
        }

        $match = Select-String -LiteralPath $filePath -Pattern $suspiciousPatterns -SimpleMatch -ErrorAction SilentlyContinue
        if ($match) {
            $suspiciousHits += $file
        }
    }

    $suspiciousHits = @($suspiciousHits | Sort-Object -Unique)
    if ($suspiciousHits.Count -gt 0) {
        Write-Warn "Suspicious AI or temporary markers detected:"
        $suspiciousHits | ForEach-Object { if (-not $OutputJson) { Write-Host "  - $_" } }
        if ($Strict) {
            $blockingReasons += "Suspicious AI or temporary markers detected in strict mode."
        } else {
            $warnings += "Suspicious AI or temporary markers detected."
        }
    }

    # ── Coding Standards presence check ──────────────────────────────────
    $csEnabled        = $true
    $csStandardsPath  = ".ai-guard\coding-standards.md"
    $csRequiredFrom   = "L2"
    $csEffectiveLevel = "L2"
    $csConfigPath     = Join-Path $Path ".ai-guard\config.yml"
    if (Test-Path -LiteralPath $csConfigPath) {
        $csContent = Get-Content -LiteralPath $csConfigPath -Raw -ErrorAction SilentlyContinue
        if ($csContent) {
            if ($csContent -match 'ci[\s\S]*?defaultLevel:\s*(\S+)') {
                $csEffectiveLevel = ($Matches[1] -replace '[\r\n"]', '').Trim()
            }
            if ($csContent -match 'codingStandards[\s\S]*?enabled:\s*(\S+)') {
                $csEnabled = $Matches[1] -notmatch '^(false|no|0)$'
            }
            if ($csContent -match 'codingStandards[\s\S]*?standardsPath:\s*(\S+)') {
                $csStandardsPath = ($Matches[1] -replace '[\r\n"]', '').Trim() -replace '/', '\'
            }
            if ($csContent -match 'codingStandards[\s\S]*?requiredFromLevel:\s*(\S+)') {
                $csRequiredFrom = ($Matches[1] -replace '[\r\n"]', '').Trim()
            }
        }
    }
    if ($env:AI_GUARD_LEVEL) { $csEffectiveLevel = $env:AI_GUARD_LEVEL }
    $csFullPath = Join-Path $Path $csStandardsPath
    $csRankMap = @{ L0 = 0; L1 = 1; L2 = 2; L3 = 3; L4 = 4 }
    $csRequiredRank = if ($csRankMap.ContainsKey($csRequiredFrom)) { $csRankMap[$csRequiredFrom] } else { 2 }
    $csCurrentRank = if ($csRankMap.ContainsKey($csEffectiveLevel)) { $csRankMap[$csEffectiveLevel] } else { 2 }
    $csIsRequired = $csEnabled -and ($csCurrentRank -ge $csRequiredRank)
    $sourceChangedFiles = @($changedFiles | Where-Object { Test-SourceLikeFile $_ })
    $csMustRuleIds = @()
    $csMissingEvidence = @()
    $csDeliveryEvidencePath = ""
    if ($csIsRequired) {
        if (-not (Test-Path -LiteralPath $csFullPath)) {
            if ($Strict) {
                Write-Fail "Coding standards required for $csEffectiveLevel but not found: $csStandardsPath"
                $blockingReasons += "Coding standards file missing: $csStandardsPath"
            } else {
                Write-Warn "Coding standards recommended for $csEffectiveLevel but not found: $csStandardsPath"
                $warnings += "Coding standards file not found: $csStandardsPath"
            }
        } elseif ($sourceChangedFiles.Count -gt 0) {
            $csMustRuleIds = Get-CodingStandardsMustRuleIds $csFullPath
            if ($csMustRuleIds.Count -gt 0) {
                $deliveryEvidence = Get-DeliverySummaryEvidence $Path
                $csDeliveryEvidencePath = $deliveryEvidence.path
                foreach ($ruleId in $csMustRuleIds) {
                    if ([string]::IsNullOrWhiteSpace($deliveryEvidence.text) -or $deliveryEvidence.text -notmatch "\b$([regex]::Escape($ruleId))\b") {
                        $csMissingEvidence += $ruleId
                    }
                }
                if ($csMissingEvidence.Count -gt 0) {
                    $message = "Delivery summary missing coding standards MUST rule evidence: $($csMissingEvidence -join ', ')"
                    if ($Strict) {
                        Write-Fail $message
                        $blockingReasons += $message
                    } else {
                        Write-Warn $message
                        $warnings += $message
                    }
                }
            }
        }
    }

    $evidence = [pscustomobject]@{
        repoPath = $fullPath
        changedFiles = @($changedFiles)
        highRiskFiles = @($highRiskFiles)
        largeDiffFiles = @($largeFiles)
        topLevelModules = @($topLevelModules)
        suspiciousFiles = @($suspiciousHits)
        codingStandards = [pscustomobject]@{
            enabled = $csEnabled
            required = $csIsRequired
            standardsPath = $csStandardsPath
            requiredFromLevel = $csRequiredFrom
            effectiveLevel = $csEffectiveLevel
            sourceChangedFiles = @($sourceChangedFiles)
            mustRuleIds = @($csMustRuleIds)
            deliveryEvidencePath = $csDeliveryEvidencePath
            missingMustEvidence = @($csMissingEvidence)
        }
    }

    if ($blockingReasons.Count -gt 0) {
        Write-Fail "Codex change guard failed. Please reduce scope or explain the exception before continuing."
        return New-ChangeResult "fail" $blockingReasons $warnings $evidence
    }

    Write-Info "Codex change guard passed."
    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    return New-ChangeResult $status @() $warnings $evidence
}

$script:StartedAt = (Get-Date).ToString("o")
$resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path

if (Test-GitRepo $resolvedRepoPath) {
    $result = Invoke-Guard $resolvedRepoPath
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
    exit 0
} else {
    $shouldBlock = $Strict.IsPresent -or -not [string]::IsNullOrWhiteSpace($env:CI)
    $result = New-GitUnavailableResult $resolvedRepoPath $shouldBlock
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
}

exit 0
