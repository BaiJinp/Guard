param(
    [string]$TargetPath = ".",
    [string[]]$Tools = @("codex"),
    [ValidateSet("generic", "openspec")]
    [string]$Standard = "generic",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$allowedTools = @("codex", "claude", "cursor", "opencode", "ci-gitlab", "ci-github")
$normalizedTools = @(
    $Tools |
        ForEach-Object { $_ -split "," } |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ }
)

foreach ($tool in $normalizedTools) {
    if ($tool -notin $allowedTools) {
        throw "Unsupported tool '$tool'. Supported tools: $($allowedTools -join ', ')"
    }
}

$Tools = @($normalizedTools | Sort-Object -Unique)

function Write-Info($Message) {
    Write-Host "[INFO] $Message"
}

function Copy-GuardFile($Source, $Target) {
    if ((Test-Path -LiteralPath $Target) -and -not $Force) {
        Write-Host "[SKIP] Exists: $Target"
        return
    }

    $targetDir = Split-Path -Parent $Target
    if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
        New-Item -ItemType Directory -Path $targetDir | Out-Null
    }

    Copy-Item -LiteralPath $Source -Destination $Target -Force
    Write-Info "Installed: $Target"
}

function Copy-GuardDirectory($SourceDir, $TargetDir) {
    if (-not (Test-Path -LiteralPath $SourceDir)) {
        return
    }

    Get-ChildItem -LiteralPath $SourceDir -File | ForEach-Object {
        Copy-GuardFile $_.FullName (Join-Path $TargetDir $_.Name)
    }
}

function Copy-GuardDirectoryRecursive($SourceDir, $TargetDir) {
    if (-not (Test-Path -LiteralPath $SourceDir)) {
        return
    }

    Get-ChildItem -LiteralPath $SourceDir -Recurse -File | ForEach-Object {
        $relativePath = $_.FullName.Substring($SourceDir.Length).TrimStart("\", "/")
        Copy-GuardFile $_.FullName (Join-Path $TargetDir $relativePath)
    }
}

$sourceRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not (Test-Path -LiteralPath $TargetPath)) {
    New-Item -ItemType Directory -Path $TargetPath | Out-Null
}

$targetRoot = (Resolve-Path -LiteralPath $TargetPath).Path

Write-Info "Source: $sourceRoot"
Write-Info "Target: $targetRoot"
Write-Info "Standard: $Standard"

Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\config.yml") (Join-Path $targetRoot ".ai-guard\config.yml")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\risk-levels.md") (Join-Path $targetRoot ".ai-guard\risk-levels.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\README.md") (Join-Path $targetRoot ".ai-guard\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\TEAM_USAGE_GUIDE.md") (Join-Path $targetRoot ".ai-guard\TEAM_USAGE_GUIDE.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\README.md") (Join-Path $targetRoot ".ai-guard\adapters\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\codex\README.md") (Join-Path $targetRoot ".ai-guard\adapters\codex\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\claude-code\README.md") (Join-Path $targetRoot ".ai-guard\adapters\claude-code\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\cursor\README.md") (Join-Path $targetRoot ".ai-guard\adapters\cursor\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\opencode\README.md") (Join-Path $targetRoot ".ai-guard\adapters\opencode\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\prototype\README.md") (Join-Path $targetRoot ".ai-guard\adapters\prototype\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\contracts\README.md") (Join-Path $targetRoot ".ai-guard\adapters\contracts\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\adapters\test-selection\README.md") (Join-Path $targetRoot ".ai-guard\adapters\test-selection\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\runs\RUN_TEMPLATE.md") (Join-Path $targetRoot ".ai-guard\runs\RUN_TEMPLATE.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\exceptions\EXCEPTION_TEMPLATE.md") (Join-Path $targetRoot ".ai-guard\exceptions\EXCEPTION_TEMPLATE.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\knowledge\anti-patterns.md") (Join-Path $targetRoot ".ai-guard\knowledge\anti-patterns.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\knowledge\raci.md") (Join-Path $targetRoot ".ai-guard\knowledge\raci.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\knowledge\adapter-roadmap.md") (Join-Path $targetRoot ".ai-guard\knowledge\adapter-roadmap.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\review-findings\REVIEW_FINDING_TEMPLATE.md") (Join-Path $targetRoot ".ai-guard\review-findings\REVIEW_FINDING_TEMPLATE.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\proposals\PROPOSAL_TEMPLATE.md") (Join-Path $targetRoot ".ai-guard\proposals\PROPOSAL_TEMPLATE.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\examples\README.md") (Join-Path $targetRoot ".ai-guard\examples\README.md")
Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\pre-commit-ai-guard.ps1") (Join-Path $targetRoot ".ai-guard\templates\pre-commit-ai-guard.ps1")
Copy-GuardDirectoryRecursive (Join-Path $sourceRoot ".ai-guard\skills") (Join-Path $targetRoot ".ai-guard\skills")

Copy-GuardFile (Join-Path $sourceRoot "scripts\codex-spec-gate.ps1") (Join-Path $targetRoot "scripts\codex-spec-gate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\codex-change-guard.ps1") (Join-Path $targetRoot "scripts\codex-change-guard.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-test-gate.ps1") (Join-Path $targetRoot "scripts\ai-test-gate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-test-select.ps1") (Join-Path $targetRoot "scripts\ai-test-select.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-contract-gate.ps1") (Join-Path $targetRoot "scripts\ai-contract-gate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-exception-gate.ps1") (Join-Path $targetRoot "scripts\ai-exception-gate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-run.ps1") (Join-Path $targetRoot "scripts\ai-guard-run.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-config-validate.ps1") (Join-Path $targetRoot "scripts\ai-guard-config-validate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-doctor.ps1") (Join-Path $targetRoot "scripts\ai-guard-doctor.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-init.ps1") (Join-Path $targetRoot "scripts\ai-guard-init.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-submit.ps1") (Join-Path $targetRoot "scripts\ai-guard-submit.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-evolve.ps1") (Join-Path $targetRoot "scripts\ai-guard-evolve.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-guard-metrics.ps1") (Join-Path $targetRoot "scripts\ai-guard-metrics.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\tran-guard-check.ps1") (Join-Path $targetRoot "scripts\tran-guard-check.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\tran-risk-evaluate.ps1") (Join-Path $targetRoot "scripts\tran-risk-evaluate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\tran-run-record.ps1") (Join-Path $targetRoot "scripts\tran-run-record.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-context-plan-gate.ps1") (Join-Path $targetRoot "scripts\ai-context-plan-gate.ps1")
Copy-GuardFile (Join-Path $sourceRoot "scripts\ai-delivery-gate.ps1") (Join-Path $targetRoot "scripts\ai-delivery-gate.ps1")

Copy-GuardFile (Join-Path $sourceRoot "docs\codex-product-input-checklist.md") (Join-Path $targetRoot "docs\codex-product-input-checklist.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\codex-spec-gate-checklist.md") (Join-Path $targetRoot "docs\codex-spec-gate-checklist.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\codex-review-checklist.md") (Join-Path $targetRoot "docs\codex-review-checklist.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\codex-task-input-template.md") (Join-Path $targetRoot "docs\codex-task-input-template.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\codex-change-summary-template.md") (Join-Path $targetRoot "docs\codex-change-summary-template.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\ai-coding-quality-playbook.md") (Join-Path $targetRoot "docs\ai-coding-quality-playbook.md")
Copy-GuardFile (Join-Path $sourceRoot "docs\ai-coding-developer-handbook.md") (Join-Path $targetRoot "docs\ai-coding-developer-handbook.md")

if ($Tools -contains "codex") {
    Copy-GuardFile (Join-Path $sourceRoot "AGENTS.md") (Join-Path $targetRoot "AGENTS.md")
    Copy-GuardDirectory (Join-Path $sourceRoot ".ai-guard\templates\prompts") (Join-Path $targetRoot ".codex\prompts")
}

if ($Tools -contains "claude") {
    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\CLAUDE.md") (Join-Path $targetRoot "CLAUDE.md")
}

if ($Tools -contains "cursor") {
    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\cursor-ai-coding-guard.mdc") (Join-Path $targetRoot ".cursor\rules\ai-coding-guard.mdc")
}

if ($Tools -contains "opencode") {
    if ($Tools -notcontains "codex") {
        Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\opencode-AGENTS.md") (Join-Path $targetRoot "AGENTS.md")
    }

    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\opencode.jsonc") (Join-Path $targetRoot "opencode.jsonc")
    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\templates\opencode\AI_CODING_GUARD.md") (Join-Path $targetRoot ".ai-guard\opencode\AI_CODING_GUARD.md")
    Copy-GuardDirectory (Join-Path $sourceRoot ".ai-guard\templates\opencode\commands") (Join-Path $targetRoot ".opencode\commands")
}

if ($Tools -contains "ci-gitlab") {
    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\ci\gitlab-ci-ai-guard.yml") (Join-Path $targetRoot ".ai-guard\ci\gitlab-ci-ai-guard.yml")
}

if ($Tools -contains "ci-github") {
    Copy-GuardFile (Join-Path $sourceRoot ".ai-guard\ci\ai-coding-guard.yml") (Join-Path $targetRoot ".github\workflows\ai-coding-guard.yml")
}

Write-Info "AI Guard installed to: $targetRoot"
Write-Info "Tools: $($Tools -join ', ')"

