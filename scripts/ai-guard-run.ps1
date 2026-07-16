param(
    [string]$SpecPath = ".\docs",
    [string]$RepoPath = ".",
    [ValidateSet("L0", "L1", "L2", "L3", "L4")]
    [string]$Level = "L2",
    [ValidateSet("auto", "generic", "openspec")]
    [string]$Standard = "auto",
    [ValidateSet("all", "product", "spec")]
    [string]$Gate = "all",
    [string]$TestCommand = "",
    [string]$RunRecord = "",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [switch]$EnableContract,
    [switch]$Strict,
    [switch]$SkipSpec,
    [switch]$SkipChange,
    [switch]$SkipContract,
    [switch]$SkipTest
)

$ErrorActionPreference = "Stop"

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$tranGuardScript = Join-Path $scriptRoot "tran-guard-check.ps1"
if (Test-Path -LiteralPath $tranGuardScript) {
    $delegateArgs = @("-SpecPath", $SpecPath, "-RepoPath", $RepoPath, "-Level", $Level, "-Standard", $Standard, "-ConfigPath", $ConfigPath)
    if ($SkipSpec) { $delegateArgs += "-SkipSpec" }
    if ($SkipChange) { $delegateArgs += "-SkipChange" }
    if ($SkipContract -and -not $EnableContract) { $delegateArgs += "-SkipContract" }
    if ($SkipTest) { $delegateArgs += "-SkipTest" }
    & $tranGuardScript @delegateArgs
    exit $LASTEXITCODE
}

$exitCode = 0

function Update-ExitCode($StepName) {
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[FAIL] $StepName failed with exit code $LASTEXITCODE" -ForegroundColor Red
        return $LASTEXITCODE
    }

    Write-Host "[INFO] $StepName passed"
    return 0
}

function Enable-StrictForLevel($TaskLevel, [bool]$ExplicitStrict) {
    if ($ExplicitStrict) {
        return $true
    }

    return $TaskLevel -in @("L3", "L4")
}

$effectiveStrict = Enable-StrictForLevel $Level $Strict.IsPresent
$effectiveContract = $EnableContract.IsPresent -or $effectiveStrict

switch ($Level) {
    "L0" {
        $SkipSpec = $true
        $SkipChange = $true
        $SkipContract = $true
        $SkipTest = $true
    }
    "L1" {
        $SkipSpec = $true
    }
    "L2" { }
    "L3" { }
    "L4" { }
}

Write-Host "[INFO] AI Guard level: $Level"
Write-Host "[INFO] Strict mode: $effectiveStrict"

if ($Level -eq "L4") {
    Write-Host "[WARN] L4 requires Exception / Approval record before implementation." -ForegroundColor Yellow
}

if (-not $SkipSpec) {
    Write-Host "[INFO] Running Spec Gate"
    $specScript = Join-Path $scriptRoot "codex-spec-gate.ps1"
    if ($effectiveStrict) {
        & $specScript -SpecPath $SpecPath -Standard $Standard -Gate $Gate -Strict
    } else {
        & $specScript -SpecPath $SpecPath -Standard $Standard -Gate $Gate
    }
    $result = Update-ExitCode "Spec Gate"
    if ($result -ne 0) { $exitCode = $result }
}

if (-not $SkipChange) {
    Write-Host "[INFO] Running Change Gate"
    $changeScript = Join-Path $scriptRoot "codex-change-guard.ps1"
    if ($effectiveStrict) {
        & $changeScript -RepoPath $RepoPath -Strict
    } else {
        & $changeScript -RepoPath $RepoPath
    }
    $result = Update-ExitCode "Change Gate"
    if ($result -ne 0) { $exitCode = $result }
}

if ((-not $SkipContract) -and $effectiveContract) {
    Write-Host "[INFO] Running Contract Gate"
    $contractScript = Join-Path $scriptRoot "ai-contract-gate.ps1"
    if (Test-Path -LiteralPath $contractScript) {
        if ($effectiveStrict) {
            & $contractScript -RepoPath $RepoPath -Strict
        } else {
            & $contractScript -RepoPath $RepoPath
        }
        $result = Update-ExitCode "Contract Gate"
        if ($result -ne 0) { $exitCode = $result }
    } else {
        Write-Host "[WARN] Contract Gate script not found: $contractScript" -ForegroundColor Yellow
        if ($effectiveStrict) { $exitCode = 1 }
    }
} elseif (-not $SkipContract) {
    Write-Host "[INFO] Contract Gate skipped. Use -EnableContract or -Strict to run it."
}

if (-not $SkipTest) {
    Write-Host "[INFO] Running Test Gate"
    $testScript = Join-Path $scriptRoot "ai-test-gate.ps1"
    if ($effectiveStrict) {
        & $testScript -RepoPath $RepoPath -TestCommand $TestCommand -RunRecord $RunRecord -ConfigPath $ConfigPath -Strict
    } else {
        & $testScript -RepoPath $RepoPath -TestCommand $TestCommand -RunRecord $RunRecord -ConfigPath $ConfigPath
    }
    $result = Update-ExitCode "Test Gate"
    if ($result -ne 0) { $exitCode = $result }
}

if ($exitCode -ne 0) {
    Write-Host "[FAIL] AI Guard failed." -ForegroundColor Red
    exit $exitCode
}

Write-Host "[INFO] AI Guard completed."
exit 0
