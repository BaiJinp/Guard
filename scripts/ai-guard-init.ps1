param(
    [string]$ProjectPath = ".",
    [int]$MaxDepth = 4,
    [int]$MaxFiles = 80,
    [switch]$InstallGitHook,
    [switch]$Force
)

$ErrorActionPreference = "Stop"

function Write-Info($Message) {
    Write-Host "[INFO] $Message"
}

function Get-RelativePath($BasePath, $FullPath) {
    $baseUri = [System.Uri]((Resolve-Path -LiteralPath $BasePath).Path.TrimEnd('\') + '\')
    $fullUri = [System.Uri]((Resolve-Path -LiteralPath $FullPath).Path)
    return [System.Uri]::UnescapeDataString($baseUri.MakeRelativeUri($fullUri).ToString()).Replace('/', '\')
}

function Test-SkippedPath($Path) {
    return $Path -match '\\\.git(\\|$)|\\\.tmp(\\|$)|\\\.ai-guard\\runs(\\|$)|\\node_modules(\\|$)|\\dist(\\|$)|\\target(\\|$)|\\\.idea(\\|$)|\\\.vscode(\\|$)'
}

function Get-Depth($Root, $Path) {
    $relative = Get-RelativePath $Root $Path
    if ([string]::IsNullOrWhiteSpace($relative)) { return 0 }
    return ($relative -split '\\').Count
}

function Get-LimitedFiles($Root, [string[]]$Names, [string[]]$Extensions, [int]$Limit, [int]$DepthLimit) {
    $items = @()
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue((Get-Item -LiteralPath $Root))

    while ($queue.Count -gt 0 -and $items.Count -lt $Limit) {
        $current = $queue.Dequeue()
        if (Test-SkippedPath $current.FullName) { continue }
        if ((Get-Depth $Root $current.FullName) -gt $DepthLimit) { continue }

        foreach ($child in Get-ChildItem -LiteralPath $current.FullName -Force -ErrorAction SilentlyContinue) {
            if (Test-SkippedPath $child.FullName) { continue }
            if ($child.PSIsContainer) {
                $queue.Enqueue($child)
                continue
            }

            $nameMatched = $Names.Count -gt 0 -and $Names -contains $child.Name
            $extMatched = $Extensions.Count -gt 0 -and $Extensions -contains $child.Extension
            if ($nameMatched -or $extMatched) {
                $items += $child
                if ($items.Count -ge $Limit) { break }
            }
        }
    }

    return @($items)
}

function Get-LimitedDirs($Root, [string[]]$Names, [int]$Limit, [int]$DepthLimit) {
    $items = @()
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue((Get-Item -LiteralPath $Root))

    while ($queue.Count -gt 0 -and $items.Count -lt $Limit) {
        $current = $queue.Dequeue()
        if (Test-SkippedPath $current.FullName) { continue }
        if ((Get-Depth $Root $current.FullName) -gt $DepthLimit) { continue }

        foreach ($child in Get-ChildItem -LiteralPath $current.FullName -Directory -Force -ErrorAction SilentlyContinue) {
            if (Test-SkippedPath $child.FullName) { continue }
            if ($Names -contains $child.Name) {
                $items += $child
                if ($items.Count -ge $Limit) { break }
            }
            $queue.Enqueue($child)
        }
    }

    return @($items)
}

function Test-GitRepository($Path) {
    $gitPath = Join-Path $Path ".git"
    if (Test-Path -LiteralPath $gitPath -PathType Container) { return $true }
    if (Test-Path -LiteralPath $gitPath -PathType Leaf) { return $true }
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        git -C $Path rev-parse --git-dir *> $null
        return $LASTEXITCODE -eq 0
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Get-GitDirectory($Path) {
    $gitPath = Join-Path $Path ".git"
    if (Test-Path -LiteralPath $gitPath -PathType Container) { return $gitPath }
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $gitDir = git -C $Path rev-parse --git-dir 2>$null
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($gitDir)) {
            if ([System.IO.Path]::IsPathRooted($gitDir)) { return $gitDir }
            return (Join-Path $Path $gitDir)
        }
    } finally {
        $ErrorActionPreference = $previous
    }
    return ""
}

function Get-DetectedGitRepositories($Root) {
    $repos = @()
    if (Test-GitRepository $Root) {
        $repos += (Resolve-Path -LiteralPath $Root).Path
    }
    foreach ($child in Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction SilentlyContinue) {
        $childGitPath = Join-Path $child.FullName ".git"
        if ((Test-Path -LiteralPath $childGitPath -PathType Container) -or
            (Test-Path -LiteralPath $childGitPath -PathType Leaf) -or
            (Test-GitRepository $child.FullName)) {
            $repos += $child.FullName
        }
    }
    return @($repos | Sort-Object -Unique)
}

function Install-PreCommitHook($RepoRoot, $ProjectRoot, [bool]$Overwrite) {
    $gitDir = Get-GitDirectory $RepoRoot
    if ([string]::IsNullOrWhiteSpace($gitDir)) {
        Write-Info "Skip hook, Git directory not found: $RepoRoot"
        return
    }

    $hooksDir = Join-Path $gitDir "hooks"
    if (-not (Test-Path -LiteralPath $hooksDir)) {
        New-Item -ItemType Directory -Path $hooksDir | Out-Null
    }

    $hookPath = Join-Path $hooksDir "pre-commit"
    if ((Test-Path -LiteralPath $hookPath) -and -not $Overwrite) {
        Write-Info "Pre-commit hook already exists, skip: $hookPath"
        Write-Info "Use -Force to overwrite."
        return
    }

    $relativeRepo = Get-RelativePath $ProjectRoot $RepoRoot
    if ([string]::IsNullOrWhiteSpace($relativeRepo)) { $relativeRepo = "." }
    $hookLines = @(
        "#!/bin/sh",
        "powershell.exe -ExecutionPolicy Bypass -File `"$ProjectRoot\.ai-guard\templates\pre-commit-ai-guard.ps1`" -RepoPath `"$RepoRoot`" -SpecPath `"$ProjectRoot\docs`"",
        "exit $?"
    )
    $hookLines | Set-Content -LiteralPath $hookPath -Encoding ASCII
    Write-Info "Pre-commit hook installed for ${relativeRepo}: $hookPath"
}

$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$guardDir = Join-Path $root ".ai-guard"
if (-not (Test-Path -LiteralPath $guardDir)) {
    New-Item -ItemType Directory -Path $guardDir | Out-Null
}

$profilePath = Join-Path $guardDir "project-profile.md"
if ((Test-Path -LiteralPath $profilePath) -and -not $Force) {
    Write-Info "Project profile already exists: $profilePath"
    Write-Info "Use -Force to regenerate."
    exit 0
}

Write-Info "Scanning project: $root"
Write-Info "MaxDepth: $MaxDepth, MaxFiles: $MaxFiles"

$buildNames = @("pom.xml", "build.gradle", "settings.gradle", "package.json", "pnpm-lock.yaml", "yarn.lock", "package-lock.json", "vue.config.js", "vite.config.js", "tsconfig.json")
$foundBuildFiles = Get-LimitedFiles $root $buildNames @() $MaxFiles $MaxDepth
$docDirs = Get-LimitedDirs $root @("docs", "doc", "prd", "openspec", "specs", "design") 50 $MaxDepth
$markdownFiles = Get-LimitedFiles $root @("AGENTS.md", "CLAUDE.md", "README.md") @(".md", ".markdown") $MaxFiles $MaxDepth
$sourceFiles = Get-LimitedFiles $root @() @(".java", ".vue", ".js", ".ts", ".xml", ".sql") $MaxFiles $MaxDepth
$repoDirs = Get-DetectedGitRepositories $root

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("# AI Guard Project Profile")
$lines.Add("")
$lines.Add("Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
$lines.Add("Project root: $root")
$lines.Add("Scan depth: $MaxDepth")
$lines.Add("")
$lines.Add("## Git Repositories")
if ($repoDirs.Count -eq 0) { $lines.Add("- None detected") } else { foreach ($dir in $repoDirs) { $lines.Add("- $(Get-RelativePath $root $dir)") } }
$lines.Add("")
$lines.Add("## Build / Config Files")
if ($foundBuildFiles.Count -eq 0) { $lines.Add("- None detected") } else { foreach ($file in $foundBuildFiles) { $lines.Add("- $(Get-RelativePath $root $file.FullName)") } }
$lines.Add("")
$lines.Add("## Documentation Directories")
if ($docDirs.Count -eq 0) { $lines.Add("- None detected") } else { foreach ($dir in $docDirs) { $lines.Add("- $(Get-RelativePath $root $dir.FullName)") } }
$lines.Add("")
$lines.Add("## Key Markdown / Agent Files")
if ($markdownFiles.Count -eq 0) { $lines.Add("- None detected") } else { foreach ($file in $markdownFiles) { $lines.Add("- $(Get-RelativePath $root $file.FullName)") } }
$lines.Add("")
$lines.Add("## Source File Sample")
if ($sourceFiles.Count -eq 0) { $lines.Add("- None detected") } else { foreach ($file in $sourceFiles) { $lines.Add("- $(Get-RelativePath $root $file.FullName)") } }
$lines.Add("")
$lines.Add("## Recommended Next Steps")
$lines.Add("")
$lines.Add("- Confirm project modules and ownership.")
$lines.Add("- Confirm default risk level and standard adapter.")
$lines.Add("- Add module-specific knowledge cards under .ai-guard/knowledge/ if needed.")
$lines.Add("- Configure test commands in run records or project docs.")

Set-Content -LiteralPath $profilePath -Value $lines -Encoding UTF8
Write-Info "Project profile generated: $profilePath"

if ($InstallGitHook) {
    if ($repoDirs.Count -eq 0) {
        Write-Info "No Git repositories detected, skip pre-commit hook install."
    } else {
        foreach ($repo in $repoDirs) {
            Install-PreCommitHook $repo $root $Force.IsPresent
        }
    }
}
