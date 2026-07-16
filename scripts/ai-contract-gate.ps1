param(
    [string]$RepoPath = ".",
    [string[]]$ContractFiles = @("openapi.json", "swagger.json", "openapi.yaml", "openapi.yml"),
    [switch]$Staged,
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"
$startedAt = (Get-Date).ToString("o")

function Write-Info($Message) { if (-not $OutputJson) { Write-Host "[INFO] $Message" } }
function Write-Warn($Message) { if (-not $OutputJson) { Write-Host "[WARN] $Message" -ForegroundColor Yellow } }
function Write-Fail($Message) { if (-not $OutputJson) { Write-Host "[FAIL] $Message" -ForegroundColor Red } }

function New-ContractResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "contract"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Update contract files or add an exception record.") } else { @() }
        startedAt = $startedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Test-GitRepo($Path) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        git -C $Path rev-parse --is-inside-work-tree *> $null
        return $LASTEXITCODE -eq 0
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Test-GitUsable($Path) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = git -C $Path status --short 2>&1
        if ($LASTEXITCODE -eq 0) { return $true }
    } finally {
        $ErrorActionPreference = $previous
    }

    Write-Fail "Git status failed for repository: $Path"
    if (-not $OutputJson) { $output | ForEach-Object { Write-Host "  $_" } }
    return $false
}

function Get-ChangedFiles($Path, [bool]$OnlyStaged) {
    if ($OnlyStaged) {
        $files = git -C $Path diff --cached --name-only
    } else {
        $files = @(git -C $Path diff --name-only)
        $files += @(git -C $Path diff --cached --name-only)
        $files += @(git -C $Path ls-files --others --exclude-standard)
    }
    return @($files | Where-Object { $_ -and $_.Trim() } | Sort-Object -Unique)
}

function Test-ApiLikeChange($File) {
    $path = $File.Replace("\", "/")
    return (
        $path -match "/api/" -or
        $path -match "Controller\.java$" -or
        $path -match "(DTO|VO|Request|Response)\.java$" -or
        $path -match "openapi\.(json|ya?ml)$" -or
        $path -match "swagger\.json$"
    )
}

function Get-OpenApiOperations($JsonText) {
    $operations = @()
    if ([string]::IsNullOrWhiteSpace($JsonText)) { return $operations }
    try {
        $doc = $JsonText | ConvertFrom-Json
    } catch {
        return $operations
    }
    if ($null -eq $doc.paths) { return $operations }

    $httpMethods = @("get", "put", "post", "delete", "patch", "head", "options", "trace")
    foreach ($pathProperty in $doc.paths.PSObject.Properties) {
        foreach ($methodProperty in $pathProperty.Value.PSObject.Properties) {
            $method = $methodProperty.Name.ToLowerInvariant()
            if ($httpMethods -contains $method) {
                $operations += "$($pathProperty.Name) $method"
            }
        }
    }
    return @($operations | Sort-Object -Unique)
}

function Get-HeadFileText($RepoPath, $RelativePath) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $text = git -C $RepoPath show "HEAD:$($RelativePath.Replace('\', '/'))" 2>$null
        if ($LASTEXITCODE -ne 0) { return "" }
        return ($text | Out-String)
    } finally {
        $ErrorActionPreference = $previous
    }
}

function Get-OpenApiBreakingChanges($RepoPath, $ContractPaths) {
    $breaking = @()
    foreach ($contractPath in $ContractPaths) {
        $normalized = $contractPath.Replace("\", "/")
        if ($normalized -notmatch "(^|/)(openapi|swagger)\.json$") { continue }

        $oldText = Get-HeadFileText $RepoPath $normalized
        $newPath = Join-Path $RepoPath $contractPath
        if ([string]::IsNullOrWhiteSpace($oldText) -or -not (Test-Path -LiteralPath $newPath)) { continue }

        $newText = Get-Content -LiteralPath $newPath -Raw -Encoding UTF8
        $oldOperations = Get-OpenApiOperations $oldText
        $newOperations = Get-OpenApiOperations $newText

        # Check removed operations
        foreach ($operation in $oldOperations) {
            if ($newOperations -notcontains $operation) {
                $breaking += [pscustomobject]@{
                    file = $contractPath
                    type = "removed-operation"
                    operation = $operation
                }
            }
        }

        # Check added required parameters
        try {
            $oldDoc = $oldText | ConvertFrom-Json
            $newDoc = $newText | ConvertFrom-Json
        } catch { continue }

        if ($null -ne $oldDoc.paths -and $null -ne $newDoc.paths) {
            $httpMethods = @("get", "put", "post", "delete", "patch", "head", "options", "trace")
            foreach ($pathProperty in $newDoc.paths.PSObject.Properties) {
                $pathName = $pathProperty.Name
                $oldPathObj = $oldDoc.paths.PSObject.Properties | Where-Object { $_.Name -eq $pathName }
                if ($null -eq $oldPathObj) { continue }
                foreach ($methodProperty in $pathProperty.Value.PSObject.Properties) {
                    $method = $methodProperty.Name.ToLowerInvariant()
                    if ($httpMethods -notcontains $method) { continue }
                    $oldMethodObj = $oldPathObj.Value.PSObject.Properties | Where-Object { $_.Name -eq $method }
                    if ($null -eq $oldMethodObj) { continue }
                    $oldMethodObj = $oldMethodObj.Value
                    $newParams = @($methodProperty.Value.parameters)
                    $oldParams = @($oldMethodObj.parameters)
                    $oldParamNames = @($oldParams | ForEach-Object { "$($_.name)|$($_.in)" })
                    foreach ($param in $newParams) {
                        $paramKey = "$($param.name)|$($param.in)"
                        if ($oldParamNames -notcontains $paramKey -and $param.required -eq $true) {
                            $breaking += [pscustomobject]@{
                                file = $contractPath
                                type = "added-required-parameter"
                                operation = "$pathName $method"
                                parameter = $param.name
                                location = $param.in
                            }
                        }
                    }
                }
            }
        }
    }
    return @($breaking)
}

function Invoke-ContractGate($Path) {
    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    Write-Info "Checking contract gate for: $fullPath"

    $blockingReasons = @()
    $warnings = @()

    if (-not (Test-GitUsable $fullPath)) {
        $blockingReasons += "Git status failed for repository: $fullPath"
        return New-ContractResult "fail" $blockingReasons $warnings ([pscustomobject]@{
            repoPath = $fullPath
            apiLikeFiles = @()
            contractFiles = @()
            changedContractFiles = @()
        })
    }

    $changedFiles = Get-ChangedFiles $fullPath $Staged.IsPresent
    $apiChanges = @($changedFiles | Where-Object { Test-ApiLikeChange $_ })

    $trackedFiles = @(git -C $fullPath ls-files)
    $foundContractPaths = @(
        $trackedFiles | Where-Object {
            $file = $_
            $ContractFiles | Where-Object { $file -like "*$_" }
        } | Sort-Object -Unique
    )
    $changedContract = @($apiChanges | Where-Object {
        $file = $_
        $ContractFiles | Where-Object { $file -like "*$_" }
    })

    if ($apiChanges.Count -eq 0) {
        Write-Info "No API-like changes detected."
        return New-ContractResult "pass" @() @() ([pscustomobject]@{
            repoPath = $fullPath
            apiLikeFiles = @()
            contractFiles = @($foundContractPaths)
            changedContractFiles = @()
        })
    }

    Write-Warn "API-like changes detected."

    if ($foundContractPaths.Count -eq 0) {
        $message = "API-like changes detected, but no contract file found."
        if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
    } elseif ($changedContract.Count -eq 0) {
        $message = "API-like code changed, but no contract file changed."
        if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
    }

    $breakingChanges = @(Get-OpenApiBreakingChanges $fullPath $changedContract)
    if ($breakingChanges.Count -gt 0) {
        $message = "OpenAPI breaking changes detected: $(@($breakingChanges | ForEach-Object { "$($_.operation) removed from $($_.file)" }) -join '; ')"
        if ($Strict) { $blockingReasons += $message } else { $warnings += $message }
    }

    $evidence = [pscustomobject]@{
        repoPath = $fullPath
        apiLikeFiles = @($apiChanges)
        contractFiles = @($foundContractPaths)
        changedContractFiles = @($changedContract)
        openApiBreakingChanges = @($breakingChanges)
    }

    if ($blockingReasons.Count -gt 0) {
        Write-Fail "Contract Gate failed in strict mode."
        return New-ContractResult "fail" $blockingReasons $warnings $evidence
    }

    $status = if ($warnings.Count -gt 0) { "warn" } else { "pass" }
    return New-ContractResult $status @() $warnings $evidence
}

$resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path
if (Test-GitRepo $resolvedRepoPath) {
    $result = Invoke-ContractGate $resolvedRepoPath
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
    if ($result.status -eq "fail") { exit 1 }
    exit 0
}

$childRepos = @(
    Get-ChildItem -LiteralPath $resolvedRepoPath -Directory -Force |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ".git") }
)

if ($childRepos.Count -eq 0) {
    $result = New-ContractResult "fail" @("No Git repository found at '$resolvedRepoPath' or its first-level child directories.") @() ([pscustomobject]@{
        repoPath = $resolvedRepoPath
        apiLikeFiles = @()
        contractFiles = @()
        changedContractFiles = @()
    })
    if ($OutputJson) { $result | ConvertTo-Json -Depth 8 } else { Write-Fail $result.blockingReasons[0] }
    exit 1
}

$results = @($childRepos | ForEach-Object { Invoke-ContractGate $_.FullName })
$exitCode = if (@($results | Where-Object { $_.status -eq "fail" }).Count -gt 0) { 1 } else { 0 }
$final = [pscustomobject]@{
    schemaVersion = "1.0"
    gate = "contract"
    status = if ($exitCode -ne 0) { "fail" } elseif (@($results | Where-Object { $_.status -eq "warn" }).Count -gt 0) { "warn" } else { "pass" }
    blocking = $exitCode -ne 0
    blockingReasons = @($results | ForEach-Object { $_.blockingReasons } | Where-Object { $_ } | Sort-Object -Unique)
    warnings = @($results | ForEach-Object { $_.warnings } | Where-Object { $_ } | Sort-Object -Unique)
    evidence = [pscustomobject]@{
        repoPath = $resolvedRepoPath
        repositories = @($results)
        apiLikeFiles = @($results | ForEach-Object { $_.evidence.apiLikeFiles } | Where-Object { $_ } | Sort-Object -Unique)
        contractFiles = @($results | ForEach-Object { $_.evidence.contractFiles } | Where-Object { $_ } | Sort-Object -Unique)
        changedContractFiles = @($results | ForEach-Object { $_.evidence.changedContractFiles } | Where-Object { $_ } | Sort-Object -Unique)
    }
    suggestedActions = if ($exitCode -ne 0) { @("Update contract files or add an exception record.") } else { @() }
    startedAt = $startedAt
    finishedAt = (Get-Date).ToString("o")
}

if ($OutputJson) { $final | ConvertTo-Json -Depth 10 }
exit $exitCode
