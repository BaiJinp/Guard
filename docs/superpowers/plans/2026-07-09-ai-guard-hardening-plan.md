# AI Guard Hardening Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Tran AI Guard installable, testable, configurable, and strong enough to enforce daily AI Coding discipline for development teams.

**Architecture:** Keep the existing PowerShell script architecture. `scripts/tran-guard-check.ps1` remains the single hard-gate entrypoint, and all CI, hook, slash-command, and manual flows must call it or one of its child gates. Add missing packaging files, strengthen gate behavior, and add fixture-based regression tests without changing unrelated project structure.

**Tech Stack:** PowerShell 5+/PowerShell Core compatible scripts, Markdown docs, YAML config, Git CLI, local fixture repositories.

---

## File Structure

Create:

- `install.ps1`  
  Thin root wrapper that calls `scripts/install-ai-guard.ps1` so README and package users can run the documented command.

- `docs/codex-product-input-checklist.md`  
  Product Input Gate checklist used by AGENTS and package builder.

- `docs/codex-spec-gate-checklist.md`  
  Spec Gate checklist used by AGENTS and package builder.

- `docs/codex-review-checklist.md`  
  Review checklist focused on AI Coding risks.

- `docs/codex-task-input-template.md`  
  Developer task input template.

- `docs/codex-change-summary-template.md`  
  Delivery summary template.

- `docs/ai-coding-quality-playbook.md`  
  Short playbook that links existing AI Guard flow, risk levels, and the developer handbook.

- `tests/ai-guard-fixtures/README.md`  
  Explains how fixture tests are generated and verified.

- `tests/run-ai-guard-smoke-tests.ps1`  
  Creates temporary Git fixture repos and runs gate regression scenarios.

Modify:

- `scripts/build-ai-guard-zip.ps1`  
  Keep required file list in sync with real package files and fail clearly.

- `scripts/install-ai-guard.ps1`  
  Ensure all copied files exist and include the new developer handbook when useful.

- `scripts/tran-guard-check.ps1`  
  Read gate settings from `.ai-guard/config.yml`, pass threshold values to child gates, support configured Contract Gate behavior, and include new context/delivery gates.

- `scripts/codex-spec-gate.ps1`  
  Add Chinese keywords and stronger L2 blocking for required Product Input / Spec fields.

- `scripts/codex-change-guard.ps1`  
  Accept config-derived thresholds from unified entrypoint and keep behavior consistent with risk evaluation.

- `scripts/ai-contract-gate.ps1`  
  Keep current API-like detection, but allow unified entrypoint to run it based on config, not only strict mode.

- `scripts/ai-test-gate.ps1`  
  Keep existing behavior; ensure L2/L3 required-test policy can be controlled from config.

- `.ai-guard/config.yml`  
  Add explicit gate policy knobs for L2/L3/L4 and new context/delivery gates.

- `.ai-guard/templates/prompts/tran-run.md`  
  Mention new context/delivery gates in the hard-gate flow.

- `.ai-guard/TEAM_USAGE_GUIDE.md` and `.ai-guard/README.md`  
  Update after behavior changes.

Do not modify:

- Application code under `ipm-ui/`.
- Existing run records under `.ai-guard/runs/`.
- Git history or commits.

---

### Task 1: Fix Package And Install Entry Points

**Files:**
- Create: `install.ps1`
- Modify: `scripts/build-ai-guard-zip.ps1`
- Modify: `scripts/install-ai-guard.ps1`
- Create: missing docs listed in File Structure

- [ ] **Step 1: Create the root install wrapper**

Create `install.ps1` with this behavior:

```powershell
param(
    [string]$TargetPath = ".",
    [string[]]$Tools = @("codex"),
    [ValidateSet("generic", "openspec")]
    [string]$Standard = "generic",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$script = Join-Path $PSScriptRoot "scripts\install-ai-guard.ps1"
if (-not (Test-Path -LiteralPath $script)) {
    throw "Missing installer script: $script"
}

& $script -TargetPath $TargetPath -Tools $Tools -Standard $Standard -Force:$Force
exit $LASTEXITCODE
```

- [ ] **Step 2: Add the required checklist/template docs**

Create the six missing docs under `docs/` with concise content:

- `codex-product-input-checklist.md`: background, change points, impact scope, expected result, constraints, acceptance criteria, test requirements, prototype consistency.
- `codex-spec-gate-checklist.md`: task breakdown, dependency order, architecture boundary, data flow, interface/data/permission/state/async impact, risk/rollback, test strategy.
- `codex-review-checklist.md`: diff scope, deleted logic, permissions, transaction, cache, async, DTO/API compatibility, test evidence.
- `codex-task-input-template.md`: the task input template from `docs/ai-coding-developer-handbook.md`.
- `codex-change-summary-template.md`: required final delivery format.
- `ai-coding-quality-playbook.md`: 1-2 pages linking AI Guard gates, risk levels, and developer handbook.

- [ ] **Step 3: Include developer handbook in installer/package**

Modify `scripts/install-ai-guard.ps1` to copy:

```text
docs/ai-coding-developer-handbook.md
```

Modify `scripts/build-ai-guard-zip.ps1` to package the same file.

- [ ] **Step 4: Run package validation**

Run:

```powershell
.\scripts\build-ai-guard-zip.ps1 -OutputPath .\dist\tran-ai-guard-test.zip -Force
```

Expected:

```text
[INFO] Created package: E:\WorkTree\guard\dist\tran-ai-guard-test.zip
```

- [ ] **Step 5: Run install validation into a temp directory**

Run:

```powershell
$target = Join-Path $env:TEMP "ai-guard-install-check"
if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
.\install.ps1 -TargetPath $target -Tools codex,ci-github -Force
Test-Path -LiteralPath (Join-Path $target "scripts\tran-guard-check.ps1")
Test-Path -LiteralPath (Join-Path $target "AGENTS.md")
Test-Path -LiteralPath (Join-Path $target ".github\workflows\ai-coding-guard.yml")
```

Expected: all three `Test-Path` outputs are `True`.

---

### Task 2: Strengthen Spec Gate For Chinese Documents And L2 Blocking

**Files:**
- Modify: `scripts/codex-spec-gate.ps1`
- Modify: `.ai-guard/config.yml`
- Test: `tests/run-ai-guard-smoke-tests.ps1`

- [ ] **Step 1: Add Chinese keyword coverage**

In `scripts/codex-spec-gate.ps1`, extend the Product Input Gate keyword arrays:

```text
requirement background: business goal, goal, background, why, problem, purpose, 业务目标, 需求背景, 背景, 问题, 目的
change points: change, change point, new, modify, delete, requirement, 改动点, 变更点, 新增, 修改, 删除, 需求
impact scope: impact, scope, affected, module, page, api, 影响范围, 范围, 模块, 页面, 接口
expected result: expected result, expect, result, outcome, 期望结果, 预期结果, 结果
constraints: constraint, limit, out of scope, non-goals, boundary, 限制条件, 约束, 边界, 不做
acceptance criteria: acceptance, acceptance criteria, done, 验收标准, 验收条件, 完成标准
test requirement: test, validation, verify, case, 测试要求, 测试, 验证, 用例
```

Extend Spec Gate keywords:

```text
task breakdown: task, tasks, todo, implementation steps, plan, 任务拆分, 任务, 步骤, 计划
architecture or design: design, architecture, solution, flow, dependency, 技术方案, 架构, 设计, 方案, 调用链, 依赖
interface or data boundary: api, interface, data, field, state, permission, 接口, 数据, 字段, 状态, 权限, 异步, 事务
risk control: risk, compatibility, rollback, gray, migration, 风险, 兼容, 回滚, 灰度, 迁移
test plan: test, validation, verify, case, 测试计划, 验证方案, 测试场景
```

- [ ] **Step 2: Add configurable blocking behavior**

Add config keys under `.ai-guard/config.yml`:

```yaml
specGate:
  blockOnMissingProductInputFromLevel: L2
  blockOnMissingSpecFromLevel: L2
```

Modify `tran-guard-check.ps1` to pass `-Strict` to `codex-spec-gate.ps1` when effective level is at or above the configured values.

- [ ] **Step 3: Verify Chinese docs pass**

Create fixture docs in the smoke test script with Chinese sections containing all required fields.

Run:

```powershell
.\scripts\codex-spec-gate.ps1 -SpecPath .\docs -Standard generic -Gate all -OutputJson
```

Expected:

```text
"status": "pass"
```

or warnings only for unrelated docs, but no false failure when a complete Chinese fixture is supplied.

---

### Task 3: Make Config The Source Of Truth For Gate Policy

**Files:**
- Modify: `.ai-guard/config.yml`
- Modify: `scripts/tran-guard-check.ps1`
- Modify: `scripts/codex-change-guard.ps1` only if parameter names need alignment

- [ ] **Step 1: Add explicit level policy**

Add to `.ai-guard/config.yml`:

```yaml
gatePolicy:
  L1:
    specStrict: false
    changeStrict: false
    contract: false
    testRequired: false
  L2:
    specStrict: true
    changeStrict: false
    contract: auto
    testRequired: false
  L3:
    specStrict: true
    changeStrict: true
    contract: true
    testRequired: true
  L4:
    specStrict: true
    changeStrict: true
    contract: true
    testRequired: true
```

Interpret `contract: auto` as:

```text
Run Contract Gate only when risk evidence contains API-like files.
```

- [ ] **Step 2: Pass Change Gate thresholds from config**

Modify `tran-guard-check.ps1` so the `codex-change-guard.ps1` call includes:

```powershell
MaxChangedFiles = <changeGate.maxChangedFiles>
MaxTopLevelModules = <changeGate.maxTopLevelModules>
MaxChangedLinesPerFile = <changeGate.maxChangedLinesPerFile>
```

Expected behavior: risk evaluation and change guard use the same thresholds.

- [ ] **Step 3: Run Contract Gate based on policy**

Modify `tran-guard-check.ps1` so Contract Gate is not hardcoded to strict-only. Use policy:

- `false`: skip with warning.
- `true`: run.
- `auto`: run when risk evidence has API-like files.

- [ ] **Step 4: Make test requirement policy explicit**

Modify `tran-guard-check.ps1` so `ai-test-gate.ps1` receives `-RequireTestCommand` when policy says `testRequired: true`, even if global `ci.requireTest` is false.

- [ ] **Step 5: Verify policy behavior**

Run:

```powershell
.\scripts\tran-guard-check.ps1 -RepoPath . -SpecPath .\docs -Level L2 -OutputJson
.\scripts\tran-guard-check.ps1 -RepoPath . -SpecPath .\docs -Level L3 -OutputJson
```

Expected in a valid Git fixture:

- L2 uses strict spec.
- L2 runs contract only for API-like files.
- L3 always runs strict change, contract, and required test gate.

---

### Task 4: Add Context Plan Gate And Delivery Gate

**Files:**
- Create: `scripts/ai-context-plan-gate.ps1`
- Create: `scripts/ai-delivery-gate.ps1`
- Modify: `scripts/tran-guard-check.ps1`
- Modify: `.ai-guard/config.yml`
- Modify: `.ai-guard/templates/prompts/tran-run.md`

- [ ] **Step 1: Add context plan gate config**

Add:

```yaml
contextPlanGate:
  enabled: true
  requiredFromLevel: L1
  acceptedFiles:
    - .ai-guard/context-plan.md
    - docs/context-plan.md

deliveryGate:
  enabled: true
  requiredFromLevel: L1
  acceptedFiles:
    - .ai-guard/delivery-summary.md
    - docs/change-summary.md
```

- [ ] **Step 2: Implement `ai-context-plan-gate.ps1`**

Inputs:

```powershell
param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$PlanPath = "",
    [switch]$Strict,
    [switch]$OutputJson
)
```

Required content checks:

- current logic: `当前逻辑` or `current logic`
- planned files: `计划修改文件` or `planned files`
- reason per file: `修改原因` or `reason`
- not modified scope: `不修改` or `out of scope`
- validation scenarios: `测试场景` or `validation`

Output schema must match other gates:

```json
{
  "schemaVersion": "1.0",
  "gate": "context-plan",
  "status": "pass|warn|fail",
  "blocking": true,
  "blockingReasons": [],
  "warnings": [],
  "evidence": {}
}
```

Strict mode fails on missing required fields. Non-strict mode warns.

- [ ] **Step 3: Implement `ai-delivery-gate.ps1`**

Inputs:

```powershell
param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$SummaryPath = "",
    [switch]$Strict,
    [switch]$OutputJson
)
```

Required content checks:

- 修改说明 / change summary
- 影响范围 / impact scope
- 测试结果 or 测试建议 / test result or test suggestion
- 未执行项 / not executed
- 风险点 / risks

Strict mode fails on missing required fields. Non-strict mode warns.

- [ ] **Step 4: Wire new gates into `tran-guard-check.ps1`**

Run order:

```text
risk -> spec -> context-plan -> change -> contract -> test -> delivery -> run-record
```

Initial runs should include context-plan. Pre-commit can skip context-plan only if configured.

- [ ] **Step 5: Update prompt docs**

Update `.ai-guard/templates/prompts/tran-run.md` to tell AI to create or update:

```text
.ai-guard/context-plan.md
.ai-guard/delivery-summary.md
```

before running the relevant gates.

---

### Task 5: Add Fixture-Based Smoke Tests

**Files:**
- Create: `tests/run-ai-guard-smoke-tests.ps1`
- Create: `tests/ai-guard-fixtures/README.md`

- [ ] **Step 1: Implement test runner structure**

`tests/run-ai-guard-smoke-tests.ps1` should:

1. Create a temp directory under `$env:TEMP`.
2. Initialize Git repos with `git init`.
3. Copy AI Guard into the fixture repo using `.\install.ps1`.
4. Create minimal docs and source files.
5. Run gate commands.
6. Fail if expected pass/fail does not match.
7. Delete temp directory unless `-KeepTemp` is passed.

Parameters:

```powershell
param(
    [switch]$KeepTemp
)
```

- [ ] **Step 2: Add scenarios**

Required scenarios:

- `package-build`: `build-ai-guard-zip.ps1` succeeds.
- `install-codex`: root wrapper installs scripts and AGENTS.
- `l1-small-change`: one source file change passes Change Gate.
- `l2-missing-spec`: missing docs fail when L2 strict spec is enabled.
- `l2-complete-chinese-spec`: complete Chinese docs pass Spec Gate.
- `l3-api-change-no-contract`: Controller/DTO change fails Contract Gate in L3.
- `l3-api-change-with-contract`: API-like change plus contract file change passes Contract Gate.
- `l3-no-test-command`: L3 fails when no test command can be selected.
- `context-plan-missing`: context plan gate fails in strict mode.
- `delivery-summary-missing`: delivery gate fails in strict mode.

- [ ] **Step 3: Run smoke tests**

Run:

```powershell
.\tests\run-ai-guard-smoke-tests.ps1
```

Expected:

```text
[PASS] package-build
[PASS] install-codex
[PASS] l1-small-change
[PASS] l2-missing-spec
[PASS] l2-complete-chinese-spec
[PASS] l3-api-change-no-contract
[PASS] l3-api-change-with-contract
[PASS] l3-no-test-command
[PASS] context-plan-missing
[PASS] delivery-summary-missing
All AI Guard smoke tests passed.
```

---

### Task 6: Integrate Coding Standards Into The Main Flow

**Files:**
- Modify: `AGENTS.md`
- Modify: `.ai-guard/templates/CLAUDE.md`
- Modify: `.ai-guard/templates/cursor-ai-coding-guard.mdc`
- Modify: `.ai-guard/templates/opencode-ai-coding-guard.md`
- Modify: `scripts/codex-change-guard.ps1`
- Modify: `.ai-guard/config.yml`

- [ ] **Step 1: Add standards config**

Add:

```yaml
codingStandards:
  enabled: true
  standardsPath: .ai-guard/coding-standards.md
  exemplarsPath: .ai-guard/code-exemplars.md
  requiredFromLevel: L2
  enforceMustRulesInStrict: true
```

- [ ] **Step 2: Require standards reading in agent templates**

Add to each tool entry:

```text
如果 `.ai-guard/coding-standards.md` 存在，编码前必须读取与本次改动相关的 MUST 规则；如果 `.ai-guard/code-exemplars.md` 存在，新增代码应参考同类型范例。
```

- [ ] **Step 3: Add lightweight Change Gate check**

In `codex-change-guard.ps1`, if coding standards are enabled and standards file exists:

- Warn if changed source files exist but no standards file was found when required.
- In strict mode, fail if standards are required but missing.
- Do not attempt semantic rule enforcement yet; only enforce presence and explicit reference.

- [ ] **Step 4: Add smoke test**

Add scenario:

```text
l3-missing-coding-standards
```

Expected: strict change gate fails if source files changed and standards are required but missing.

---

### Task 7: Documentation Sync And Final Verification

**Files:**
- Modify: `README.md`
- Modify: `.ai-guard/README.md`
- Modify: `.ai-guard/TEAM_USAGE_GUIDE.md`
- Modify: `docs/ai-coding-developer-handbook.md` only if new context/delivery files need to be mentioned

- [ ] **Step 1: Update README quick start**

README must show commands that now work:

```powershell
.\scripts\build-ai-guard-zip.ps1 -Force
.\install.ps1 -TargetPath E:\your-project -Tools codex
.\scripts\tran-guard-check.ps1 -RepoPath . -SpecPath .\docs -Standard auto
.\tests\run-ai-guard-smoke-tests.ps1
```

- [ ] **Step 2: Update team guide**

Add sections:

- Context Plan Gate: what file to create and what fields it checks.
- Delivery Gate: what file to create and what fields it checks.
- Config policy: how L2/L3/L4 differ.
- Smoke tests: when maintainers must run them.

- [ ] **Step 3: Final verification**

Run:

```powershell
$failed = @()
Get-ChildItem -LiteralPath .\scripts -Filter *.ps1 | ForEach-Object {
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count -gt 0) {
        $failed += [pscustomobject]@{ File = $_.Name; Errors = ($errors | ForEach-Object Message) -join '; ' }
    }
}
if ($failed.Count -gt 0) { $failed | Format-Table -AutoSize; exit 1 }
"All scripts parsed successfully."
```

Expected:

```text
All scripts parsed successfully.
```

Run:

```powershell
.\scripts\build-ai-guard-zip.ps1 -OutputPath .\dist\tran-ai-guard-test.zip -Force
.\tests\run-ai-guard-smoke-tests.ps1
```

Expected: both commands pass.

---

## Handoff Notes For Other Agents

- Do not commit Git changes.
- Do not modify `ipm-ui/`.
- Do not delete existing `.ai-guard/runs/` records.
- Keep changes minimal and scoped to the files listed in each task.
- Prefer extending existing PowerShell helpers over introducing new dependencies.
- Every script that emits JSON must keep the common fields: `schemaVersion`, `gate`, `status`, `blocking`, `blockingReasons`, `warnings`, `evidence`, `suggestedActions`.
- If a task discovers it needs to modify files outside its listed scope, stop and report the reason before proceeding.

## Self-Review

- Spec coverage: The plan covers packaging/install, Chinese and L2 Spec Gate behavior, config-driven policy, context/delivery gates, smoke tests, coding standards integration, and docs sync.
- Placeholder scan: No placeholder markers are left for implementers; each task has concrete files, commands, and expected behavior.
- Scope check: The plan does not touch product application code and keeps the plugin architecture centered on existing PowerShell gates.
