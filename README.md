# Tran AI Guard

Tran AI Guard 是一套面向团队的 AI Coding 质量门禁。它把需求输入、技术规格、改动边界、接口契约、测试选择、运行记录沉淀成可复用流程，并提供 Codex、Claude Code、Cursor、OpenCode、CI 和 Git hook 的统一接入方式。

当前推荐分发方式是本地 ZIP：先验证效果，再考虑 npm / npx 等发布方式。

## 快速安装

维护者在本目录生成 ZIP：

```powershell
.\scripts\build-ai-guard-zip.ps1 -Force
```

产物：

```text
dist/tran-ai-guard.zip
```

团队成员解压 ZIP 后执行：

```powershell
.\install.ps1 -TargetPath E:\your-project -Tools codex
```

多工具团队：

```powershell
.\install.ps1 -TargetPath E:\your-project -Tools codex,claude,cursor,opencode,ci-github
```

默认不覆盖目标项目已有同名文件。确认要覆盖时加 `-Force`。

安装后先做诊断：

```powershell
.\scripts\ai-guard-doctor.ps1 -ProjectPath E:\your-project
```

也可以在 Codex 中执行：

```text
/tran:doctor
```

## 新增能力

- **Doctor 诊断**：检查安装完整性、配置合法性、Git 仓库、项目画像、CI、hook 和测试命令准备情况，并输出 Git diff 证据可用性。
- **Config Validate**：校验 `.ai-guard/config.yml` 的关键字段、重复顶层配置块、风险等级、布尔值、阈值和 gate policy。
- **Rollout Mode**：支持 `observe` / `warn` / `block` 三阶段推广，试运行可记录问题但不阻断。
- **Stage 生命周期**：支持 `full`/`preCode`/`inCode`/`postCode`/`reGate`/`ci` 六种 Stage，按开发生命周期选择合适 Gate 组合。
- **Exception Gate**：L4 或高风险绕过场景必须提供 approved exception，记录审批人、风险、补偿动作和截止日期。
- **Metrics**：聚合运行记录，统计通过/失败、风险等级、触发来源、阻断 gate 和阻断原因。
- **Test Matrix**：支持按项目路径或模块配置测试命令，命中后优先于通用语言规则。
- **Context Plan Gate**：开发前必须提交 `.ai-guard/context-plan.md`，说明当前逻辑、计划修改文件及验证场景。
- **Delivery Gate**：开发完成后必须提交 `.ai-guard/delivery-summary.md`，说明修改内容、影响范围和测试结果。
- **Config-driven Gate Policy**：`.ai-guard/config.yml` 的 `gatePolicy` 段按 L1-L4 定义每个等级启用哪些 Gate。
- **中文文档支持**：Spec Gate 识别中文关键字段，中文需求和技术方案也可以通过检查。
- **编码规范集成**：执行 `/tran:standards` 生成项目专属编码规范和代码范例，Change Gate 会检查交付摘要是否逐条对照 MUST 规则。
- **冒烟测试**：`tests/run-ai-guard-smoke-tests.ps1` 覆盖回归场景，脚本改动后必须运行。

## 安装后怎么用

进入目标项目，用 Codex 执行：

```text
/tran:init
```

检查安装和配置：

```text
/tran:doctor
```

如果要安装 Git pre-commit hard gate：

```text
/tran:init . --hook
```

日常开发时直接告诉 AI：

```text
按 AI Coding Guard 流程开发。
需求文档：...
原型：...
技术方案：...
本次允许修改范围：...
验收标准：...
测试要求：...
限制：不跨模块、不新增依赖、不做无关重构。
```

Codex 会按 `AGENTS.md` 和 `.codex/prompts/tran-*.md` 执行 Product Input Gate、Spec Gate、代码阅读、改动计划、开发、提交前检查和最终交付。`-Tools opencode` 则会按 OpenCode 官方项目入口布局安装 `AGENTS.md`、`opencode.jsonc`、`.ai-guard/opencode/AI_CODING_GUARD.md` 以及 `.opencode/commands/*.md`。

## 常用命令

| 操作 | Codex 命令 |
| --- | --- |
| 初始化项目画像 | `/tran:init` |
| 诊断安装和配置 | `/tran:doctor` |
| 初始化并安装 Git hook | `/tran:init . --hook` |
| 对话生成规范文档 | `/tran:doc requirement <change-id>` |
| 执行统一 hard gate（全量） | `/tran:run L2` |
| 编码前检查 | `/tran:run preCode L2` |
| 编码后检查 | `/tran:run postCode L2` |
| 范围扩大时重评估 | `/tran:run reGate` |
| CI 检查 | `/tran:run ci L3` |
| 检查需求和规格 | `/tran:spec .\docs` |
| 检查改动边界 | `/tran:change` |
| 自动选择测试 | `/tran:select` |
| 接口契约检查 | `/tran:contract` |
| 测试门禁 | `/tran:test mvn test` |
| 例外审批校验 | `.\scripts\ai-exception-gate.ps1 -RepoPath . -Strict` |
| 上传团队记录 | `/tran:submit <team-hub-path>` |
| 生成编码规范 | `/tran:standards` |
| 汇总运行指标 | `/tran:metrics` |
| 生成规则进化建议 | `/tran:evolve` |

底层统一入口：

```powershell
.\scripts\tran-guard-check.ps1 -Stage preCode -Level L2 -RepoPath . -SpecPath .\docs -Standard auto
```

`Stage` 控制生命周期阶段执行哪些 Gate，`Level` 控制风险等级和严格度。不传 `-Stage` 时默认为 `full`，保持向后兼容。

试运行阶段可以临时使用 warn 模式：

```powershell
.\scripts\tran-guard-check.ps1 -RepoPath . -SpecPath .\docs -EnforcementMode warn
```

CI 和 Git hook 应使用这个入口；AI 工具只是触发者，不是唯一保障。

## 更多说明

- 团队使用手册：`.ai-guard/TEAM_USAGE_GUIDE.md`
- 规则说明：`.ai-guard/README.md`
- 风险等级：`.ai-guard/risk-levels.md`



