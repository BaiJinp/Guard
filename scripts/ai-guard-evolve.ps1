param(
    [string]$ProjectPath = ".",
    [int]$MinFindings = 1,
    [switch]$Strict
)

$ErrorActionPreference = "Stop"

function Write-Info($Message) {
    Write-Host "[INFO] $Message"
}

function Write-Warn($Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Get-SectionValue($Content, $Label) {
    $pattern = "(?m)^-\s+$([regex]::Escape($Label)):\s*(.*)$"
    $match = [regex]::Match($Content, $pattern)
    if ($match.Success) {
        return $match.Groups[1].Value.Trim()
    }
    return ""
}

function Test-MeaningfulValue($Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    $placeholders = @(
        "requirement / design / code / test / process / security",
        "P0 / P1 / P2 / P3",
        "pass / blocked / skipped",
        "TODO",
        "TBD"
    )

    return $Value -notin $placeholders
}

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$guardDir = Join-Path $root ".ai-guard"
$findingsDir = Join-Path $guardDir "review-findings"
$runsDir = Join-Path $guardDir "runs"
$proposalDir = Join-Path $guardDir "proposals"

if (-not (Test-Path -LiteralPath $proposalDir)) {
    New-Item -ItemType Directory -Path $proposalDir | Out-Null
}

$findings = @()
if (Test-Path -LiteralPath $findingsDir) {
    $findings = @(Get-ChildItem -LiteralPath $findingsDir -Filter "*.md" -File -Recurse |
        Where-Object { $_.Name -notlike "*TEMPLATE.md" })
}

if ($findings.Count -lt $MinFindings) {
    Write-Warn "Not enough review findings: $($findings.Count) < $MinFindings"
    if ($Strict) { exit 1 }
    exit 0
}

$categoryCount = @{}
$severityCount = @{}
$missingGateCount = @{}
$suggestions = New-Object System.Collections.Generic.List[string]

foreach ($file in $findings) {
    $content = Get-Content -Raw -Encoding UTF8 -LiteralPath $file.FullName
    $category = Get-SectionValue $content "Category"
    $severity = Get-SectionValue $content "Severity"
    $missingGate = Get-SectionValue $content "Missing gate"
    $ruleUpdate = Get-SectionValue $content "Rule update"
    $scriptUpdate = Get-SectionValue $content "Script update"
    $templateUpdate = Get-SectionValue $content "Template update"
    $adapterUpdate = Get-SectionValue $content "Adapter update"

    foreach ($pair in @(@($categoryCount, $category), @($severityCount, $severity), @($missingGateCount, $missingGate))) {
        if (Test-MeaningfulValue $pair[1]) {
            if (-not $pair[0].ContainsKey($pair[1])) { $pair[0][$pair[1]] = 0 }
            $pair[0][$pair[1]]++
        }
    }

    foreach ($item in @($ruleUpdate, $scriptUpdate, $templateUpdate, $adapterUpdate)) {
        if (Test-MeaningfulValue $item) {
            $suggestions.Add($item)
        }
    }
}

$runCount = 0
if (Test-Path -LiteralPath $runsDir) {
    $runCount = @(Get-ChildItem -LiteralPath $runsDir -Filter "*.md" -File -Recurse).Count
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$proposalPath = Join-Path $proposalDir "$timestamp-ai-guard-evolution-proposal.md"

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("# AI Guard Evolution Proposal")
$lines.Add("")
$lines.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$lines.Add("Project: $(Split-Path -Leaf $root)")
$lines.Add("")
$lines.Add("## Evidence")
$lines.Add("")
$lines.Add("- Review findings scanned: $($findings.Count)")
$lines.Add("- Run records scanned: $runCount")
$lines.Add("")
$lines.Add("## Finding Categories")
$lines.Add("")
if ($categoryCount.Count -eq 0) { $lines.Add("- None") } else { foreach ($key in $categoryCount.Keys) { $lines.Add("- ${key}: $($categoryCount[$key])") } }
$lines.Add("")
$lines.Add("## Severity")
$lines.Add("")
if ($severityCount.Count -eq 0) { $lines.Add("- None") } else { foreach ($key in $severityCount.Keys) { $lines.Add("- ${key}: $($severityCount[$key])") } }
$lines.Add("")
$lines.Add("## Missing Gates")
$lines.Add("")
if ($missingGateCount.Count -eq 0) { $lines.Add("- None") } else { foreach ($key in $missingGateCount.Keys) { $lines.Add("- ${key}: $($missingGateCount[$key])") } }
$lines.Add("")
$lines.Add("## Suggested Improvements")
$lines.Add("")
$uniqueSuggestions = @($suggestions | Sort-Object -Unique)
if ($uniqueSuggestions.Count -eq 0) {
    $lines.Add("- No explicit suggestion found. Review findings need better improvement fields.")
} else {
    foreach ($item in $uniqueSuggestions) {
        $lines.Add("- $item")
    }
}
$lines.Add("")
$lines.Add("## Decision")
$lines.Add("")
$lines.Add("- Status: proposed")
$lines.Add("- Owner:")
$lines.Add("- Accepted changes:")
$lines.Add("- Rejected changes:")
$lines.Add("- Reason:")

Set-Content -LiteralPath $proposalPath -Value $lines -Encoding UTF8
Write-Info "Evolution proposal generated: $proposalPath"
exit 0
