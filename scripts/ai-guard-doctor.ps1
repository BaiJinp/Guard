param(
    [string]$ProjectPath = ".",
    [string]$ConfigPath = "",
    [switch]$OutputJson,
    [switch]$Strict
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-DoctorResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "doctor"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Run /tran:doctor after fixing blocking setup issues.") } else { @("Run /tran:init . --hook when the team is ready to enable pre-commit enforcement.") }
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

function Get-GitRepos($Path) {
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    if (Test-GitRepo $resolved) { return @($resolved) }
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

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path $root ".ai-guard\config.yml"
} elseif (-not [IO.Path]::IsPathRooted($ConfigPath)) {
    $ConfigPath = Join-Path $root $ConfigPath
}

$blockingReasons = @()
$warnings = @()

$configValidateScript = Join-Path $scriptRoot "ai-guard-config-validate.ps1"
$configOutput = $null
$configStatus = "missing"
if (Test-Path -LiteralPath $configValidateScript) {
    $configOutput = & $configValidateScript -ProjectPath $root -ConfigPath $ConfigPath -OutputJson 2>&1
    $configExit = $LASTEXITCODE
    try {
        $configResult = (($configOutput | Out-String).Trim() | ConvertFrom-Json)
        $configStatus = $configResult.status
        $warnings += @($configResult.warnings | Where-Object { $_ })
        if ($configExit -ne 0) { $blockingReasons += @($configResult.blockingReasons | Where-Object { $_ }) }
    } catch {
        $configStatus = "fail"
        $blockingReasons += "Config validation did not return valid JSON."
    }
} else {
    $blockingReasons += "Missing config validator script: scripts\ai-guard-config-validate.ps1"
}

$requiredScripts = @("tran-guard-check.ps1", "ai-guard-doctor.ps1", "ai-guard-config-validate.ps1", "ai-exception-gate.ps1", "ai-guard-init.ps1", "ai-guard-metrics.ps1")
$missingScripts = @()
foreach ($scriptName in $requiredScripts) {
    if (-not (Test-Path -LiteralPath (Join-Path $root "scripts\$scriptName"))) {
        $missingScripts += $scriptName
    }
}
if ($missingScripts.Count -gt 0) { $blockingReasons += "Required scripts missing: $($missingScripts -join ', ')" }

$codexPromptPath = Join-Path $root ".codex\prompts\tran-doctor.md"
$doctorPromptExists = Test-Path -LiteralPath $codexPromptPath
if (-not $doctorPromptExists) {
    $warnings += "Codex doctor prompt missing: .codex\prompts\tran-doctor.md"
}

$gitRepos = @(Get-GitRepos $root)
$gitAvailable = $gitRepos.Count -gt 0
if (-not $gitAvailable) {
    $warnings += "No Git repository found at project root or first-level child directories. Strict/CI Change Gate cannot collect Git diff evidence and will block."
}

$projectProfilePath = Join-Path $root ".ai-guard\project-profile.md"
if (-not (Test-Path -LiteralPath $projectProfilePath)) {
    $warnings += "Project profile missing. Run /tran:init before the first guarded development task."
}

$configText = Get-ConfigText $ConfigPath
$testCommand = Get-NestedValue $configText "ci" "testCommand" ""
$requireTest = Get-NestedValue $configText "ci" "requireTest" "false"
$enforcementMode = Get-NestedValue $configText "rollout" "enforcementMode" "block"
if ([string]::IsNullOrWhiteSpace($testCommand) -and $requireTest -eq "true") {
    $warnings += "ci.requireTest is true but ci.testCommand is empty. Test selection must match changed files or the gate will block."
}

$ciGithub = Test-Path -LiteralPath (Join-Path $root ".github\workflows\ai-coding-guard.yml")
$ciGitlab = Test-Path -LiteralPath (Join-Path $root ".ai-guard\ci\gitlab-ci-ai-guard.yml")
$hookCount = 0
foreach ($repo in $gitRepos) {
    $gitDir = Join-Path $repo ".git"
    if (Test-Path -LiteralPath (Join-Path $gitDir "hooks\pre-commit")) {
        $hookCount++
    }
}

if ($Strict -and $warnings.Count -gt 0) {
    $blockingReasons += @($warnings)
}

foreach ($reason in $blockingReasons) { Write-Fail $reason }
foreach ($warning in $warnings) { Write-Warn $warning }

$status = if ($blockingReasons.Count -gt 0) { "fail" } else { "pass" }
$result = New-DoctorResult $status $blockingReasons $warnings ([pscustomobject]@{
    projectPath = $root
    configPath = $ConfigPath
    configStatus = $configStatus
    gitAvailable = $gitAvailable
    gitRepositoryCount = $gitRepos.Count
    gitRepositories = @($gitRepos)
    missingScripts = @($missingScripts)
    codexDoctorPrompt = $doctorPromptExists
    projectProfile = Test-Path -LiteralPath $projectProfilePath
    ci = [pscustomobject]@{
        github = $ciGithub
        gitlab = $ciGitlab
        testCommand = $testCommand
        requireTest = $requireTest
    }
    enforcementMode = $enforcementMode
    installedHookCount = $hookCount
})

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 } else { Write-Info "Doctor status: $status" }
if ($status -eq "fail") { exit 1 }
exit 0
