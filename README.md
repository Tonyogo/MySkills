# 🚀 MySkills - AI 智能体扩展技能库

**MySkills** 是一个面向 **Claude Code** 以及各类支持 `.agent` 通用技能规范的现代化 AI 编程助手的 Agent Skills 中枢。

通过遵循统一的技能规范（`SKILL.md` 与渐进式披露机制），本项目封装了跨智能体协同开发、全栈微服务链路追踪、故障自动化诊断等高阶工程能力，让智能体从基础的代码生成工具跃升为具备自主工程实施与系统排障能力的专业结对工程师。

---

## 🧭 技能矩阵一览

| 技能名称 | 核心职责 | 适用场景 | 关键依赖 / 工具 | 文档入口 |
| :--- | :--- | :--- | :--- | :--- |
| **`agy-goal`** | **跨 Agent 协同实现**<br>Claude Code / 通用 Agent 规划验收 ➔ AGY CLI 自主执行与测试 | 需求/架构计划已生成（支持单仓与父目录编排多子项目），转交 AGY 自动编写代码、跑测试并多轮迭代完成 | `agy` CLI, Bash, Python 3, Git | [SKILL.md](./agy-goal/SKILL.md) |
| **`man-system`** | **全栈链路追踪与排障**<br>微前端/网关/核心微服务/MQ 跨层定位 | 业务异常排查（如点击无响应、路由丢失、事务回滚、MQ 掉消息）、根因定位 | Grep / Glob / Git, 跨层契约追踪 | [SKILL.md](./man-system/SKILL.md) |

---

## 📦 技能详解

### 1. `agy-goal`：Claude Code / 通用 Agent 与 AGY 协作实现技能

该技能将复杂开发任务划分为**规划**、**实施**与**只读验收**三个明确边界，由外部编排 Agent（Claude Code / 通用 Agent）负责记录基线与差分验收，AGY CLI 负责自主编写代码并驱动测试闭环：

```text
Planning Agent (Superpowers)       AGY (Implementation)       Host Agent (Orchestrator & Verifier)
      [ What to build ]            [ How to implement ]              [ Baseline & Read-Only Verify ]
             │                              │                                      │
      Generate Plan ───────────────────────►│                                      │
                                      IMPLEMENT + TEST ───────────────────────────►│
                                                                             GIT DELTA + STATUS
                                            │                               ┌──────┴──────┐
                                            │                             PASS         ITERATE / FAIL-FAST
                                            │                               │             │
                                            │◄── continue <cid> (/goal) ────┴─────────────┘
                                    CONTINUE + RE-TEST
```

#### 🌟 核心特性
- **三方职责对齐**：
  - **Superpowers / Planner**：决定 *What to build*（需求分解、架构设计、输出 Implementation Plan）。
  - **AGY CLI**：决定 *How to implement*（读写文件、依赖安装、内部运行测试、自查自纠、提交 Commit）。
  - **Host Agent (Claude Code / 通用 Agent)**：只读验收与编排（派发前记录 `BASE_SHA` 基线，完成后核对 Runner 结构化摘要与 `git -C <dir>` 提交/差分，严禁越权改代码或手动跑项目测试；遇权限拒绝/会话漂移/零进展超时立即 Fail-Fast，常规阻塞最多 3 轮 `continue` 熔断升级）。
- **多目录编排与无状态并发命令**：
  - **`[options] <plan.md>`**：通过 `-C/--cwd <dir>` 指定目标子项目目录、可重复 `--add-dir <dir>` 挂载跨仓参考目录（方案位于目标目录外时自动追加 `--add-dir`），在父级前后端工作区中即可直接派发并支持多子项目并行执行。
  - **`[options] continue <conversation_id> [instructions...]`**：显式绑定 `--conversation <conversation_id>` 实现无状态多会话并发，并在续接回合重新注入 `/goal` 完成契约。
- **高可靠 Runner 引擎**：
  - 核心脚本 [`scripts/agy-goal.sh`](./agy-goal/scripts/agy-goal.sh) 输出统一结构化摘要（`Workdir`、`Status`、`Exit Code`、`Finished Reason`、`Conversation ID`、`Denied Actions`、`Goal Complete`），内置无头权限拒绝识别（`PERMISSION_DENIED`）、续接会话漂移拦截（`SESSION_DRIFT`）、`<!-- GOAL_COMPLETE -->`/`<!-- GOAL_CANCELLED -->` 严格标记判定、`stderr` 全量保留以及默认 `30m` 可配置超时保护。

---

### 2. `man-system`：全栈微服务调用链追踪与故障诊断技能

面向大型分布式系统的全栈故障定位专家技能，解决“前端点不动、后端不知道走哪个微服务、异步消息丢失无从查起”等复杂调用链路排障痛点。

```text
UI 点击 ──► 微前端路由 ──► API 网关 ──► 核心微服务 ──► 异步 MQ ──► 消费工作节点
 (Vue/React)     (BFF/Auth)    (Spring/Go)      (Kafka/Rabbit)    (IoT/Worker)
```

#### 🌟 核心特性
- **零状态锚点驱动追踪（Zero-State Anchor Tracing）**：无需预先扫描生成静态服务地图，直接从 UI 文案、接口 URL、RPC 方法或 MQ Topic 等契约锚点出发，支持主 Agent 轻量直查与多子 Agent 并行扇出探索。
- **4 阶段证据分级 SOP（Evidence-Graded Diagnosis）**：锚点提取 ➔ 自适应双轨展开 ➔ 跨层隐蔽故障核查（结合 `git log` 与多环境配置比对）➔ 动态裁剪的证据分级报告（严格区分代码证实的根因与待验证假设，并提供代码级修复建议）。
- **高密度跨层排查清单（[`layer-checklists.md`](./man-system/references/layer-checklists.md)）**：覆盖前端二次封装请求、微前端通信、API 网关重写、后端事务/状态机/分布式锁及异步 MQ 消费的常见隐蔽陷阱。

---

## 🔌 多平台接入指南

你可以将本仓库中的技能接入到本地常用的 AI 智能体开发环境中：

### 方式一：接入 Claude Code
适合使用 Claude Code 作为主控 Agent，调用 `agy-goal` 驱动 AGY CLI 编写代码，或调用 `man-system` 进行全栈排障：

#### 1. 全局生效（推荐）
将目标技能软链接到 Claude Code 的全局技能配置目录（`~/.claude/skills/`）：

```bash
mkdir -p ~/.claude/skills

# 挂载技能
ln -sfn /path/to/MySkills/agy-goal ~/.claude/skills/agy-goal
ln -sfn /path/to/MySkills/man-system ~/.claude/skills/man-system
```

#### 2. 当前工程独享
在你的项目根目录下创建 `.claude/skills/` 并软链接：

```bash
mkdir -p .claude/skills
ln -sfn /path/to/MySkills/agy-goal .claude/skills/agy-goal
ln -sfn /path/to/MySkills/man-system .claude/skills/man-system
```

---

### 方式二：接入通用 Agent 环境（`.agent/` 通用目录）
适用于遵循通用 Agent 技能规范的开发环境（如 Antigravity、Codex、Cursor 等）：

> [!NOTE]
> - `man-system`（全栈排障）完全支持各环境原生直接运行。
> - `agy-goal` 专用于外部 Agent（如 Claude Code / 通用 Agent）调度驱动 AGY CLI（在 AGY / Antigravity 原生内部无需挂载 `agy-goal`）。

#### 1. 工作区专属配置（推荐）
在工程代码库根目录下创建 `.agent/skills/`（兼容 `.agents/skills/`）并软链接：

```bash
mkdir -p .agent/skills

# 挂载技能
ln -sfn /path/to/MySkills/agy-goal .agent/skills/agy-goal
ln -sfn /path/to/MySkills/man-system .agent/skills/man-system
```

#### 2. 全局生效
软链接到宿主 Agent 的全局技能配置目录（`~/.agent/skills/`）：

```bash
mkdir -p ~/.agent/skills

# 挂载技能
ln -sfn /path/to/MySkills/agy-goal ~/.agent/skills/agy-goal
ln -sfn /path/to/MySkills/man-system ~/.agent/skills/man-system
```

---

## 🛠️ 新增技能规范

若需为本仓库扩展新的 AI 智能体技能，请遵循以下工程准则：

### 1. 目录结构

```text
MySkills/
├── <skill-name>/
│   ├── SKILL.md              # [必需] 核心技能说明文档（含 YAML Frontmatter）
│   ├── scripts/              # [可选] 可执行脚本与辅助自动化工具
│   └── references/           # [可选] 规则手册、通信规范、架构模板
└── README.md                 # 仓库主介绍文档
```

### 2. `SKILL.md` 编写规范
- **YAML Frontmatter**：必须声明 `name` 与精准的 `description`。`description` 应清晰列明触发词与典型意图，帮助模型实现精准的意图识别与渐进式调度。
- **正向目标驱动**：避免堆砌大量的 `Do NOT` 负向微观限制，赋能智能体正常的工程自主权。
- **精炼可读**：核心调用逻辑与 SOP 保持在 100～150 行以内，技术实现细节下沉至 `scripts/` 中。

---

## 📄 License

[MIT License](LICENSE) © 2026 MySkills Contributors
