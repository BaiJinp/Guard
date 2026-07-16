param(
    [string]$OutputPath = ".\dist\tran-ai-guard.zip",
    [switch]$Force
)

$ErrorActionPreference = "Stop"

$sourceRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$resolvedOutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$outputDir = Split-Path -Parent $resolvedOutputPath
$stagingRoot = Join-Path $sourceRoot ".tmp\tran-ai-guard-package"

function Write-Info($Message) {
    Write-Host "[INFO] $Message"
}

function Copy-PackageFile($RelativePath) {
    $source = Join-Path $sourceRoot $RelativePath
    $target = Join-Path $stagingRoot $RelativePath

    if (-not (Test-Path -LiteralPath $source)) {
        throw "Required package file is missing: $RelativePath"
    }

    $targetDir = Split-Path -Parent $target
    if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
        New-Item -ItemType Directory -Path $targetDir | Out-Null
    }

    Copy-Item -LiteralPath $source -Destination $target -Force
}

function Copy-PackageDirectory($RelativePath, [string[]]$ExcludeNames = @()) {
    $source = Join-Path $sourceRoot $RelativePath
    $target = Join-Path $stagingRoot $RelativePath

    if (-not (Test-Path -LiteralPath $source)) {
        throw "Required package directory is missing: $RelativePath"
    }

    Get-ChildItem -LiteralPath $source -Recurse -File | ForEach-Object {
        if ($ExcludeNames -contains $_.Name) {
            return
        }

        $relativeChild = $_.FullName.Substring($sourceRoot.Length).TrimStart("\", "/")
        $targetFile = Join-Path $stagingRoot $relativeChild
        $targetDir = Split-Path -Parent $targetFile
        if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
            New-Item -ItemType Directory -Path $targetDir | Out-Null
        }
        Copy-Item -LiteralPath $_.FullName -Destination $targetFile -Force
    }
}

if ((Test-Path -LiteralPath $resolvedOutputPath) -and -not $Force) {
    throw "Output already exists: $resolvedOutputPath. Use -Force to overwrite."
}

if (Test-Path -LiteralPath $stagingRoot) {
    Remove-Item -LiteralPath $stagingRoot -Recurse -Force
}

if (-not (Test-Path -LiteralPath $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir | Out-Null
}

New-Item -ItemType Directory -Path $stagingRoot | Out-Null

Copy-PackageFile "install.ps1"
Copy-PackageFile "README.md"
Copy-PackageFile "AGENTS.md"
Copy-PackageDirectory ".ai-guard" @("project-profile.md")
Copy-PackageDirectory "scripts"
Copy-PackageFile "docs\ai-coding-quality-playbook.md"
Copy-PackageFile "docs\codex-change-summary-template.md"
Copy-PackageFile "docs\codex-product-input-checklist.md"
Copy-PackageFile "docs\codex-review-checklist.md"
Copy-PackageFile "docs\codex-spec-gate-checklist.md"
Copy-PackageFile "docs\codex-task-input-template.md"
Copy-PackageFile "docs\ai-coding-developer-handbook.md"

if (Test-Path -LiteralPath $resolvedOutputPath) {
    Remove-Item -LiteralPath $resolvedOutputPath -Force
}

Compress-Archive -Path (Join-Path $stagingRoot "*") -DestinationPath $resolvedOutputPath -Force

Remove-Item -LiteralPath $stagingRoot -Recurse -Force
Write-Info "Created package: $resolvedOutputPath"
