param(
    [string]$RepoPath = ".",
    [string]$ConfigPath = ".\.ai-guard\config.yml",
    [string]$ExceptionPath = "",
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-ExceptionResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "exception"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Create an approved exception record or lower the task risk only with explicit approval.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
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

function Get-FieldValue($Content, $Label) {
    $pattern = "(?m)^-[^\S\r\n]+$([regex]::Escape($Label)):[^\S\r\n]*(.*)$"
    $match = [regex]::Match($Content, $pattern)
    if ($match.Success) { return $match.Groups[1].Value.Trim() }
    return ""
}

function Test-MeaningfulValue($Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $trimmed = $Value.Trim()
    return $trimmed -notin @("TODO", "TBD", "approved / compensated / expired")
}

function Test-DeadlineValid($Value) {
    if (-not (Test-MeaningfulValue $Value)) { return $false }
    $deadline = [datetime]::MinValue
    if (-not [datetime]::TryParse($Value, [ref]$deadline)) { return $false }
    return $deadline.Date -ge (Get-Date).Date
}

function Test-ApprovedException($File) {
    $content = Get-Content -Raw -Encoding UTF8 -LiteralPath $File.FullName
    $missing = @()

    $status = Get-FieldValue $content "Status"
    if ($status.Trim().ToLowerInvariant() -ne "approved") {
        $missing += "Status must be approved"
    }

    foreach ($field in @("Approved by", "Why this gate is bypassed", "Risk description", "Follow-up actions", "Owner")) {
        $value = Get-FieldValue $content $field
        if (-not (Test-MeaningfulValue $value)) {
            $missing += "Missing or empty field: $field"
        }
    }

    $deadline = Get-FieldValue $content "Deadline"
    if (-not (Test-DeadlineValid $deadline)) {
        $missing += "Deadline is missing, invalid, or expired"
    }

    return [pscustomobject]@{
        file = $File.FullName
        approved = $missing.Count -eq 0
        issues = @($missing)
        status = $status
        deadline = $deadline
    }
}

$resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path
if (-not [IO.Path]::IsPathRooted($ConfigPath)) {
    $ConfigPath = Join-Path $resolvedRepoPath $ConfigPath
}
$configText = Get-ConfigText $ConfigPath
$exceptionDirectory = Get-NestedValue $configText "exceptionGate" "directory" ".ai-guard/exceptions"

$candidateFiles = @()
if (-not [string]::IsNullOrWhiteSpace($ExceptionPath)) {
    $resolvedExceptionPath = if ([IO.Path]::IsPathRooted($ExceptionPath)) { $ExceptionPath } else { Join-Path $resolvedRepoPath $ExceptionPath }
    if (Test-Path -LiteralPath $resolvedExceptionPath -PathType Leaf) {
        $candidateFiles = @(Get-Item -LiteralPath $resolvedExceptionPath)
    } elseif (Test-Path -LiteralPath $resolvedExceptionPath -PathType Container) {
        $candidateFiles = @(Get-ChildItem -LiteralPath $resolvedExceptionPath -Filter "*.md" -File -ErrorAction SilentlyContinue)
    }
} else {
    $resolvedExceptionDir = if ([IO.Path]::IsPathRooted($exceptionDirectory)) { $exceptionDirectory } else { Join-Path $resolvedRepoPath $exceptionDirectory }
    if (Test-Path -LiteralPath $resolvedExceptionDir) {
        $candidateFiles = @(Get-ChildItem -LiteralPath $resolvedExceptionDir -Filter "*.md" -File -ErrorAction SilentlyContinue)
    }
}

$candidateFiles = @($candidateFiles | Where-Object { $_.Name -notlike "*TEMPLATE.md" })
$checks = @($candidateFiles | ForEach-Object { Test-ApprovedException $_ })
$approved = @($checks | Where-Object { $_.approved })

$blockingReasons = @()
$warnings = @()

if ($approved.Count -eq 0) {
    $message = "No approved exception record found."
    if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
}

foreach ($check in $checks | Where-Object { -not $_.approved }) {
    $warnings += "Invalid exception record: $($check.file) - $($check.issues -join '; ')"
}

foreach ($reason in $blockingReasons) { Write-Fail $reason }
foreach ($warning in $warnings) { Write-Warn $warning }
if ($approved.Count -gt 0) { Write-Info "Approved exception: $($approved[0].file)" }

$status = if ($blockingReasons.Count -gt 0) { "fail" } elseif ($warnings.Count -gt 0) { "warn" } else { "pass" }
$result = New-ExceptionResult $status $blockingReasons $warnings ([pscustomobject]@{
    repoPath = $resolvedRepoPath
    exceptionDirectory = $exceptionDirectory
    checkedFiles = @($checks | ForEach-Object { $_.file })
    approvedFiles = @($approved | ForEach-Object { $_.file })
})

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
if ($status -eq "fail") { exit 1 }
exit 0
