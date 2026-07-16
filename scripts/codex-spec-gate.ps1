param(
    [string]$SpecPath = ".",
    [ValidateSet("auto", "generic", "openspec")]
    [string]$Standard = "auto",
    [ValidateSet("all", "product", "spec")]
    [string]$Gate = "all",
    [switch]$Strict,
    [switch]$OutputJson
)

$ErrorActionPreference = "Stop"

function Write-Info($Message) {
    if ($OutputJson) { return }
    Write-Host "[INFO] $Message"
}

function Write-Warn($Message) {
    if ($OutputJson) { return }
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Fail($Message) {
    if ($OutputJson) { return }
    Write-Host "[FAIL] $Message" -ForegroundColor Red
}

function New-SpecResult($Status, $BlockingReasons, $Warnings, $Evidence) {
    return [pscustomobject]@{
        schemaVersion = "1.0"
        gate = "spec"
        status = $Status
        blocking = @($BlockingReasons).Count -gt 0
        blockingReasons = @($BlockingReasons)
        warnings = @($Warnings)
        evidence = $Evidence
        suggestedActions = if (@($BlockingReasons).Count -gt 0) { @("Complete requirement/design/spec documents before coding.") } else { @() }
        startedAt = $script:StartedAt
        finishedAt = (Get-Date).ToString("o")
    }
}

function Get-MarkdownFiles($Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return @()
    }

    $item = Get-Item -LiteralPath $Path
    if (-not $item.PSIsContainer) {
        if ($item.Extension -in @(".md", ".markdown")) {
            return @($item)
        }
        return @()
    }

    return @(
        Get-ChildItem -LiteralPath $Path -Recurse -File |
            Where-Object { $_.Extension -in @(".md", ".markdown") }
    )
}

function Test-ContentHasAny($Content, [string[]]$Keywords) {
    foreach ($keyword in $Keywords) {
        if ($Content -like "*$keyword*") {
            return $true
        }
    }
    return $false
}

function Get-SpecStandard($Path) {
    if ($Standard -ne "auto") {
        return $Standard
    }

    if ((Test-Path -LiteralPath (Join-Path $Path "proposal.md")) -or
        (Test-Path -LiteralPath (Join-Path $Path "specs"))) {
        return "openspec"
    }

    $pathParts = (Resolve-Path -LiteralPath $Path).Path -split "\\|/"
    if ($pathParts -contains "openspec") {
        return "openspec"
    }

    return "generic"
}

function Test-OpenSpecAdapter($Path) {
    $issues = @()
    $requiredFiles = @("proposal.md", "design.md", "tasks.md")

    foreach ($file in $requiredFiles) {
        $filePath = Join-Path $Path $file
        if (-not (Test-Path -LiteralPath $filePath)) {
            Write-Fail "OpenSpec missing required file: $file"
            $issues += "OpenSpec missing required file: $file"
        }
    }

    $specsPath = Join-Path $Path "specs"
    if (-not (Test-Path -LiteralPath $specsPath)) {
        Write-Fail "OpenSpec missing specs directory."
        $issues += "OpenSpec missing specs directory."
    } else {
        $specFiles = Get-MarkdownFiles $specsPath
        if ($specFiles.Count -eq 0) {
            Write-Fail "OpenSpec specs directory has no markdown spec files."
            $issues += "OpenSpec specs directory has no markdown spec files."
        }
    }

    return $issues
}

function Test-StandardAdapter($Path, $DetectedStandard) {
    switch ($DetectedStandard) {
        "openspec" {
            Write-Info "Spec standard adapter: openspec"
            return Test-OpenSpecAdapter $Path
        }
        "generic" {
            Write-Info "Spec standard adapter: generic"
            return @()
        }
        default {
            Write-Warn "Unknown spec standard adapter: $DetectedStandard"
            return @()
        }
    }
}

function Test-Checks($Content, $Checks, $GateName) {
    $issues = @()
    foreach ($check in $Checks) {
        if (Test-ContentHasAny $Content $check.Keywords) {
            Write-Info "$GateName item passed: $($check.Name)"
        } else {
            Write-Warn "$GateName item missing or unclear: $($check.Name)"
            $issues += "$GateName item missing or unclear: $($check.Name)"
        }
    }
    return $issues
}

function Invoke-SpecGate($Path) {
    $fullPath = (Resolve-Path -LiteralPath $Path).Path
    Write-Info "Checking spec path: $fullPath"
    $detectedStandard = Get-SpecStandard $fullPath
    Write-Info "Spec standard: $detectedStandard"

    $markdownFiles = Get-MarkdownFiles $fullPath
    if ($markdownFiles.Count -eq 0) {
        $evidence = [pscustomobject]@{
            standard = $detectedStandard
            specPath = $fullPath
            checkedFiles = @()
            missingFiles = @()
            missingSections = @("No markdown spec, requirement, design, or architecture document found.")
        }
        return New-SpecResult "fail" @("No markdown spec, requirement, design, or architecture document found.") @() $evidence
    }

    Write-Info "Markdown files found: $($markdownFiles.Count)"
    $allContent = ($markdownFiles | ForEach-Object { Get-Content -Raw -Encoding UTF8 -LiteralPath $_.FullName }) -join "`n"

    $productChecks = @(
        @{
            Name = "requirement background"
            Keywords = @("business goal", "goal", "background", "why", "problem", "purpose", "业务目标", "需求背景", "背景", "问题", "目的")
        },
        @{
            Name = "change points"
            Keywords = @("change", "change point", "new", "modify", "delete", "requirement", "改动点", "变更点", "新增", "修改", "删除", "需求")
        },
        @{
            Name = "impact scope"
            Keywords = @("impact", "scope", "affected", "module", "page", "api", "影响范围", "范围", "模块", "页面", "接口")
        },
        @{
            Name = "expected result"
            Keywords = @("expected result", "expect", "result", "outcome", "期望结果", "预期结果", "结果")
        },
        @{
            Name = "constraints"
            Keywords = @("constraint", "limit", "out of scope", "non-goals", "boundary", "限制条件", "约束", "边界", "不做")
        },
        @{
            Name = "acceptance criteria"
            Keywords = @("acceptance", "acceptance criteria", "done", "验收标准", "验收条件", "完成标准")
        },
        @{
            Name = "test requirement"
            Keywords = @("test", "validation", "verify", "case", "测试要求", "测试", "验证", "用例")
        }
    )

    $specChecks = @(
        @{
            Name = "task breakdown"
            Keywords = @("task", "tasks", "todo", "implementation steps", "plan", "任务拆分", "任务", "步骤", "计划")
        },
        @{
            Name = "architecture or design"
            Keywords = @("design", "architecture", "solution", "flow", "dependency", "技术方案", "架构", "设计", "方案", "调用链", "依赖")
        },
        @{
            Name = "interface or data boundary"
            Keywords = @("api", "interface", "data", "field", "state", "permission", "接口", "数据", "字段", "状态", "权限", "异步", "事务")
        },
        @{
            Name = "risk control"
            Keywords = @("risk", "compatibility", "rollback", "gray", "migration", "风险", "兼容", "回滚", "灰度", "迁移")
        },
        @{
            Name = "test plan"
            Keywords = @("test", "validation", "verify", "case", "测试计划", "验证方案", "测试场景")
        }
    )

    $issues = @()
    if ($Gate -in @("all", "product")) {
        $issues += Test-Checks $allContent $productChecks "Product Input Gate"
    }

    if ($Gate -in @("all", "spec")) {
        $issues += Test-Checks $allContent $specChecks "Spec Gate"
    }

    $issues += Test-StandardAdapter $fullPath $detectedStandard

    $checkedFiles = @($markdownFiles | ForEach-Object { $_.FullName })
    $evidence = [pscustomobject]@{
        standard = $detectedStandard
        specPath = $fullPath
        checkedFiles = @($checkedFiles)
        missingFiles = @($issues | Where-Object { $_ -like "*missing required file*" -or $_ -like "*missing specs directory*" })
        missingSections = @($issues | Where-Object { $_ -like "*missing or unclear*" -or $_ -like "*No markdown*" })
    }

    if ($issues.Count -gt 0 -and $Strict) {
        Write-Fail "Spec Gate failed. Complete requirement/design/spec documents before coding."
        return New-SpecResult "fail" $issues @() $evidence
    }

    if ($Strict) {
        Write-Info "Spec Gate passed in strict mode."
    } else {
        Write-Info "Spec Gate completed. Resolve warnings when they affect scope or acceptance."
    }
    $status = if ($issues.Count -gt 0) { "warn" } else { "pass" }
    return New-SpecResult $status @() $warnings $evidence
}

$script:StartedAt = (Get-Date).ToString("o")
$resolvedSpecPath = (Resolve-Path -LiteralPath $SpecPath).Path
$result = Invoke-SpecGate $resolvedSpecPath

if ($OutputJson) { $result | ConvertTo-Json -Depth 8 }
if ($result.status -eq "fail") { exit 1 }
exit 0
