# IPM Codex 固定开发流程

本文件是 Codex 在 `E:\WorkTree\ipm` 工作区的入口规则。所有任务都必须先遵守本文件，再遵守子仓库或模块内的 `AGENTS.md`。

## 优先级

1. 用户当前明确要求。
2. 当前文件所在子仓库的 `AGENTS.md`。
3. 本文件的 Codex 固定开发流程。
4. `.ai-guard/coding-standards.md` 中的编码规范（MUST 级规则与第 3 条同等优先级）。
5. `docs/ai-coding-quality-playbook.md` 中的团队通用方法。

如规则冲突，以更具体、更靠近修改文件的规则为准；但不得违反用户明确限制。

## 固定流程

### 文档生成技能

当用户要求梳理需求、生成 PRD、补充产品输入、生成技术方案、梳理架构设计、拆分开发任务，或 Product Input Gate / Spec Gate 因文档不完整而阻断时，Codex 应优先使用 `.ai-guard/skills/` 中的对话式文档生成技能：

- `tran-requirement-spec`：通过对话生成符合 Product Input Gate 的需求文档，默认输出到 `docs/requirements/<change-id>.md`。
- `tran-tech-spec`：通过对话生成符合 Spec Gate 的技术规格文档，默认输出到 `docs/specs/<change-id>.md`。
- `tran-task-plan`：基于需求和技术规格生成任务拆分文档，默认输出到 `docs/tasks/<change-id>.md`。

使用这些技能时必须遵守：

- 先读项目画像、现有文档、用户指定材料和相关模块说明。
- 一次只问一个关键问题，优先给出可选项和推荐判断。
- 在写入文档前先给出简短大纲并获得用户确认。
- 写入文档后自检是否存在空章节、占位符、冲突、边界不清或不可验证验收标准。
- 文档未准备好时，不得进入代码开发。

### 0. Product Input Gate

涉及需求开发、缺陷修复、接口变更、数据结构变更、流程变更、架构调整时，Codex 必须先检查产品经理提供的原型、需求文档、补充说明是否符合规范。Product Input Gate 未通过时，不得编辑代码。

Codex 必须优先查找并阅读：

- 用户指定的原型、需求文档、设计文档、架构文档、技术方案。
- 当前团队使用的规范目录，例如 OpenSpec、ADR、RFC、PRD 或内部技术方案目录。
- 如果存在 `.ai-guard/project-profile.md`，必须优先阅读项目画像。
- 模块 README、历史设计文档、相关接口说明。
- `.ai-guard/knowledge/` 中的反模式库、责任矩阵和模块经验。

Product Input Gate 必须检查：

- 需求背景是否清晰。
- 改动点是否清晰。
- 影响范围是否清晰。
- 期望结果是否清晰。
- 限制条件是否清晰。
- 验收标准是否清晰且可验证。
- 测试要求是否清晰。
- 原型和需求文档是否一致。

如果 Product Input Gate 不通过，Codex 必须输出阻断原因和需要补充的问题，不得写代码。

### 1. Spec Gate

Product Input Gate 通过后，Codex 必须继续检查技术规格、任务拆分和架构设计是否足够支撑开发。

Spec Gate 必须检查：

- 任务拆分是否合理，是否能覆盖需求文档要求。
- 任务之间是否有清晰顺序和依赖关系。
- 架构设计是否合理，是否符合现有模块边界。
- 调用链、上下游、数据流是否清晰。
- 接口、数据、权限、状态、异步任务影响是否清晰。
- 风险、兼容性、回滚或灰度策略是否清晰。
- 测试场景是否能覆盖任务拆分和验收标准。
- 如果使用特定规范，规范要求的关键文档、章节和任务拆分是否完整且互相一致。

如果 Spec Gate 不通过，Codex 必须输出阻断原因和需要补充的问题，不得写代码。

涉及代码改动前，应优先运行：

```powershell
.\scripts\codex-spec-gate.ps1
```

如有明确 OpenSpec 变更目录：

```powershell
.\scripts\codex-spec-gate.ps1 -SpecPath .\ipm-ui\openspec\changes\<change-id> -Standard openspec
```

如果未指定规范，使用默认 `auto` 模式；Codex 应按目录和文件自动选择通用检查或规范适配器。

### 2. 任务澄清

Codex 在编辑代码前必须先确认任务边界：

- 业务目标：这次改动要解决什么业务问题。
- 修改范围：只允许改哪些模块、文件或接口。
- 验收标准：什么现象代表改动完成。
- 限制条件：不做哪些事项，例如不跨模块、不重构、不新增依赖。

用户已经给出明确信息时，不重复追问；可以通过读代码确认时，优先读代码。

### 3. 代码阅读

Codex 在编辑代码前必须说明修改原因，并完成以下动作：

- 读取相关入口、调用方和同模块类似实现。
- 说明当前逻辑如何工作。
- 说明问题或需求为什么需要修改这些位置。
- 列出计划修改的文件或目录。
- 明确本次不做的事项，例如不重构、不跨模块、不新增依赖。

如果需求不清晰，优先通过阅读代码确认；仍无法确认时再向用户提问。

如果 `.ai-guard/coding-standards.md` 存在，Codex 还必须：

- 读取其中与本次改动模块相关的所有 MUST 级规则。
- 读取 `.ai-guard/code-exemplars.md` 中与本次改动类型对应的范例（如 Controller、Service、前端组件）。
- 在改动计划中说明：本次改动涉及哪些 MUST 规则，计划如何遵守。

如果 coding-standards.md 不存在且当前任务涉及代码改动（L1 及以上），Codex 应建议用户先运行 `/tran:standards` 生成规范，或在交付中明确说明"本次改动未对照项目编码规范，原因是规范文档尚未生成"。

### 4. 改动计划

开始编辑前，Codex 必须给出简短计划：

- 准备修改的文件。
- 每个文件的修改原因。
- 预计不触碰的模块或风险点。
- 是否需要运行测试、构建或本地检查。

如果实施过程中发现必须新增文件或扩大范围，先说明原因，再继续。

### 5. 修改中

Codex 必须保持最小改动：

- 只修改计划内或经上下文证明必须修改的文件。
- 不做无关重构。
- 不删除已有业务逻辑。
- 不跨模块修改，除非用户明确要求。
- 不新增依赖，除非用户明确要求。
- 不提交 Git。
- 不用大面积格式化制造 Review 噪音。
- 新增代码的结构、命名、错误处理和数据对象用法，必须与 `.ai-guard/code-exemplars.md` 中的对应范例保持一致；如有合理原因需要偏离，必须在交付中说明。

### 6. 提交前检查

代码开发完成后、提交代码之前，Codex 必须检查：

- 单元测试或相关自动化测试是否通过；未运行必须说明原因。
- 是否已经根据改动文件执行或说明自动测试选择结果。
- 改动是否符合需求文档、原型和验收标准。
- 改动是否符合任务拆分和架构设计。
- 改动是否超过边界。
- 是否存在无关重构、无关格式化、跨模块修改。
- 是否涉及高风险文件或公共能力。
- 如果涉及接口、DTO、前端 API 调用、OpenAPI / Swagger，必须执行接口契约检查或说明人工兼容性结论。
- 如果 `.ai-guard/coding-standards.md` 存在，逐条对照所有 MUST 级规则，确认本次改动没有违反任何一条；如有违反，必须说明原因并获得用户确认后方可继续。

### 7. 修改后

Codex 完成改动和提交前检查后必须自检并输出：

- 修改说明：改了什么，为什么这样改。
- 影响范围：影响哪些模块、接口、页面、任务或数据。
- 测试建议：建议验证哪些正常、异常和边界场景。
- 未执行项：没有运行的测试、构建或检查必须说明。

如涉及代码改动，应优先运行：

```powershell
.\scripts\codex-change-guard.ps1
```

如果当前目录不是 Git 仓库，脚本会尝试检查当前目录下包含 `.git` 的一级子目录。

如涉及接口契约改动，应优先运行：

```powershell
.\scripts\ai-contract-gate.ps1
```

如需要选择测试命令，应优先运行：

```powershell
.\scripts\ai-test-select.ps1
```

如本次任务需要团队留痕，应创建或更新 `.ai-guard/runs/` 下的 run record；如果产生 Review 问题，应按 `.ai-guard/review-findings/REVIEW_FINDING_TEMPLATE.md` 记录，后续通过 `.\scripts\ai-guard-evolve.ps1` 生成规则改进建议。

## 可读性质量门禁

Codex 完成代码修改后，必须按以下维度自检；发现问题应先修正，再交付：

- 业务表达：变量名、方法名、条件判断是否能表达业务含义。
- 改动范围：是否只改必要文件，是否存在无关格式化、批量 import、跨模块改动。
- 稳定性：是否改变事务、权限、状态、过滤条件、异常处理或异步上下文。
- 可维护性：是否过度抽象，是否新增只有一个调用方的复杂工具类，是否把简单逻辑拆得过碎。
- 测试性：是否能明确给出验证路径，是否覆盖正常、异常和边界场景。
- 规范一致性：新增代码是否与 `.ai-guard/code-exemplars.md` 中的对应范例在结构、命名、错误处理上保持一致。

## 高风险改动

以下改动必须在修改前单独说明原因：

- 修改 `pom.xml`、`package.json`、lock 文件。
- 修改 CI、发布、部署、鉴权、网关、拦截器、全局配置。
- 修改公共工具类、公共组件、公共请求封装。
- 一次改动多个业务模块。
- 改动文件数量明显超过需求范围。

## 复用模板

- 需求输入模板：`docs/codex-task-input-template.md`
- 需求文档生成技能：`.ai-guard/skills/tran-requirement-spec/SKILL.md`
- 技术规格生成技能：`.ai-guard/skills/tran-tech-spec/SKILL.md`
- 任务拆分生成技能：`.ai-guard/skills/tran-task-plan/SKILL.md`
- 风险等级说明：`.ai-guard/risk-levels.md`
- Product Input Gate 清单：`docs/codex-product-input-checklist.md`
- Review 清单：`docs/codex-review-checklist.md`
- 交付模板：`docs/codex-change-summary-template.md`
- Spec Gate 清单：`docs/codex-spec-gate-checklist.md`
- 完整方法论：`docs/ai-coding-quality-playbook.md`
- 项目编码规范：`.ai-guard/coding-standards.md`
- 代码范例：`.ai-guard/code-exemplars.md`
- 生成编码规范技能：`.ai-guard/skills/tran-coding-standards/SKILL.md`

## 交付格式

最终回复必须包含：

```text
修改说明：
- ...

影响范围：
- ...

测试建议：
- ...

未执行项：
- ...

编码规范遵守情况：
- 对照 MUST 规则：R001 ✓  R002 ✓  R005 ✗（原因：...）
- 偏离范例说明：（无 / 说明偏离原因）
```

## 输出长度控制

Codex 在生成回复时必须主动控制单次输出长度，避免因超出模型输出 token 上限而被截断：

- 单次回复预估超过 80 行文本或 3 个代码块时，必须拆分为多段输出，并在每段末尾标注"（续）"。
- 生成大段代码时，按文件或函数为单位分段输出，不要一次性输出整个文件。
- 生成长文档（PRD、技术方案、任务拆分等）时，先输出大纲，确认后再逐章节生成。
- 如果用户要求"分段输出"，必须严格遵守，每段结束后等待用户确认再继续。

