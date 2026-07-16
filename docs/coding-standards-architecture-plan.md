# Coding Standards 体系架构规划

> 版本：v0.1-draft | 日期：2026-07-08 | 状态：待评审

## 背景与目标

### 问题

Tran AI Guard 当前的门禁体系能检查**文档是否完整**、**变更是否越界**、**测试是否运行**，但无法检查**代码本身是否符合项目的工程规范**。

一个团队可以文档写得完美、Gate 全过，代码依然越写越烂——因为 AI 不知道这个项目里"好的代码长什么样"。

### 目标

在 Tran AI Guard 中增加 **Coding Standards 体系**，实现：

1. 对已有项目：扫描代码，提炼隐性工程规范，生成 AI 可执行的标准文档
2. 对新项目：提供结构化模板，让团队在写第一行代码前定好规矩
3. 让 AI 在编码时**强制引用**这套规范，并在 Gate 检查中**自动验证**

### 不做的事

- 不做通用 linter（已有 ESLint、Checkstyle 等工具）
- 不替代人工架构评审
- 不强制所有项目使用同一套规范（规范本身是项目级的）

---

## 整体架构

```
/tran:init
    │
    ├─ 已有项目（有代码）────────────────── 新项目（无代码）
    │                                          │
    ▼                                          ▼
[Phase 1: 扫描]                          [Phase 1: 模板]
  选代表性文件                              问项目类型
  AI 读文件提取模式                          问关键架构决策
  生成"代码现状报告"                         生成预填模板
    │                                          │
    ▼                                          ▼
[Phase 2: 确认]                          [Phase 2: 确认]
  AI 标出偏差和坏模式                        团队确认架构决策
  团队决定保留/修正                          修正后提交
    │                                          │
    ▼                                          ▼
[Phase 3: 生成]                          [Phase 3: 生成]
  .ai-guard/coding-standards.md            .ai-guard/coding-standards.md
  .ai-guard/code-exemplars.md              .ai-guard/code-exemplars.md
    │                                          │
    └──────────────┬───────────────────────────┘
                   ▼
          [日常编码时强制引用]
          AGENTS.md / CLAUDE.md 新增读取步骤
          Change Gate 新增结构检查
                   │
                   ▼
          [Run Record 记录违规]
                   │
                   ▼
          [/tran:evolve 更新规范]
```

---

## Phase 1：扫描策略（已有项目）

### 核心原则：代表性采样，不全量扫描

全量扫描一个十万行项目既不现实也没必要。采用**锚点采样**策略：

### 扫描步骤

```
Step 1: 识别模块
  ├── 从 project-profile.md 读取已有模块列表
  ├── 补充：扫描 src/ 目录下的包结构
  └── 输出：模块清单 + 每个模块的职责描述（初步）

Step 2: 每个模块选锚点文件（3-5个）
  ├── 入口文件（Controller、main、App）
  ├── 被引用最多的文件（核心抽象）
  ├── 最近 30 天改动最频繁的文件（活跃区）
  └── 测试文件（1-2个，看测试风格）

Step 3: AI 读锚点文件，提取模式
  ├── 依赖方向：谁 import 谁
  ├── 分层方式：有几层，每层做什么
  ├── 命名习惯：类名、方法名、变量名、文件名
  ├── 错误处理：哪种模式为主
  ├── 数据对象：DTO/VO/Entity 的边界
  ├── 配置管理：怎么读取配置
  └── 测试风格：框架、Mock 方式、命名

Step 4: 生成代码现状报告
  └── .ai-guard/code-analysis-report.md（临时文件，不提交）
```

### 锚点文件选取规则

| 项目类型 | 锚点文件选取策略 |
|---------|----------------|
| Java 多模块后端 | 每个子模块的 Controller（入口）、Service（核心）、Mapper（数据）各1个 |
| Vue/React 前端 | 路由入口、最复杂页面组件、API 层、Store/状态管理各1个 |
| 全栈项目 | 前后端各按上述规则选取 |
| 微服务 | 每个服务选1个代表服务，加 API 网关 |

### AI 提取 Prompt 模板

```markdown
你是一个代码架构分析器。
请阅读以下 {n} 个源文件，提取这个项目正在使用的工程规范。

不要描述"最佳实践应该是什么"，只描述"这个项目实际在用什么"。

提取维度：
1. 模块依赖方向（谁调用谁，有没有反向依赖）
2. 代码分层（有几层，每层职责边界）
3. 命名模式（给出 5 个正面例子 + 2 个不一致例子）
4. 错误处理主模式（主用方式 + 次要方式）
5. 数据对象分层（Entity/DTO/VO 的边界和使用位置）
6. 异常和日志规范
7. 测试风格（框架、结构、命名）

输出格式：每个维度给出"主模式"和"偏差项"。
偏差项是项目中存在但不符合主模式的写法。
```

---

## Phase 2：人工确认流程

### 为什么要这一步

AI 提取的是**现状描述**，不是**规范约束**。现状里有好模式也有坏模式。团队需要决定：

- 哪些现状保留为规范（"我们就是这么做的，继续这样做"）
- 哪些现状需要修正（"这是历史债，以后不许再这样写"）
- 哪些偏差可以容忍（"特殊情况允许，但需要注释说明"）

### 确认方式

AI 向团队展示代码现状报告，对每个维度给出三类判断选项：

```
[维度] 模块依赖方向

现状：ipm-project-provider 直接引用了 ipm-config-provider 的内部类（3处）

选项：
A. 保留现状：允许 provider 之间直接引用（不推荐）
B. 修正为规范：provider 之间必须通过 api 层调用，现有3处作为技术债追踪
C. 容忍偏差：允许但必须在代码注释中说明原因
```

### 快速确认模式

对于时间紧张的团队，提供**默认推荐**：

- 如果某模式在项目中覆盖率 > 80%，默认推荐"保留"
- 如果某模式覆盖率 < 50%，默认推荐"修正"
- 团队只需审核 AI 的推荐，不需要逐项决策

---

## Phase 3：规范文档结构

### `.ai-guard/coding-standards.md` 格式规范

文档必须满足：**AI 读完就能遵守，Gate 读完就能检查。**

每条规则使用固定格式：

```markdown
### R{编号}: {规则名称}
- **范围**：{适用哪些模块/文件}
- **规则**：{具体约束，一句话}
- **违规示例**：{什么样的代码违反这条规则}
- **合规示例**：{什么样的代码符合这条规则}
- **等级**：MUST（必须遵守） / SHOULD（建议遵守） / MAY（允许但不强制）
```

### 规则分类

| 类别 | 检查方式 | 示例 |
|------|---------|------|
| 结构规则 | 可用脚本自动检查 | 模块依赖方向、文件放置位置 |
| 命名规则 | 可用正则部分检查 | 类名用 PascalCase、API 方法动词+名词 |
| 模式规则 | 需要 AI 判断 | 错误处理方式、Service 写法 |
| 禁止规则 | 可用 grep 部分检查 | 禁止在 Controller 写业务逻辑 |

### 文档模板

```markdown
# {项目名} 编码规范

生成时间：{date}
基于代码版本：{git-sha}
最后更新：{date}

## 项目概览
- 技术栈：
- 模块数量：
- 主要语言：

## 模块边界

### 模块清单
| 模块 | 职责 | 可被谁调用 | 可调用谁 |
|------|------|-----------|---------|
| ipm-config-api | 配置模块对外接口 | 所有模块 | 无 |
| ipm-project-provider | 项目业务实现 | ipm-project-client | ipm-config-api |

### 禁止的依赖方向
- provider 之间不得直接引用
- client 不得引用 provider 内部类

## 分层规范

### 后端分层
| 层 | 职责 | 禁止 |
|----|------|------|
| Controller | 参数校验、调用Service、返回结果 | 业务逻辑、直接操作DB |
| Service | 业务逻辑、事务管理 | HTTP操作、直接返回JSON |
| Mapper | 数据库操作 | 业务判断、事务管理 |

### 前端分层
| 层 | 职责 | 禁止 |
|----|------|------|
| pages/ | 页面组件，组合子组件 | 直接调用API（应通过hooks） |
| components/ | UI组件，纯展示 | 业务逻辑、路由操作 |
| api/ | 接口封装 | 业务逻辑 |

## 命名规范

### 后端
| 对象 | 规则 | 好例子 | 坏例子 |
|------|------|--------|--------|
| Controller方法 | 动词+名词 | createProject | projectCreate |
| Service方法 | 动词+名词 | getProjectList | list |
| DTO类 | 功能+DTO | ProjectCreateDTO | ProjectReq |
| VO类 | 功能+VO | ProjectDetailVO | ProjectResp |

### 前端
| 对象 | 规则 | 好例子 | 坏例子 |
|------|------|--------|--------|
| 组件文件 | PascalCase | ProjectList.vue | project-list.vue |
| API方法 | use+名词 | useProjectList | getProjects |
| 状态变量 | is/has/can前缀 | isLoading | loading |

## 错误处理规范

### 后端主模式
{从锚点文件提取的实际代码示例}

### 前端主模式
{从锚点文件提取的实际代码示例}

## 数据对象规范

### Entity/DTO/VO边界
| 对象 | 在哪层使用 | 可以包含什么 |
|------|-----------|------------|
| Entity | Mapper层 | 数据库字段，可含null |
| DTO | Controller↔Service | 前端传入参数，不含数据库特有字段 |
| VO | Controller→前端 | 展示需要的字段，可聚合多个Entity |

## 测试规范
- 框架：
- 命名模式：
- Mock策略：
- 必须测试的场景：

## 禁止项（MUST NOT）
- R001: 禁止在Controller写业务逻辑
- R002: 禁止provider之间直接引用
- ...
```

---

## `.ai-guard/code-exemplars.md` 格式规范

从锚点文件中挑选**写得最好的代码**作为范例，AI 写新代码时参考。

```markdown
# {项目名} 代码范例

## 标准 Controller 方法
文件：ipm-project/ipm-project-provider/.../ProjectController.java
```java
// 贴实际代码，不是示例代码
```
**这个写法好在哪：**
- 参数校验在入口处完成
- Service调用只有一行
- 返回值使用统一的Result包装

## 标准 Service 方法（含事务）
文件：...
```java
// 贴实际代码
```
**这个写法好在哪：**
- 事务注解在Service层
- 异常使用业务异常类
- 数据转换在Service内完成

## 标准前端页面组件
文件：ipm-ui/src/pages/project/ProjectList.vue
```vue
// 贴实际代码骨架
```
**这个写法好在哪：**
- API调用在hooks里，不在组件里
- 列表状态用composable管理
- 错误处理在request拦截器里统一处理
```

---

## 与现有系统的集成点

### 1. AGENTS.md / CLAUDE.md 改动

在"代码阅读"步骤之前，新增：

```markdown
### 0.5 读取编码规范（新增）

Codex 在编辑代码前必须先读取：
- `.ai-guard/coding-standards.md`（如存在）
- `.ai-guard/code-exemplars.md`（如存在）

并在改动计划中说明：
- 本次改动涉及哪些规范条目
- 是否有任何 MUST 级规则需要在实现中特别注意
```

### 2. Change Gate 脚本改动

`codex-change-guard.ps1` 新增检查项：

```powershell
# 结构规则检查（可自动化）
# 检查是否有文件放在了错误的层
Check-LayerPlacement -StandardsFile ".ai-guard/coding-standards.md"

# 检查是否有禁止的模块依赖（通过import分析）
Check-ModuleDependency -StandardsFile ".ai-guard/coding-standards.md"

# 命名规则检查（正则，部分覆盖）
Check-NamingConvention -StandardsFile ".ai-guard/coding-standards.md"
```

对于模式规则（错误处理方式、Service写法），由 AI 在交付时自检，脚本无法覆盖。

### 3. Run Record 改动

```json
{
  "codingStandardsViolations": [
    {
      "ruleId": "R001",
      "file": "...",
      "description": "Controller中出现了业务逻辑",
      "severity": "MUST"
    }
  ],
  "codingStandardsVersion": "2026-07-08"
}
```

### 4. Evolve 机制改动

`/tran:evolve` 新增分析维度：

- 哪些规则被违反最频繁？→ 可能是规则太严格，或者 AI 没有充分理解
- 哪些规则从未被违反？→ 可能是规则太宽松，或者项目已经稳定
- 有没有反复出现但没有被现有规则覆盖的坏模式？→ 建议新增规则

---

## 新项目路径：模板设计

### 新项目初始化流程

```
/tran:init --new-project
    │
    ▼
Q1: 项目类型？
  [ ] Java后端（Spring Boot）
  [ ] Vue/React前端
  [ ] 全栈（Java后端 + Vue/React）
  [ ] 其他（指定技术栈）
    │
    ▼
Q2: 模块划分方式？
  [ ] 按业务域划分（project、config、user…）
  [ ] 按技术层划分（api、service、data）
  [ ] 单体（无子模块）
    │
    ▼
Q3: 关键架构决策（按项目类型动态展示）
  后端：异常处理方式？DTO/VO是否分离？事务在哪层管理？
  前端：状态管理方案？API调用层封装方式？组件命名风格？
    │
    ▼
Q4: 展示根据选择生成的规范草案，让团队确认
    │
    ▼
生成 coding-standards.md（基于选择，非基于代码扫描）
生成 code-exemplars.md（使用标准骨架，非项目实际代码）
```

### 新项目模板示例（Java后端）

```markdown
# 新项目编码规范模板（Java Spring Boot）

## 你需要确认的架构决策

### 1. 异常处理策略
选项A：全局异常拦截器（@ControllerAdvice），Service抛出业务异常
选项B：每个Service方法返回Result包装，不抛异常
选项C：混合（推荐）——正常流程用Result，异常情况用全局拦截
你的选择：___

### 2. 数据对象分层
选项A：严格分离 Entity/DTO/VO（推荐，适合多人协作）
选项B：Entity直接透传（适合小项目、单人开发）
你的选择：___

### 3. 接口版本管理
选项A：URL路径版本 /api/v1/xxx
选项B：无版本（内部系统）
你的选择：___
```

---

## 实现路线图

### Phase 1：基础框架（2周）

| 任务 | 产出 | 难度 |
|------|------|------|
| T1: 设计 coding-standards.md 格式规范 | 格式文档 | 低 |
| T2: 设计 code-exemplars.md 格式规范 | 格式文档 | 低 |
| T3: 实现锚点文件选取逻辑（PowerShell） | 脚本 | 中 |
| T4: 编写 AI 分析 Prompt 模板 | Prompt文件 | 中 |
| T5: 新增 `/tran:scan` 命令（触发扫描） | Prompt + 脚本 | 中 |
| T6: AGENTS.md / CLAUDE.md 增加规范读取步骤 | 规则文件改动 | 低 |

**Phase 1 验收标准**：在 IPM 项目上运行 `/tran:scan`，能在 10 分钟内生成 coding-standards.md 草案，团队评审后确认可用。

### Phase 2：新项目模板（1周）

| 任务 | 产出 | 难度 |
|------|------|------|
| T7: 新项目规范模板（Java后端） | 模板文件 | 低 |
| T8: 新项目规范模板（Vue/React前端） | 模板文件 | 低 |
| T9: 新项目规范模板（全栈） | 模板文件 | 低 |
| T10: `/tran:init --new-project` 交互流程 | Prompt | 中 |

**Phase 2 验收标准**：新建一个全栈项目，用 `/tran:init --new-project` 能在 5 分钟内生成可用的编码规范。

### Phase 3：Gate 集成（2周）

| 任务 | 产出 | 难度 |
|------|------|------|
| T11: Change Gate 增加结构规则检查 | 脚本改动 | 高 |
| T12: Run Record 增加违规字段 | 脚本改动 | 低 |
| T13: AI 交付自检增加规范对照步骤 | AGENTS.md改动 | 低 |
| T14: `/tran:evolve` 增加规范更新建议 | 脚本+Prompt | 中 |

**Phase 3 验收标准**：AI 写代码后，Change Gate 能自动报告是否违反了 coding-standards.md 中的 MUST 级规则。

### Phase 4：进化闭环（持续）

| 任务 | 产出 |
|------|------|
| T15: 规范漂移检测（代码逐渐偏离规范时告警） | 脚本 |
| T16: 锚点文件自动更新（项目结构变化时重新扫描） | 脚本 |
| T17: 多项目规范共享（团队级通用规范抽取） | 设计 |

---

## 关键设计决策

### 决策1：扫描用 AI 还是用静态分析工具？

**结论：AI 为主，静态工具为辅。**

- 模块依赖、文件结构等**结构性信息**用脚本（快、准确）
- 命名习惯、错误处理模式、设计模式等**语义性信息**用 AI（脚本做不到）
- AI 扫描的缺点是可能漏判，所以必须有人工确认环节

### 决策2：规范文档是 Markdown 还是 JSON/YAML？

**结论：Markdown，但规则条目结构化。**

- Markdown 让 AI 工具（Codex/Claude/Cursor）直接读取，无需解析器
- 规则条目用固定格式（R编号、范围、规则、等级），便于脚本提取 MUST 级规则做自动检查
- 不用 JSON/YAML：AI 工具对 Markdown 的理解更自然，且团队人员也方便阅读

### 决策3：规范是项目级还是团队级？

**结论：项目级为主，团队级为辅。**

- 每个项目有自己的 coding-standards.md（项目特有规则）
- 团队可以有共享的 base-standards.md（团队通用规则，如命名风格、提交格式）
- 项目规范 = 团队基础规范 + 项目特有规则（项目级覆盖团队级）

### 决策4：规范更新频率？

**结论：触发式更新，非定期更新。**

- 触发条件：项目新增模块、重构架构、引入新技术栈、`/tran:evolve` 建议更新
- 不自动更新：规范变化需要团队确认，避免 AI 单方面改变团队规矩
- 每次更新记录 git-sha 和变更原因

---

## 风险与约束

| 风险 | 影响 | 缓解 |
|------|------|------|
| AI 提取的规范不准确 | 团队不信任系统 | 必须有人工确认环节，不直接提交 |
| 项目是屎山，提取出坏规范 | 规范固化坏模式 | Phase 2 人工确认环节专门标出偏差 |
| 规范太多导致 AI 上下文爆炸 | AI 忽略部分规则 | MUST 级规则控制在 20 条以内 |
| 规范与代码逐渐脱节 | 规范变成废纸 | Phase 4 漂移检测机制 |
| 新项目模板过于理想化 | 团队觉得不实用 | 模板基于真实项目模式提炼，不是理论 |
