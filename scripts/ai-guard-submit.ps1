param(
    [string]$ProjectPath = ".",
    [string]$HubPath = "",
    [string]$ProjectName = "",
    [string[]]$Include = @("runs", "review-findings", "exceptions", "proposals"),
    [switch]$DryRun,
    [switch]$Strict
)

$ErrorActionPreference = "Stop"

function Write-Info($Message) {
    Write-Host "[INFO] $Message"
}

function Write-Warn($Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Fail($Message) {
    Write-Host "[FAIL] $Message" -ForegroundColor Red
}

function Copy-DirectoryFiles($SourceDir, $TargetDir, [bool]$PreviewOnly) {
    if (-not (Test-Path -LiteralPath $SourceDir)) {
        Write-Warn "Source directory not found: $SourceDir"
        return 0
    }

    $files = @(Get-ChildItem -LiteralPath $SourceDir -File -Recurse -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) {
        Write-Info "No files to submit from: $SourceDir"
        return 0
    }

    if (-not $PreviewOnly -and -not (Test-Path -LiteralPath $TargetDir)) {
        New-Item -ItemType Directory -Path $TargetDir | Out-Null
    }

    foreach ($file in $files) {
        $relative = $file.FullName.Substring($SourceDir.Length).TrimStart("\", "/")
        $target = Join-Path $TargetDir $relative
        Write-Host "  $($file.FullName) -> $target"
        if (-not $PreviewOnly) {
            $targetParent = Split-Path -Parent $target
            if (-not (Test-Path -LiteralPath $targetParent)) {
                New-Item -ItemType Directory -Path $targetParent | Out-Null
            }
            Copy-Item -LiteralPath $file.FullName -Destination $target -Force
        }
    }

    return $files.Count
}

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$guardDir = Join-Path $root ".ai-guard"

if ([string]::IsNullOrWhiteSpace($ProjectName)) {
    $ProjectName = Split-Path -Leaf $root
}

if ([string]::IsNullOrWhiteSpace($HubPath)) {
    Write-Fail "HubPath is required. Configure .ai-guard/config.yml hub.path or pass -HubPath."
    exit 1
}

$targetRoot = Join-Path (Resolve-Path -LiteralPath $HubPath).Path $ProjectName
Write-Info "Submitting AI Guard records"
Write-Info "Project: $ProjectName"
Write-Info "Target: $targetRoot"

$count = 0
foreach ($name in $Include) {
    $source = Join-Path $guardDir $name
    $target = Join-Path $targetRoot $name
    $count += Copy-DirectoryFiles $source $target $DryRun.IsPresent
}

if ($count -eq 0 -and $Strict) {
    Write-Fail "No records submitted."
    exit 1
}

if ($DryRun) {
    Write-Info "Dry run completed. Files were not copied."
} else {
    Write-Info "Submit completed. Files copied: $count"
}

exit 0
