# AI Coding 质量手册

> 快速参考指南，帮助团队成员理解 Tran AI Guard 的整体流程和日常执行要点。

## Gate 流程

AI Coding 质量保障由四道 Gate 串联，按风险等级决定执行范围：

```
Product Input Gate → Spec Gate → Change Gate → Test Gate
```

| Gate | 时机 | 目的 |
| --- | --- | --- |
| Product Input Gate | 开发启动前 | 确认需求输入足够清晰，避免 AI 在模糊需求下自由发挥 |
| Spec Gate | 任务拆分后 | 确认技术方案覆盖需求，边界和风险已识别 |
| Change Gate | 代码修改后 | 确认 diff 范围可控，没有引入意外风险 |
| Test Gate | 提交 PR 前 | 确认测试覆盖充分，交付说明完整 |

详细检查清单：
- [Product Input Gate 检查清单](codex-product-input-checklist.md)
- [Spec Gate 检查清单](codex-spec-gate-checklist.md)
- [Code Review 检查清单](codex-review-checklist.md)

## 风险等级速查

| 等级 | 场景 | 执行 Gate |
| --- | --- | --- |
| L0 | 咨询、解释、只读分析，不改代码 | 无强制 Gate |
| L1 | 低风险小改（文案、配置、单点 bug） | Change + Test |
| L2 | 普通需求（单模块功能新增或修改） | Product Input + Spec + Change + Test |
| L3 | 高风险（跨模块、接口、数据、权限、状态、异步） | L2 全部 + Architecture Review，Strict 模式 |
| L4 | 架构级、紧急绕过、安全/生产/迁移 | L3 全部 + Exception/Approval，Strict 模式 |

详细等级说明见 [AI Guard 风险等级](../.ai-guard/risk-levels.md)。

## 日常执行参考

详细执行步骤见 [AI Coding 一线开发执行手册](ai-coding-developer-handbook.md)。

### 编码前

1. 填写[任务输入模板](codex-task-input-template.md)，说清业务目标、修改范围、验收标准和限制条件。
2. 让 AI 先读代码，输出当前逻辑理解和改动计划，不允许直接改。
3. 确认 AI 理解正确后，再要求最小改动方案。

### 编码中

4. 按计划执行修改，要求 AI 只改计划内文件，不做无关重构。
5. 如 AI 建议扩大范围，必须先停止并确认。

### 编码后

6. 执行 `git diff --stat` 和 `git diff`，逐项对照 [Review 检查清单](codex-review-checklist.md)。
7. 让 AI 输出测试策略，覆盖正常、异常、边界和回归场景。
8. 运行必要测试和构建命令。
9. 要求 AI 输出[交付摘要](codex-change-summary-template.md)，逐项校对后作为 PR 描述。

## 必须停止并找人确认的场景

- 需求或修改范围不清楚
- AI 建议跨模块修改或大范围重构
- 涉及权限、数据库结构、接口契约、公共组件变更
- diff 规模明显超出预期
- AI 生成了看不懂的复杂逻辑
- 测试失败且 AI 无法解释原因

## 相关文档

- [AI Coding 一线开发执行手册](ai-coding-developer-handbook.md)
- [任务输入模板](codex-task-input-template.md)
- [交付摘要模板](codex-change-summary-template.md)
- [Product Input Gate 检查清单](codex-product-input-checklist.md)
- [Spec Gate 检查清单](codex-spec-gate-checklist.md)
- [Code Review 检查清单](codex-review-checklist.md)
