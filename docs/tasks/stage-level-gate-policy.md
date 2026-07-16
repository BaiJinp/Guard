# Stage + Level Gate Policy Implementation Plan

> For agentic workers: implement task-by-task. Do not commit Git changes. Do not modify unrelated product modules. If a task needs files outside its allowed scope, stop and report before changing them.

**Change ID:** stage-level-gate-policy

**Goal:** Upgrade Tran AI Guard from level-only gate selection to explicit Stage + Level gate selection, so each demand/change runs the right gates at the right lifecycle stage without losing backward compatibility.

**Risk Level:** L3. Reason: this changes the core AI Guard workflow entrypoint, configuration validation, templates, and smoke tests. It does not touch product application modules.

**Architecture:** Keep `scripts/tran-guard-check.ps1` as the single hard-gate entrypoint. Add an optional `-Stage` parameter and `stagePolicy` configuration. Stage decides which gates are eligible to run; Level/effectiveLevel/gatePolicy still decides strictness, contract behavior, test requirement, and risk escalation.

**Do Not Do:** Do not replace existing L0-L4 risk model. Do not remove `-ReGate`. Do not introduce new dependencies. Do not change `ipm-ui/`. Do not commit.

---

## Target Behavior

### Stage meaning

- `full`: backward-compatible legacy behavior; run the same broad gate set as the current script.
- `preCode`: before editing code; run Risk, Exception when L4, Spec/Product Input, Context Plan.
- `inCode`: during implementation; run Risk and Change only.
- `postCode`: after implementation; run Risk, Change, Contract as policy requires, Test, Delivery.
- `reGate`: when scope expands; run Risk and Change only. Equivalent to current `-ReGate` intent.
- `ci`: CI / pre-commit hard gate; run full strict-eligible set: Risk, Exception, Spec, Context Plan, Change, Contract, Test, Delivery.

### Backward compatibility

- Existing calls without `-Stage` must continue to behave like today by resolving to `full`.
- Existing `-ReGate` must still work. If both `-Stage` and `-ReGate` are passed, `-ReGate` should resolve to or validate as `reGate`.
- Existing JSON common fields must remain: `schemaVersion`, `gate`, `status`, `blocking`, `blockingReasons`, `warnings`, `evidence`, `suggestedActions`.

### Config ownership

- `.ai-guard/config.yml` owns `stagePolicy` defaults.
- Built-in defaults in `tran-guard-check.ps1` must be used if old projects do not have `stagePolicy`.
- `.ai-guard/risk-levels.md` owns L0-L4 definitions.
- `gatePolicy` continues to own strictness and contract/test behavior.

---

## Files and Ownership Slices

### Slice A: Core stage engine

Allowed files:
- `scripts/tran-guard-check.ps1`
- Optional helper edits only inside the same file.

Purpose:
- Add `-Stage`.
- Resolve stage.
- Select gates by stage.
- Preserve current effective level and strictness behavior.

### Slice B: Config and validation

Allowed files:
- `.ai-guard/config.yml`
- `scripts/ai-guard-config-validate.ps1`
- `.ai-guard/templates/*` config-bearing templates only if they contain default config.

Purpose:
- Add default `stagePolicy`.
- Validate configured stages and gate names.

### Slice C: Run record and output trace

Allowed files:
- `scripts/tran-run-record.ps1`
- `.ai-guard/runs/RUN_TEMPLATE.md`
- Optional metrics docs if needed.

Purpose:
- Persist resolved stage and requested stage in run records.

### Slice D: Command templates and docs

Allowed files:
- `README.md`
- `.ai-guard/README.md`
- `.ai-guard/TEAM_USAGE_GUIDE.md`
- `.ai-guard/risk-levels.md`
- `.ai-guard/templates/prompts/tran-run.md`
- `.ai-guard/templates/opencode/commands/tran-run.md`
- `.ai-guard/templates/prompts/tran-change.md` only if it documents post-code usage.
- `.ai-guard/templates/opencode/commands/tran-change.md` only if it documents post-code usage.

Purpose:
- Teach users to call `preCode`, `postCode`, `reGate`, and `ci`.

### Slice E: Regression tests

Allowed files:
- `tests/run-ai-guard-smoke-tests.ps1`
- `tests/ai-guard-fixtures/**` if existing test style requires fixture files.

Purpose:
- Prove stage-specific gates are selected correctly.

---

## Task 1: Core Stage Resolution in `tran-guard-check.ps1`

**Goal:** Add explicit lifecycle stage selection without changing legacy behavior.

**Allowed Scope:** `scripts/tran-guard-check.ps1` only.

**Dependencies:** None.

**Implementation Requirements:**

1. Add parameter near existing `-Trigger` and `-ReGate` params:

```powershell
[ValidateSet("", "full", "preCode", "inCode", "postCode", "reGate", "ci")]
[string]$Stage = ""
```

2. Add a resolver function:

```powershell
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
```

3. Compute `$resolvedStage` after resolving config and trigger:

```powershell
$resolvedStage = Resolve-Stage $Stage $ReGate.IsPresent $Trigger
```

4. Replace hardcoded skip logic with stage-aware gate checks. Keep the current L0/L1 level skip behavior as an additional layer:

- Risk always runs before stage filtering.
- Exception runs only if selected by stage and effective level requires it.
- Spec runs only if selected by stage and not skipped by L0/L1/ReGate semantics.
- Context Plan runs only if selected by stage and level threshold matches.
- Change runs only if selected by stage and not skipped by L0.
- Contract runs only if selected by stage and `gatePolicy` says true/auto.
- Test runs only if selected by stage and not skipped by L0.
- Delivery runs only if selected by stage and level threshold matches.

5. Add trace fields:

```powershell
requestedStage = $Stage
stage = $resolvedStage
```

6. Human output should include stage, for example:

```text
[INFO] Stage: preCode
```

**Acceptance Check:**

Run PowerShell parser:

```powershell
$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path .\scripts\tran-guard-check.ps1), [ref]$tokens, [ref]$errors) | Out-Null
if ($errors.Count -gt 0) { $errors | Format-List; exit 1 }
"tran-guard-check.ps1 parsed successfully."
```

Expected:

```text
tran-guard-check.ps1 parsed successfully.
```

---

## Task 2: Add `stagePolicy` Config and Validation

**Goal:** Make stages configurable and catch invalid config early.

**Allowed Scope:** `.ai-guard/config.yml`, `scripts/ai-guard-config-validate.ps1`.

**Dependencies:** Task 1 can be developed in parallel, but final validation must align with Task 1 gate names.

**Implementation Requirements:**

1. Add this block to `.ai-guard/config.yml` near `gatePolicy`:

```yaml
stagePolicy:
  full:
    gates:
      - risk
      - exception
      - spec
      - contextPlan
      - change
      - contract
      - test
      - delivery
  preCode:
    gates:
      - risk
      - exception
      - spec
      - contextPlan
  inCode:
    gates:
      - risk
      - change
  postCode:
    gates:
      - risk
      - change
      - contract
      - test
      - delivery
  reGate:
    gates:
      - risk
      - change
  ci:
    gates:
      - risk
      - exception
      - spec
      - contextPlan
      - change
      - contract
      - test
      - delivery
```

2. In `ai-guard-config-validate.ps1`, validate:

- Stage names allowed: `full`, `preCode`, `inCode`, `postCode`, `reGate`, `ci`.
- Gate names allowed: `risk`, `exception`, `spec`, `contextPlan`, `change`, `contract`, `test`, `delivery`.
- Each configured stage has a non-empty `gates` list.
- `risk` should be present in every configured stage; warn if missing or fail in strict validation if the script has such mode later. Current script has no Strict parameter, so use blocking failure for invalid names and warning for missing recommended stages.
- Missing `stagePolicy` in older projects should be a warning, not a failure.

**Acceptance Check:**

Run:

```powershell
.\scripts\ai-guard-config-validate.ps1 -ProjectPath .
```

Expected:

```text
[PASS]
```

or existing pass summary with no blocking reason about `stagePolicy`.

---

## Task 3: Stage-Aware Gate Selection in Core Script

**Goal:** Make `tran-guard-check.ps1` actually execute different gates for each stage.

**Allowed Scope:** `scripts/tran-guard-check.ps1` only.

**Dependencies:** Task 1.

**Implementation Requirements:**

1. Add a helper that returns default gates for each stage if config does not define them:

```powershell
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
```

2. Add a helper to read configured gates. Keep parsing simple and compatible with the existing regex/YAML-lite style. If parsing is too risky, use defaults first and leave config-driven selection for Task 2 follow-up, but do not block explicit `-Stage` behavior.

3. Add:

```powershell
$stageGates = @(Resolve-StageGates $configText $resolvedStage)
function Test-StageGate($GateName) { return $stageGates -contains $GateName }
```

If PowerShell scoping makes nested function access awkward, use direct `($stageGates -contains "spec")` checks.

4. Wrap each gate block with both existing skip flags and stage membership:

```powershell
if (($stageGates -contains "spec") -and -not $SkipSpec) { ... }
```

5. For gates selected out by stage, append skipped-gate entries using existing `New-SkippedGate` style where useful, especially for `spec`, `contract`, `test`, and `delivery`. This helps run record explain why a gate did not run.

**Acceptance Check:**

Run these JSON checks in a clean fixture or current repo after ensuring command can execute:

```powershell
$result = .\scripts\tran-guard-check.ps1 -Stage preCode -Level L2 -RepoPath . -SpecPath .\docs -OutputJson | ConvertFrom-Json
$result.stage -eq "preCode" -or $result.trace.stage -eq "preCode"
($result.gates | Where-Object gate -eq "delivery").Count -eq 0
```

Expected: both checks return `True`.

---

## Task 4: Run Record and Trace Compatibility

**Goal:** Preserve stage evidence for audit and metrics.

**Allowed Scope:** `scripts/tran-run-record.ps1`, `.ai-guard/runs/RUN_TEMPLATE.md`.

**Dependencies:** Task 1.

**Implementation Requirements:**

1. In `tran-run-record.ps1`, extend default trace object:

```powershell
requestedStage = ""
stage = "full"
```

2. Add fields to `$record`:

```powershell
requestedStage = $trace.requestedStage
stage = $trace.stage
```

3. In Markdown summary generation, add:

```text
- Stage: <stage>
- Requested Stage: <requestedStage>
```

4. Update `.ai-guard/runs/RUN_TEMPLATE.md` Basic Info:

```markdown
- Stage:
- Requested Stage:
```

**Acceptance Check:**

Run:

```powershell
$json = '{"schemaVersion":"1.0","version":"test","gate":"guard","status":"pass","effectiveLevel":"L2","trace":{"changeId":"stage-test","requestedStage":"preCode","stage":"preCode","trigger":"manual","reGate":false},"gates":[]}'
.\scripts\tran-run-record.ps1 -GuardResultJson $json -OutputDirectory .\.tmp\stage-run-record-test -RunId stage-test -Markdown
Get-Content .\.tmp\stage-run-record-test\stage-test\run-record.json -Raw | ConvertFrom-Json | Select-Object stage,requestedStage
```

Expected: `stage` and `requestedStage` both equal `preCode`.

---

## Task 5: Update Slash Command Templates and Docs

**Goal:** Make daily users and AI agents call the right stage instead of guessing.

**Allowed Scope:** docs and templates listed in Slice D.

**Dependencies:** Task 1 behavior names are stable.

**Implementation Requirements:**

1. Update `/tran:run` docs to accept:

```text
/tran:run preCode L2
/tran:run postCode L2
/tran:run reGate
/tran:run ci L3
```

2. Update underlying examples:

```powershell
.\scripts\tran-guard-check.ps1 -Stage preCode -Level L2 -SpecPath .\docs -RepoPath . -Standard auto
.\scripts\tran-guard-check.ps1 -Stage postCode -Level L2 -RepoPath .
.\scripts\tran-guard-check.ps1 -Stage reGate -ChangeId <change-id> -RepoPath .
.\scripts\tran-guard-check.ps1 -Stage ci -Trigger ci -RepoPath . -SpecPath .\docs
```

3. Update README summary:

- Explain `Stage` controls lifecycle timing.
- Explain `Level` controls risk and strictness.
- Explain default no-Stage behavior is `full` for backward compatibility.

4. Update `.ai-guard/risk-levels.md`:

- Keep risk definitions unchanged.
- Add section: “Stage 与 Level 的关系”.

5. Update team guide:

- Recommended developer sequence:

```powershell
# Before coding
.\scripts\tran-guard-check.ps1 -Stage preCode -Level L2 -ChangeId <change-id>

# If scope expands
.\scripts\tran-guard-check.ps1 -Stage reGate -ChangeId <change-id>

# After coding
.\scripts\tran-guard-check.ps1 -Stage postCode -ChangeId <change-id>

# CI
.\scripts\tran-guard-check.ps1 -Stage ci -Trigger ci -ChangeId <change-id>
```

**Acceptance Check:**

Search docs:

```powershell
Select-String -Path README.md,.ai-guard\README.md,.ai-guard\TEAM_USAGE_GUIDE.md,.ai-guard\risk-levels.md -Pattern '-Stage preCode','-Stage postCode','Stage 与 Level'
```

Expected: matches exist in the updated docs.

---

## Task 6: Add Smoke Tests for Stage Behavior

**Goal:** Prevent regressions where stages run too many or too few gates.

**Allowed Scope:** `tests/run-ai-guard-smoke-tests.ps1`, test fixtures if needed.

**Dependencies:** Tasks 1-4.

**Required Scenarios:**

1. `stage-precode-skips-delivery`

- Setup: fixture with valid docs/context plan, no delivery summary.
- Command:

```powershell
.\scripts\tran-guard-check.ps1 -Stage preCode -Level L2 -RepoPath . -SpecPath .\docs -OutputJson
```

- Expected: exit 0, result stage is `preCode`, no `delivery` gate failure.

2. `stage-postcode-skips-spec`

- Setup: fixture with Git change, delivery summary, test command; docs may be incomplete.
- Command:

```powershell
.\scripts\tran-guard-check.ps1 -Stage postCode -Level L2 -RepoPath . -SpecPath .\docs -TestCommand "Write-Host ok" -OutputJson
```

- Expected: no `spec` gate blocking reason. Change/test/delivery behavior still visible.

3. `stage-regate-only-risk-change`

- Command:

```powershell
.\scripts\tran-guard-check.ps1 -Stage reGate -RepoPath . -SpecPath .\docs -OutputJson
```

- Expected: gates include `risk` and `change`; gates do not include `spec`, `contract`, `test`, `delivery` as executed gates.

4. `legacy-no-stage-still-full`

- Command:

```powershell
.\scripts\tran-guard-check.ps1 -Level L2 -RepoPath . -SpecPath .\docs -TestCommand "Write-Host ok" -OutputJson
```

- Expected: resolved stage is `full` and existing smoke tests continue to behave.

5. `config-invalid-stage-policy`

- Setup: temporary config with invalid gate name, for example `unknownGate`.
- Command:

```powershell
.\scripts\ai-guard-config-validate.ps1 -ProjectPath <fixture>
```

- Expected: non-zero exit with blocking reason mentioning invalid stagePolicy gate.

**Acceptance Check:**

Run:

```powershell
.\tests\run-ai-guard-smoke-tests.ps1
```

Expected: all existing and new scenarios pass.

---

## Task 7: Final Integration Verification

**Goal:** Ensure all slices work together and no unrelated changes leaked in.

**Allowed Scope:** Read-only verification plus fixing defects in files already modified by Tasks 1-6.

**Dependencies:** Tasks 1-6 complete.

**Verification Commands:**

1. Parse all PowerShell scripts:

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

2. Validate config:

```powershell
.\scripts\ai-guard-config-validate.ps1 -ProjectPath .
```

3. Run smoke tests:

```powershell
.\tests\run-ai-guard-smoke-tests.ps1
```

4. Run change guard after implementation:

```powershell
.\scripts\codex-change-guard.ps1 -RepoPath .
```

**Expected:** all commands pass or documented warnings are non-blocking.

---

## Suggested Agent Assignment

### Agent 1: Core script owner

Owns Tasks 1 and 3.

Do not touch docs or tests except to run local verification. Coordinate with Agent 2 on exact `stagePolicy` parser expectations.

### Agent 2: Config and record owner

Owns Tasks 2 and 4.

Do not touch `tran-guard-check.ps1` except if Agent 1 requests an agreed interface change.

### Agent 3: Docs and command templates owner

Owns Task 5.

Do not invent stage names beyond `full/preCode/inCode/postCode/reGate/ci`.

### Agent 4: Test owner

Owns Task 6 and assists Task 7 verification.

Do not weaken existing smoke tests to make new behavior pass. Add scenarios instead.

### Integrator

Owns Task 7.

Review all changed files for:

- Backward compatibility.
- No Git commit.
- No unrelated module edits.
- No broad formatting changes.
- Stage + Level semantics match this plan.

---

## Self-Review

- Requirement coverage: Covers explicit Stage parameter, stagePolicy config, core execution behavior, run record trace, docs/templates, smoke tests, final verification.
- Scope control: Does not change product application code or replace existing risk levels.
- Backward compatibility: Existing no-Stage calls resolve to `full`; `-ReGate` remains valid.
- Quality gates: Includes parser, config validation, smoke tests, and change guard.
- Known risk: YAML-lite parsing in PowerShell can be fragile; prefer simple stagePolicy shape and built-in defaults if parsing fails on older configs.
