param(
    [string]$RepoPath = ".",
    [string]$TestCommand = "",
    [string]$RunRecord = "",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [switch]$SkipSelection,
    [switch]$RequireTestCommand,
    [switch]$Strict,
    [switch]$Staged,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-TestResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "test"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Fix failing tests or configure valid test commands.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Invoke-TestCommand($Command, $WorkingDirectory) {
    Write-Info "Executing test command: $Command"
    $previous = Get-Location
    try {
        Set-Location -LiteralPath $WorkingDirectory
        $shell = if ((Get-Variable IsWindows -ErrorAction SilentlyContinue) -and -not $IsWindows) { "pwsh" } else { "powershell" }
        $output = & $shell -NoProfile -Command $Command 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        Set-Location $previous
    }
    return [pscustomobject]@{
        command = $Command
        exitCode = $exitCode
        outputSummary = (($output | Select-Object -First 40) -join "`n")
    }
}

$repoRoot = (Resolve-Path -LiteralPath $RepoPath).Path
$blockingReasons = @()
$warnings = @()
$commands = @()
$commandTargets = @()
$selection = $null

if (-not [string]::IsNullOrWhiteSpace($TestCommand)) {
    $commands = @($TestCommand)
    $commandTargets = @([pscustomobject]@{ command = $TestCommand; repoPath = $repoRoot })
} elseif (-not $SkipSelection) {
    $selectScript = Join-Path $scriptRoot "ai-test-select.ps1"
    if (Test-Path -LiteralPath $selectScript) {
        $selectParams = @{ RepoPath = $RepoPath; ConfigPath = $ConfigPath; OutputJson = $true }
        if ($Staged) { $selectParams.Staged = $true }
        if ($Strict) { $selectParams.Strict = $true }
        $selectionOutput = & $selectScript @selectParams
        $selection = (($selectionOutput | Out-String).Trim() | ConvertFrom-Json)
        if ($LASTEXITCODE -ne 0) {
            $blockingReasons += @($selection.blockingReasons)
        }
        if ($selection.evidence.repositories) {
            foreach ($repoSelection in @($selection.evidence.repositories)) {
                foreach ($command in @($repoSelection.evidence.selectedCommands)) {
                    if (-not [string]::IsNullOrWhiteSpace($command)) {
                        $commandTargets += [pscustomobject]@{ command = $command; repoPath = $repoSelection.evidence.repoPath }
                    }
                }
            }
        } elseif ($selection.evidence.selectedCommands) {
            foreach ($command in @($selection.evidence.selectedCommands)) {
                if (-not [string]::IsNullOrWhiteSpace($command)) {
                    $commandTargets += [pscustomobject]@{ command = $command; repoPath = $selection.evidence.repoPath }
                }
            }
        }
        $commands = @($commandTargets | Select-Object -ExpandProperty command -Unique)
    } else {
        $message = "Test selection script not found: $selectScript"
        if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
    }
}

if ($commands.Count -eq 0) {
    $message = "No test command provided or selected."
    if ($RequireTestCommand -or $Strict) { $blockingReasons += $message } else { $warnings += $message }
}

$executions = @()
if ($blockingReasons.Count -eq 0) {
    if ($commandTargets.Count -eq 0) {
        foreach ($command in $commands) {
            $commandTargets += [pscustomobject]@{ command = $command; repoPath = $repoRoot }
        }
    }
    foreach ($target in $commandTargets) {
        $workingDirectory = if ([string]::IsNullOrWhiteSpace($target.repoPath)) { $repoRoot } else { $target.repoPath }
        $execution = Invoke-TestCommand $target.command $workingDirectory
        $executions += $execution
        if ($execution.exitCode -ne 0) {
            $blockingReasons += "Test command failed: $($target.command)"
            break
        }
    }
}

if (-not [string]::IsNullOrWhiteSpace($RunRecord) -and -not (Test-Path -LiteralPath $RunRecord)) {
    $message = "Run record not found: $RunRecord"
    if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
}

$evidence = [pscustomobject]@{
    repoPath = $repoRoot
    selection = $selection
    commands = @($executions)
    commandTargets = @($commandTargets)
    configuredCommands = @($commands)
    runRecord = $RunRecord
}

if ($blockingReasons.Count -gt 0) {
    Write-Fail "Test Gate failed."
    $result = New-TestResult "fail" $blockingReasons $warnings $evidence
} else {
    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    $result = New-TestResult $status @() $warnings $evidence
}

if ($OutputJson) { $result | ConvertTo-Json -Depth 10 }
if ($result.status -eq "fail") { exit 1 }
exit 0
