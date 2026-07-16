param(
    [switch]$KeepTemp
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$script:passed = 0
$script:failed = 0
$script:scenarioNames = @()

Write-Host "=== AI Guard Smoke Tests ===" -ForegroundColor Cyan
Write-Host "Project root: $projectRoot"
Write-Host ""

# ---------------------------------------------------------------------------
# Helper: create fixture docs with all Chinese keywords to pass spec gate
# ---------------------------------------------------------------------------
function New-FixtureDocs($Dir) {
    $docsDir = Join-Path $Dir "docs"
    New-Item -ItemType Directory -Path $docsDir -Force | Out-Null

    $reqContent = @"
# Requirement Specification

## Business Goal
business goal - core requirement for this change

## Change Points
change point - modify existing behavior

## Impact Scope
impact scope - affected modules and interfaces

## Expected Result
expected result - desired outcome after deployment

## Constraints
constraint - limits and boundaries of this change

## Acceptance Criteria
acceptance criteria - conditions for done

## Test Requirement
test requirement - validation and verification approach
"@

    $designContent = @"
# Technical Design

## Task Breakdown
task breakdown - implementation steps and plan

## Technical Solution
design architecture - technical approach and dependencies

## Interface Design
interface data boundary - field and permission changes

## Risk Assessment
risk compatibility rollback strategy

## Test Plan
test plan - validation scenarios and verification cases
"@

    [IO.File]::WriteAllText(
        (Join-Path $docsDir "requirement.md"),
        $reqContent,
        [Text.Encoding]::UTF8
    )
    [IO.File]::WriteAllText(
        (Join-Path $docsDir "design.md"),
        $designContent,
        [Text.Encoding]::UTF8
    )
}

# ---------------------------------------------------------------------------
# Helper: create a Java source file for testing
# ---------------------------------------------------------------------------
function New-FixtureJavaFile($Dir, [string]$RelativePath = "src/main/java/com/example/Hello.java") {
    $filePath = Join-Path $Dir $RelativePath
    $fileDir = Split-Path -Parent $filePath
    if (-not (Test-Path -LiteralPath $fileDir)) {
        New-Item -ItemType Directory -Path $fileDir -Force | Out-Null
    }
    [IO.File]::WriteAllText(
        $filePath,
        "package com.example;`npublic class Hello {`n    public String greet() { return `"hello`"; }`n}`n",
        [Text.Encoding]::UTF8
    )
    return $filePath
}

# ---------------------------------------------------------------------------
# Helper: create a minimal openapi.json contract file
# ---------------------------------------------------------------------------
function New-FixtureContractFile($Dir) {
    $filePath = Join-Path $Dir "openapi.json"
    [IO.File]::WriteAllText(
        $filePath,
        '{"openapi":"3.0.0","info":{"title":"Test API","version":"1.0.0"},"paths":{}}',
        [Text.Encoding]::UTF8
    )
    return $filePath
}

# ---------------------------------------------------------------------------
# Helper: create context and delivery docs required by strict L3 gates
# ---------------------------------------------------------------------------
function New-FixtureContextAndDelivery($Dir) {
    $guardDir = Join-Path $Dir ".ai-guard"
    if (-not (Test-Path -LiteralPath $guardDir)) {
        New-Item -ItemType Directory -Path $guardDir -Force | Out-Null
    }

    $contextContent = @"
# Context Plan

## 当前逻辑
当前逻辑说明。

## 计划修改文件
计划修改文件包括测试用例中的 Java 和契约文件。

## 修改原因
修改原因是验证 gate 行为。

## 不修改范围
不修改其他模块。

## 测试场景
测试场景由 smoke test 覆盖。
"@

    $deliveryContent = @"
# Delivery Summary

修改说明：
- 验证 smoke test 场景。

影响范围：
- 仅影响 fixture 仓库。

测试结果：
- 由 smoke test 自动验证。

未执行项：
- 无。

风险点：
- 无生产风险。
"@

    [IO.File]::WriteAllText(
        (Join-Path $guardDir "context-plan.md"),
        $contextContent,
        [Text.Encoding]::UTF8
    )
    [IO.File]::WriteAllText(
        (Join-Path $guardDir "delivery-summary.md"),
        $deliveryContent,
        [Text.Encoding]::UTF8
    )

    [IO.File]::WriteAllText(
        (Join-Path $guardDir "coding-standards.md"),
        "# Coding Standards`n`n- Keep changes minimal and scoped.`n",
        [Text.Encoding]::UTF8
    )
}

# ---------------------------------------------------------------------------
# Helper: create an approved exception record for L4 / bypass scenarios
# ---------------------------------------------------------------------------
function New-FixtureApprovedException($Dir) {
    $exceptionDir = Join-Path $Dir ".ai-guard\exceptions"
    if (-not (Test-Path -LiteralPath $exceptionDir)) {
        New-Item -ItemType Directory -Path $exceptionDir -Force | Out-Null
    }

    $content = @"
# AI Guard Exception

## Basic Info

- Date: 2026-07-10
- Task: smoke test L4 exception
- Gate: L4
- Operator: smoke-test
- Approver: tech-lead

## Exception Reason

- Why this gate is bypassed: validate exception gate approval flow.

## Risk

- Risk description: no production risk, fixture only.
- Affected modules: fixture
- Affected users/data: none

## Compensation

- Follow-up actions: remove fixture after test.
- Owner: smoke-test
- Deadline: 2099-12-31

## Approval

- Approved by: tech-lead
- Approval method: test approval

## Status

- Status: approved
- Compensated date:
- Compensated evidence:
"@

    [IO.File]::WriteAllText(
        (Join-Path $exceptionDir "approved-exception.md"),
        $content,
        [Text.Encoding]::UTF8
    )
}

# ---------------------------------------------------------------------------
# Helper: create an incomplete approved exception without compensation action
# ---------------------------------------------------------------------------
function New-FixtureExceptionMissingCompensation($Dir) {
    New-FixtureApprovedException $Dir
    $exceptionPath = Join-Path $Dir ".ai-guard\exceptions\approved-exception.md"
    $content = [IO.File]::ReadAllText($exceptionPath, [Text.Encoding]::UTF8)
    $content = $content.Replace("- Follow-up actions: remove fixture after test.", "- Follow-up actions:")
    [IO.File]::WriteAllText($exceptionPath, $content, [Text.Encoding]::UTF8)
}

# ---------------------------------------------------------------------------
# Run-Fixture: creates a temp fixture dir, optional git init + install,
# runs setup, stages changes, runs test in a subprocess, checks exit code.
# ---------------------------------------------------------------------------
function Run-Fixture {
    param(
        [string]$Name,
        [scriptblock]$Setup,
        [scriptblock]$Test,
        [int]$ExpectedExit,
        [switch]$SkipGit,
        [switch]$SkipInstall
    )

    $script:scenarioNames += $Name
    $fixtureDir = Join-Path $env:TEMP "ai-guard-test-$Name-$(Get-Random)"
    New-Item -ItemType Directory -Path $fixtureDir -Force | Out-Null

    try {
        if (-not $SkipGit) {
            Push-Location $fixtureDir
            git init -q
            git config user.email "test@test.com"
            git config user.name "Test"
            git config core.autocrlf false
            git config core.safecrlf false
            Pop-Location
        }

        if (-not $SkipInstall) {
            & "$projectRoot\install.ps1" -TargetPath $fixtureDir -Tools codex -Force 2>&1 | Out-Null
        }

        if ($Setup) { & $Setup $fixtureDir }

        if (-not $SkipGit) {
            Push-Location $fixtureDir
            git diff --cached --quiet
            $hasStagedChangesFromSetup = ($LASTEXITCODE -ne 0)
            if (-not $hasStagedChangesFromSetup) {
                git add -A
                git commit -q -m "initial" --allow-empty
            }
            Pop-Location
        }

        # Run test command in a subprocess to isolate exit codes.
        # Writing to a temp .ps1 and using -Command "& '<path>'" avoids
        # all quoting issues and ensures exit codes propagate correctly.
        $tmpFile = Join-Path $env:TEMP "ai-guard-test-$(Get-Random).ps1"
        $body = $Test.ToString()
        [IO.File]::WriteAllText(
            $tmpFile,
            "`$ErrorActionPreference = 'Stop'`r`n$body`r`n",
            [Text.Encoding]::UTF8
        )

        $escapedFixtureDir = $fixtureDir.Replace("'", "''")
        $escapedTmpFile = $tmpFile.Replace("'", "''")
        $command = "Set-Location -LiteralPath '$escapedFixtureDir'; & '$escapedTmpFile'"
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $output = powershell.exe -NoProfile -Command $command 2>&1
            $actualExit = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        if ($null -eq $actualExit) { $actualExit = -1 }

        Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue

        if ($actualExit -eq $ExpectedExit) {
            Write-Host "[PASS] $Name" -ForegroundColor Green
            $script:passed++
        } else {
            Write-Host "[FAIL] $Name (expected exit $ExpectedExit, got $actualExit)" -ForegroundColor Red
            if ($output) {
                $outputLines = ($output | Out-String).Trim() -split "`n"
                foreach ($line in ($outputLines | Select-Object -Last 5)) {
                    Write-Host "       $line" -ForegroundColor DarkGray
                }
            }
            $script:failed++
        }
    }
    finally {
        if (-not $KeepTemp -and (Test-Path -LiteralPath $fixtureDir)) {
            Remove-Item -LiteralPath $fixtureDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# ===========================================================================
# Scenario 1: package-build
# Build the distribution zip from the project root.
# ===========================================================================
Write-Host "--- Scenario: package-build ---" -ForegroundColor DarkCyan
$script:scenarioNames += "package-build"
$testDir = Join-Path $env:TEMP "ai-guard-test-package-build-$(Get-Random)"
New-Item -ItemType Directory -Path $testDir -Force | Out-Null

try {
    $zipPath = Join-Path $testDir "test.zip"
    try {
        & "$projectRoot\scripts\build-ai-guard-zip.ps1" -OutputPath $zipPath -Force 2>&1 | Out-Null
        $actualExit = 0
    } catch {
        $actualExit = 1
    }

    if ($actualExit -eq 0 -and (Test-Path -LiteralPath $zipPath)) {
        Write-Host "[PASS] package-build" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "[FAIL] package-build (expected exit 0, got $actualExit, zip exists: $(Test-Path -LiteralPath $zipPath))" -ForegroundColor Red
        $script:failed++
    }
}
finally {
    Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ===========================================================================
# Scenario 2: install-codex
# Install AI Guard into a fresh directory and verify key files exist.
# ===========================================================================
Write-Host "--- Scenario: install-codex ---" -ForegroundColor DarkCyan
$script:scenarioNames += "install-codex"
$installTarget = Join-Path $env:TEMP "ai-guard-test-install-codex-$(Get-Random)"
New-Item -ItemType Directory -Path $installTarget -Force | Out-Null

try {
    try {
        & "$projectRoot\install.ps1" -TargetPath $installTarget -Tools codex -Force 2>&1 | Out-Null
        $actualExit = 0
    } catch {
        $actualExit = 1
    }

    $agentsExists = Test-Path -LiteralPath (Join-Path $installTarget "AGENTS.md")
    $scriptExists = Test-Path -LiteralPath (Join-Path $installTarget "scripts\tran-guard-check.ps1")
    $doctorExists = Test-Path -LiteralPath (Join-Path $installTarget "scripts\ai-guard-doctor.ps1")
    $configValidateExists = Test-Path -LiteralPath (Join-Path $installTarget "scripts\ai-guard-config-validate.ps1")
    $exceptionGateExists = Test-Path -LiteralPath (Join-Path $installTarget "scripts\ai-exception-gate.ps1")
    $doctorPromptExists = Test-Path -LiteralPath (Join-Path $installTarget ".codex\prompts\tran-doctor.md")

    if ($actualExit -eq 0 -and $agentsExists -and $scriptExists -and $doctorExists -and $configValidateExists -and $exceptionGateExists -and $doctorPromptExists) {
        Write-Host "[PASS] install-codex" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "[FAIL] install-codex (exit=$actualExit, AGENTS.md=$agentsExists, tran-guard-check.ps1=$scriptExists, doctor=$doctorExists, config-validate=$configValidateExists, exception-gate=$exceptionGateExists, doctor-prompt=$doctorPromptExists)" -ForegroundColor Red
        $script:failed++
    }
}
finally {
    Remove-Item -LiteralPath $installTarget -Recurse -Force -ErrorAction SilentlyContinue
}

# ===========================================================================
# Scenario 3: install-opencode
# Install AI Guard into a fresh directory and verify official OpenCode files exist.
# ===========================================================================
Write-Host "--- Scenario: install-opencode ---" -ForegroundColor DarkCyan
$script:scenarioNames += "install-opencode"
$installTarget = Join-Path $env:TEMP "ai-guard-test-install-opencode-$(Get-Random)"
New-Item -ItemType Directory -Path $installTarget -Force | Out-Null

try {
    try {
        & "$projectRoot\install.ps1" -TargetPath $installTarget -Tools opencode -Force 2>&1 | Out-Null
        $actualExit = 0
    } catch {
        $actualExit = 1
    }

    $agentsExists = Test-Path -LiteralPath (Join-Path $installTarget "AGENTS.md")
    $opencodeConfigExists = Test-Path -LiteralPath (Join-Path $installTarget "opencode.jsonc")
    $opencodeInstructionsExists = Test-Path -LiteralPath (Join-Path $installTarget ".ai-guard\opencode\AI_CODING_GUARD.md")
    $doctorCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-doctor.md")
    $runCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-run.md")
    $initCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-init.md")
    $docCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-doc.md")
    $specCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-spec.md")
    $changeCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-change.md")
    $selectCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-select.md")
    $testCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-test.md")
    $contractCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-contract.md")
    $submitCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-submit.md")
    $evolveCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-evolve.md")
    $metricsCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-metrics.md")
    $installCommandExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\commands\tran-install.md")
    $legacyRuleExists = Test-Path -LiteralPath (Join-Path $installTarget ".opencode\AI_CODING_GUARD.md")
    $allCommands = $initCommandExists -and $docCommandExists -and $specCommandExists -and $changeCommandExists -and $selectCommandExists -and $testCommandExists -and $contractCommandExists -and $submitCommandExists -and $evolveCommandExists -and $metricsCommandExists -and $installCommandExists

    if ($actualExit -eq 0 -and $agentsExists -and $opencodeConfigExists -and $opencodeInstructionsExists -and $doctorCommandExists -and $runCommandExists -and $allCommands -and -not $legacyRuleExists) {
        Write-Host "[PASS] install-opencode" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "[FAIL] install-opencode (exit=$actualExit, AGENTS.md=$agentsExists, opencode.jsonc=$opencodeConfigExists, instructions=$opencodeInstructionsExists, all-13-commands=$allCommands, legacy-rule=$legacyRuleExists)" -ForegroundColor Red
        $script:failed++
    }
}
finally {
    Remove-Item -LiteralPath $installTarget -Recurse -Force -ErrorAction SilentlyContinue
}

# ===========================================================================
# Scenario 4: config-validate-default
# Default package config is structurally valid and safe to install.
# ===========================================================================
Write-Host "--- Scenario: config-validate-default ---" -ForegroundColor DarkCyan
$script:scenarioNames += "config-validate-default"
try {
    & "$projectRoot\scripts\ai-guard-config-validate.ps1" -ProjectPath $projectRoot -OutputJson *> $null
    $actualExit = $LASTEXITCODE
} catch {
    $actualExit = 1
}

if ($actualExit -eq 0) {
    Write-Host "[PASS] config-validate-default" -ForegroundColor Green
    $script:passed++
} else {
    Write-Host "[FAIL] config-validate-default (expected exit 0, got $actualExit)" -ForegroundColor Red
    $script:failed++
}

# ===========================================================================
# Scenario 4: config-validate-duplicate-section
# Duplicate top-level config sections are ambiguous and must be blocked.
# ===========================================================================
Write-Host "--- Scenario: config-validate-duplicate-section ---" -ForegroundColor DarkCyan
Run-Fixture -Name "config-validate-duplicate-section" -Setup {
    param($fixtureDir)
    Add-Content -LiteralPath (Join-Path $fixtureDir ".ai-guard\config.yml") -Value @"

testMatrix:
  enabled: true
  rules: []
"@
} -Test {
    & ".\scripts\ai-guard-config-validate.ps1" -ProjectPath . -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 5: config-validate-test-matrix-command
# testMatrix enabled with empty command must be blocked.
# ===========================================================================
Write-Host "--- Scenario: config-validate-test-matrix-command ---" -ForegroundColor DarkCyan
Run-Fixture -Name "config-validate-test-matrix-command" -Setup {
    param($fixtureDir)
    $configPath = Join-Path $fixtureDir ".ai-guard\config.yml"
    $configContent = Get-Content -LiteralPath $configPath -Raw
    $configContent = $configContent -replace "testMatrix:\s+enabled: false", "testMatrix:`n  enabled: true`n  rules:`n    - name: backend-java`n      whenChanged:`n        - `"**/src/main/java/**/*.java`"`n      command: `"`""
    Set-Content -LiteralPath $configPath -Value $configContent -Encoding UTF8
} -Test {
    & ".\scripts\ai-guard-config-validate.ps1" -ProjectPath . -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 6: change-guard-strict-non-git
# Strict Change Gate must fail when Git evidence cannot be collected.
# ===========================================================================
Write-Host "--- Scenario: change-guard-strict-non-git ---" -ForegroundColor DarkCyan
Run-Fixture -Name "change-guard-strict-non-git" -SkipGit -Setup {
    # Install into a non-Git directory only.
} -Test {
    & ".\scripts\codex-change-guard.ps1" -RepoPath . -Strict -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 6: doctor-non-git-evidence
# Doctor reports structured Git availability evidence for rollout readiness.
# ===========================================================================
Write-Host "--- Scenario: doctor-non-git-evidence ---" -ForegroundColor DarkCyan
Run-Fixture -Name "doctor-non-git-evidence" -SkipGit -Setup {
    # Install into a non-Git directory only.
} -Test {
    $jsonText = & ".\scripts\ai-guard-doctor.ps1" -ProjectPath . -OutputJson
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    $warnings = @($result.warnings)
    if ($result.evidence.gitAvailable -eq $false -and ($warnings -match "Strict|CI|Git").Count -gt 0) { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Scenario 7: doctor-fresh-install
# Doctor gives a successful JSON diagnosis for a freshly installed fixture.
# ===========================================================================
Write-Host "--- Scenario: doctor-fresh-install ---" -ForegroundColor DarkCyan
Run-Fixture -Name "doctor-fresh-install" -Setup {
    # Fresh install only. Doctor should report warnings, not fail.
} -Test {
    & ".\scripts\ai-guard-doctor.ps1" -ProjectPath . -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Scenario 8: metrics-run-record-summary
# Metrics summarize run records into rollout governance signals.
# ===========================================================================
Write-Host "--- Scenario: metrics-run-record-summary ---" -ForegroundColor DarkCyan
Run-Fixture -Name "metrics-run-record-summary" -Setup {
    param($Dir)
    $runsDir = Join-Path $Dir ".ai-guard\runs"
    $runOne = Join-Path $runsDir "20260101-010101"
    $runTwo = Join-Path $runsDir "20260102-020202"
    New-Item -ItemType Directory -Path $runOne -Force | Out-Null
    New-Item -ItemType Directory -Path $runTwo -Force | Out-Null

    [IO.File]::WriteAllText(
        (Join-Path $runOne "run-record.json"),
        '{"status":"fail","effectiveLevel":"L3","trigger":"ci","blockingReasons":["Missing spec"],"warnings":["No tests"],"gates":[{"gate":"spec","status":"fail","blocking":true},{"gate":"test","status":"pass","blocking":false}]}',
        [Text.Encoding]::UTF8
    )
    [IO.File]::WriteAllText(
        (Join-Path $runTwo "run-record.json"),
        '{"status":"pass","effectiveLevel":"L2","trigger":"manual","blockingReasons":[],"warnings":[],"gates":[{"gate":"spec","status":"pass","blocking":false}]}',
        [Text.Encoding]::UTF8
    )
} -Test {
    $jsonText = & ".\scripts\ai-guard-metrics.ps1" -ProjectPath . -OutputJson
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    $blocking = $result.evidence.blockingReasonCounts.PSObject.Properties["Missing spec"].Value
    if ($result.evidence.totalRuns -eq 2 `
        -and $result.evidence.statusCounts.fail -eq 1 `
        -and $result.evidence.statusCounts.pass -eq 1 `
        -and $result.evidence.levelCounts.L3 -eq 1 `
        -and $result.evidence.gateBlockingCounts.spec -eq 1 `
        -and $blocking -eq 1) {
        exit 0
    }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Scenario 5: l1-small-change
# L1 with a small staged change to one Java file.
# Spec gate is skipped at L1; change gate is non-strict; should pass.
# ===========================================================================
Write-Host "--- Scenario: l1-small-change ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l1-small-change" -Setup {
    param($fixtureDir)
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add java file"
    # Stage a small change (add a comment)
    $javaPath = Join-Path $fixtureDir "src\main\java\com\example\Hello.java"
    Add-Content -LiteralPath $javaPath -Value "`n// minor comment added for testing"
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L1 -RepoPath . -SpecPath ".\docs" -Staged -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Scenario 6: test-matrix-module-command
# Project-specific test matrix overrides generic language rules.
# ===========================================================================
Write-Host "--- Scenario: test-matrix-module-command ---" -ForegroundColor DarkCyan
Run-Fixture -Name "test-matrix-module-command" -Setup {
    param($fixtureDir)
    $configPath = Join-Path $fixtureDir ".ai-guard\config.yml"
    $configText = [IO.File]::ReadAllText($configPath, [Text.Encoding]::UTF8)
    $enabledMatrix = "testMatrix:`r`n  enabled: true`r`n  rules:`r`n    - name: order-service`r`n      whenChanged:`r`n        - services/order/**`r`n      command: `"Write-Host order-tests`""
    $defaultMatrixPattern = "testMatrix:\r?\n  enabled: false\r?\n  rules: \[\]"
    if ($configText -notmatch $defaultMatrixPattern) {
        throw "Default testMatrix block not found in fixture config."
    }
    [IO.File]::WriteAllText($configPath, ([regex]::Replace($configText, $defaultMatrixPattern, $enabledMatrix, 1)), [Text.Encoding]::UTF8)
    New-FixtureJavaFile $fixtureDir "services/order/src/main/java/com/example/OrderService.java" | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add order service"
    Add-Content -LiteralPath (Join-Path $fixtureDir "services/order/src/main/java/com/example/OrderService.java") -Value "`n// order change"
    git add -A
    Pop-Location
} -Test {
    $jsonText = & ".\scripts\ai-test-select.ps1" -RepoPath . -ConfigPath ".\.ai-guard\config.yml" -Staged -OutputJson
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    $commands = @($result.evidence.selectedCommands)
    if ($commands -contains "Write-Host order-tests" -and $commands -notcontains "mvn test") { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Scenario 7: coding-standards-missing-must-evidence
# Strict Change Gate blocks when delivery summary misses MUST rule evidence.
# ===========================================================================
Write-Host "--- Scenario: coding-standards-missing-must-evidence ---" -ForegroundColor DarkCyan
Run-Fixture -Name "coding-standards-missing-must-evidence" -Setup {
    param($fixtureDir)
    New-FixtureContextAndDelivery $fixtureDir
    [IO.File]::WriteAllText(
        (Join-Path $fixtureDir ".ai-guard\coding-standards.md"),
        @"
# Coding Standards

### R001: Keep service boundaries
- **Scope**: source code
- **Rule**: Service code must stay inside its module boundary.
- **Level**: MUST

### R002: Keep controller thin
- **Scope**: Controller files
- **Rule**: Controller code must delegate business logic to services.
- **Level**: MUST
"@,
        [Text.Encoding]::UTF8
    )
    [IO.File]::WriteAllText(
        (Join-Path $fixtureDir ".ai-guard\delivery-summary.md"),
        @"
# Delivery Summary

修改说明：
- 验证 coding standards evidence。

影响范围：
- fixture。

测试结果：
- 由 smoke test 验证。

未执行项：
- 无。

风险点：
- 无。

编码规范遵守情况：
- 已阅读规范，但未逐条列出规则编号。
"@,
        [Text.Encoding]::UTF8
    )
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add java and standards"
    Add-Content -LiteralPath (Join-Path $fixtureDir "src\main\java\com\example\Hello.java") -Value "`n// standards evidence test"
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\codex-change-guard.ps1" -RepoPath . -Staged -Strict -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 4: l2-missing-spec
# L2 with no docs directory. Spec gate blocks in strict mode.
# ===========================================================================
Write-Host "--- Scenario: l2-missing-spec ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l2-missing-spec" -Setup {
    # No docs directory created - spec gate will find SpecPath missing
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L2 -RepoPath . -SpecPath ".\missing-docs" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 5: l2-complete-chinese-spec
# L2 with complete Chinese spec docs. Both product input and spec gates pass.
# ===========================================================================
Write-Host "--- Scenario: l2-complete-chinese-spec ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l2-complete-chinese-spec" -Setup {
    param($fixtureDir)
    $docsDir = Join-Path $fixtureDir "docs"
    New-Item -ItemType Directory -Path $docsDir -Force | Out-Null

    # Product input doc with all required Chinese keywords
    $reqContent = @"
# 需求文档

## 业务目标
本需求的业务目标是优化系统性能。

## 改动点
改动点包括修改缓存策略和更新数据库索引。

## 影响范围
影响范围涉及后端服务模块和API接口。

## 期望结果
期望结果是响应时间降低50%。

## 限制条件
限制条件：不修改前端代码，不做数据库迁移。

## 验收标准
验收标准：所有性能测试通过，响应时间达标。

## 测试要求
测试要求：运行完整性能测试套件，验证并发场景。
"@

    # Design doc with all required Chinese spec keywords
    $designContent = @"
# 技术设计

## 任务拆分
任务拆分为三个阶段：分析、实现、验证。

## 技术方案
技术方案采用Redis缓存层，架构设计参考现有方案。

## 接口设计
接口变更：新增缓存控制API，数据字段无变化。

## 风险评估
风险评估：兼容现有接口，支持灰度发布，可回滚。

## 测试计划
测试计划：单元测试 + 集成测试 + 性能测试，覆盖主要测试场景。
"@

    [IO.File]::WriteAllText(
        (Join-Path $docsDir "requirement.md"),
        $reqContent,
        [Text.Encoding]::UTF8
    )
    [IO.File]::WriteAllText(
        (Join-Path $docsDir "design.md"),
        $designContent,
        [Text.Encoding]::UTF8
    )
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L2 -RepoPath . -SpecPath ".\docs" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Scenario 6: l3-api-change-no-contract
# L3 with staged Controller.java change but no contract file update.
# Contract gate blocks in strict mode.
# ===========================================================================
Write-Host "--- Scenario: l3-api-change-no-contract ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l3-api-change-no-contract" -Setup {
    param($fixtureDir)
    # Create docs so spec gate passes at L3 strict
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    # Create and commit initial Java controller file
    $controllerPath = Join-Path $fixtureDir "src\main\java\com\example\TestController.java"
    $controllerDir = Split-Path -Parent $controllerPath
    New-Item -ItemType Directory -Path $controllerDir -Force | Out-Null
    [IO.File]::WriteAllText(
        $controllerPath,
        "package com.example;`npublic class TestController {`n    public String get() { return `"ok`"; }`n}`n",
        [Text.Encoding]::UTF8
    )
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add controller and docs"
    # Stage a change to the Controller (API-like file)
    Add-Content -LiteralPath $controllerPath -Value "`n    // new endpoint method"
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -Staged -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 7: l3-api-change-with-contract
# L3 with staged Controller.java AND openapi.json changes.
# Contract gate passes because contract file is also updated.
# ===========================================================================
Write-Host "--- Scenario: l3-api-change-with-contract ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l3-api-change-with-contract" -Setup {
    param($fixtureDir)
    # Create docs so spec gate passes at L3 strict
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    # Create controller and contract file
    $controllerPath = Join-Path $fixtureDir "src\main\java\com\example\TestController.java"
    $controllerDir = Split-Path -Parent $controllerPath
    New-Item -ItemType Directory -Path $controllerDir -Force | Out-Null
    [IO.File]::WriteAllText(
        $controllerPath,
        "package com.example;`npublic class TestController {`n    public String get() { return `"ok`"; }`n}`n",
        [Text.Encoding]::UTF8
    )
    $contractPath = Join-Path $fixtureDir "src\main\resources\openapi.json"
    $contractDir = Split-Path -Parent $contractPath
    New-Item -ItemType Directory -Path $contractDir -Force | Out-Null
    [IO.File]::WriteAllText(
        $contractPath,
        '{"openapi":"3.0.0","info":{"title":"Test API","version":"1.0.0"},"paths":{"/test":{"get":{"summary":"test"}}}}',
        [Text.Encoding]::UTF8
    )
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add controller, contract, and docs"
    # Stage changes to both Controller AND contract file
    Add-Content -LiteralPath $controllerPath -Value "`n    // new endpoint method"
    [IO.File]::WriteAllText(
        $contractPath,
        '{"openapi":"3.0.0","info":{"title":"Test API","version":"1.1.0"},"paths":{"/test":{"get":{"summary":"test"}},"/new":{"get":{"summary":"new endpoint"}}}}',
        [Text.Encoding]::UTF8
    )
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -Staged -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Scenario 8: l3-openapi-removes-path
# Strict Contract Gate blocks OpenAPI path removals as breaking changes.
# ===========================================================================
Write-Host "--- Scenario: l3-openapi-removes-path ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l3-openapi-removes-path" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    $contractPath = Join-Path $fixtureDir "src\main\resources\openapi.json"
    $contractDir = Split-Path -Parent $contractPath
    New-Item -ItemType Directory -Path $contractDir -Force | Out-Null
    [IO.File]::WriteAllText(
        $contractPath,
        '{"openapi":"3.0.0","info":{"title":"Test API","version":"1.0.0"},"paths":{"/test":{"get":{"summary":"test"}},"/old":{"get":{"summary":"old"}}}}',
        [Text.Encoding]::UTF8
    )
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add contract"
    [IO.File]::WriteAllText(
        $contractPath,
        '{"openapi":"3.0.0","info":{"title":"Test API","version":"1.1.0"},"paths":{"/test":{"get":{"summary":"test"}}}}',
        [Text.Encoding]::UTF8
    )
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\ai-contract-gate.ps1" -RepoPath . -Staged -Strict -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 9: l3-openapi-adds-required-param
# Strict Contract Gate blocks adding required parameters as breaking changes.
# ===========================================================================
Write-Host "--- Scenario: l3-openapi-adds-required-param ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l3-openapi-adds-required-param" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    $contractPath = Join-Path $fixtureDir "src\main\resources\openapi.json"
    $contractDir = Split-Path -Parent $contractPath
    if (-not (Test-Path -LiteralPath $contractDir)) {
        New-Item -ItemType Directory -Path $contractDir -Force | Out-Null
    }
    $oldContract = @"
{
  "openapi": "3.0.0",
  "info": { "title": "Test API", "version": "1.0.0" },
  "paths": {
    "/users": {
      "get": {
        "parameters": [
          { "name": "id", "in": "query", "required": false, "schema": { "type": "string" } }
        ]
      }
    }
  }
}
"@
    $newContract = @"
{
  "openapi": "3.0.0",
  "info": { "title": "Test API", "version": "1.0.0" },
  "paths": {
    "/users": {
      "get": {
        "parameters": [
          { "name": "id", "in": "query", "required": false, "schema": { "type": "string" } },
          { "name": "tenantId", "in": "query", "required": true, "schema": { "type": "string" } }
        ]
      }
    }
  }
}
"@
    [IO.File]::WriteAllText($contractPath, $oldContract, [Text.Encoding]::UTF8)
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add old contract"
    [IO.File]::WriteAllText($contractPath, $newContract, [Text.Encoding]::UTF8)
    git add -A
    Pop-Location
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 8: l3-no-test-command
# L3 with testRequired: true (default config) but no test command resolvable.
# Test gate blocks because no test command can be found.
# ===========================================================================
Write-Host "--- Scenario: l3-no-test-command ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l3-no-test-command" -Setup {
    param($fixtureDir)
    # Create docs so spec gate passes at L3 strict
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    # Config already has gatePolicy.L3.testRequired: true from installed defaults
    # No ci.testCommand configured, no env var set, no test selection matches
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 9: context-plan-missing
# L3 strict mode with no .ai-guard/context-plan.md file.
# Context plan gate blocks because file is missing in strict mode.
# ===========================================================================
Write-Host "--- Scenario: context-plan-missing ---" -ForegroundColor DarkCyan
Run-Fixture -Name "context-plan-missing" -Setup {
    param($fixtureDir)
    # Create docs so spec gate passes at L3 strict
    New-FixtureDocs $fixtureDir
    # Do NOT create .ai-guard/context-plan.md or docs/context-plan.md
    # Context plan gate runs in strict mode at L3 (effectiveRank >= 3)
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 10: delivery-summary-missing
# L3 strict mode with no .ai-guard/delivery-summary.md file.
# Delivery gate blocks because file is missing in strict mode.
# ===========================================================================
Write-Host "--- Scenario: delivery-summary-missing ---" -ForegroundColor DarkCyan
Run-Fixture -Name "delivery-summary-missing" -Setup {
    param($fixtureDir)
    # Create docs so spec gate passes at L3 strict
    New-FixtureDocs $fixtureDir
    # Do NOT create .ai-guard/delivery-summary.md or docs/change-summary.md
    # Delivery gate runs in strict mode at L3 (effectiveRank >= 3)
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L3 -RepoPath . -SpecPath ".\docs" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 13: l4-missing-exception
# L4 strict mode requires an approved exception record.
# ===========================================================================
Write-Host "--- Scenario: l4-missing-exception ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l4-missing-exception" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L4 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 14: l4-approved-exception
# L4 strict mode passes when an approved exception record exists.
# ===========================================================================
Write-Host "--- Scenario: l4-approved-exception ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l4-approved-exception" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    New-FixtureApprovedException $fixtureDir
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L4 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Scenario 15: l4-exception-missing-compensation
# L4 strict mode blocks approved exceptions without follow-up actions.
# ===========================================================================
Write-Host "--- Scenario: l4-exception-missing-compensation ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l4-exception-missing-compensation" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    New-FixtureExceptionMissingCompensation $fixtureDir
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L4 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Scenario 16: l4-warn-mode-missing-exception
# Warn mode records L4 exception failure but does not block the process.
# ===========================================================================
Write-Host "--- Scenario: l4-warn-mode-missing-exception ---" -ForegroundColor DarkCyan
Run-Fixture -Name "l4-warn-mode-missing-exception" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
} -Test {
    & ".\scripts\tran-guard-check.ps1" -Level L4 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -EnforcementMode warn -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 0

# ===========================================================================
# Stage smoke tests
# ===========================================================================

# ===========================================================================
# Stage: stage-precode-skips-delivery
# preCode stage must not run delivery gate even when docs are complete.
# ===========================================================================
Write-Host "--- Scenario: stage-precode-skips-delivery ---" -ForegroundColor DarkCyan
Run-Fixture -Name "stage-precode-skips-delivery" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add docs and java"
    Pop-Location
} -Test {
    $jsonText = & ".\scripts\tran-guard-check.ps1" -Stage preCode -Level L2 -RepoPath . -SpecPath ".\docs" -OutputJson
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    $deliveryGates = @($result.gates | Where-Object { $_.gate -eq "delivery" -and $_.status -ne "pass" })
    if ($result.stage -eq "preCode" -and $deliveryGates.Count -eq 0) { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Stage: stage-postcode-skips-spec
# postCode stage must not run spec gate even when docs are incomplete.
# ===========================================================================
Write-Host "--- Scenario: stage-postcode-skips-spec ---" -ForegroundColor DarkCyan
Run-Fixture -Name "stage-postcode-skips-spec" -Setup {
    param($fixtureDir)
    New-FixtureContextAndDelivery $fixtureDir
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add java only"
    Pop-Location
} -Test {
    $jsonText = & ".\scripts\tran-guard-check.ps1" -Stage postCode -Level L2 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    $specBlocking = @($result.gates | Where-Object { $_.gate -eq "spec" -and $_.blocking -eq $true })
    if ($result.stage -eq "postCode" -and $specBlocking.Count -eq 0) { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Stage: stage-regate-only-risk-change
# reGate stage must only run risk and change gates.
# ===========================================================================
Write-Host "--- Scenario: stage-regate-only-risk-change ---" -ForegroundColor DarkCyan
Run-Fixture -Name "stage-regate-only-risk-change" -Setup {
    param($fixtureDir)
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "initial java"
    $javaPath = Join-Path $fixtureDir "src\main\java\com\example\Hello.java"
    Add-Content -LiteralPath $javaPath -Value "`n// minor change"
    git add -A
    Pop-Location
} -Test {
    $jsonText = & ".\scripts\tran-guard-check.ps1" -Stage reGate -RepoPath . -SpecPath ".\docs" -Staged -OutputJson
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    if ($result.stage -eq "reGate") { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Stage: legacy-no-stage-still-full
# Running without -Stage must resolve to full (backward compatible).
# ===========================================================================
Write-Host "--- Scenario: legacy-no-stage-still-full ---" -ForegroundColor DarkCyan
Run-Fixture -Name "legacy-no-stage-still-full" -Setup {
    param($fixtureDir)
    New-FixtureDocs $fixtureDir
    New-FixtureContextAndDelivery $fixtureDir
    New-FixtureJavaFile $fixtureDir | Out-Null
    Push-Location $fixtureDir
    git add -A
    git commit -q -m "add everything"
    Pop-Location
} -Test {
    $jsonText = & ".\scripts\tran-guard-check.ps1" -Level L2 -RepoPath . -SpecPath ".\docs" -TestCommand "Write-Host ok" -OutputJson
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $result = (($jsonText | Out-String).Trim() | ConvertFrom-Json)
    if ($result.stage -eq "full") { exit 0 }
    exit 1
} -ExpectedExit 0

# ===========================================================================
# Stage: config-invalid-stage-policy
# Invalid stagePolicy gate name must be blocked by config validation.
# ===========================================================================
Write-Host "--- Scenario: config-invalid-stage-policy ---" -ForegroundColor DarkCyan
Run-Fixture -Name "config-invalid-stage-policy" -Setup {
    param($fixtureDir)
    $configPath = Join-Path $fixtureDir ".ai-guard\config.yml"
    $configContent = Get-Content -LiteralPath $configPath -Raw
    $configContent = $configContent -replace "      - risk\s*\n\s+- change", "      - risk`n      - unknownGate"
    Set-Content -LiteralPath $configPath -Value $configContent -Encoding UTF8
} -Test {
    & ".\scripts\ai-guard-config-validate.ps1" -ProjectPath . -OutputJson *> $null
    exit $LASTEXITCODE
} -ExpectedExit 1

# ===========================================================================
# Summary
# ===========================================================================
Write-Host ""
Write-Host "=== Results: $($script:passed) passed, $($script:failed) failed out of $($script:passed + $script:failed) ===" -ForegroundColor Cyan
if ($script:failed -gt 0) {
    Write-Host "$($script:failed) scenario(s) failed." -ForegroundColor Red
    exit 1
}
Write-Host "All AI Guard smoke tests passed." -ForegroundColor Green
exit 0



