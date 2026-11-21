---
name: man-system
description: >-
  Use when diagnosing cross-layer business failures, tracing end-to-end data flows
  across frontend/micro-frontends, API gateways/BFF, backend microservices, RPC,
  realtime push (WebSocket/SSE), and message queues (MQ/PubSub), or investigating
  symptoms like unresponsive UI actions, gateway route/auth errors, silent
  transaction rollbacks, or lost async events.
---

# Zero-State Cross-Layer Tracing & Fault Diagnosis (`man-system`)

Trace end-to-end flows and diagnose cross-layer anomalies directly from live code anchors without static maps or scanner scripts.

## Core Principles

1. **Strict Read-Only Diagnosis**: Never modify source code, configs, or git state during diagnosis, and never execute side-effecting runtime commands (e.g. mutating `POST` requests, DB writes, or lockfile-changing installs); restrict shell commands to read-only inspection (`git log`, `git diff`, `git blame`). If the user also asks to fix the issue, finish the read-only report with remediation snippets first and ask for explicit confirmation before editing.
2. **Evidence Over Speculation**: Every hop and confirmed root cause must cite `file_path:line_number` verified directly by the main agent (never copy unverified subagent line numbers blindly). Place unproven runtime/environment causes under **Hypotheses** with verification commands, and mark services whose source lives outside the current workspace as **Out-of-Workspace Boundaries** instead of guessing.
3. **Skill Path Resolution**: Resolve `<skill_base_dir>` from the `Base directory for this skill` header (fallbacks: `~/.claude/skills/man-system`, `~/.agents/skills/man-system`, `./man-system`). Use the host runtime's native file, search, read, git, and read-only subagent tools without coupling to specific tool names.

---

## 4-Phase Adaptive Tracing SOP

```
Anchor & Fallback ──► Dual-Track Tracing ──► Cross-Layer Audit ──► Dynamic Report
 (Tier 1/2 + i18n)   (Fast-Track/Fan-Out)   (Checklist + Git)     (Flow or Fault)
```

### Phase 1: Anchor Extraction & Fast Context
1. **Extract Contract Anchors**:
   - **Tier 1 (Exact Contracts)**: API path segments (e.g. `/v1/orders/cancel`), RPC method names, MQ topic/channel names, WebSocket events, exact error codes/logs.
   - **Tier 2 (UI / Domain Clues)**: Route paths, i18n keys, button labels, DTO fields, table names.
2. **Multi-Hop Anchor Fallback**:
   - If a UI label has no direct code hit, search i18n JSON/YAML resources to resolve its translation key first, then search that key in UI components.
   - If a full URL path misses (e.g. template-interpolated paths), fall back to the trailing path verb, DTO field name, or enum constant.
   - If zero viable anchors exist and the symptom is ambiguous, ask **one** focused clarifying question instead of scanning blindly.
3. **Fast Orientation**: If unfamiliar with workspace layout, read `CLAUDE.md`, `AGENTS.md`, or root `README.md`, or inspect top-level directories (depth 1–2). Never run workspace-wide inventory scans.

### Phase 2: Adaptive Dual-Track Call-Chain Tracing
Load `<skill_base_dir>/references/layer-checklists.md` as needed for active layers' **Contract & Wrapper Tracing** patterns, then trace upstream and downstream across boundaries:
- **Track A — Fast-Track Direct Search (Default)**:
  - For focused chains spanning ≤ 3 services.
  - Search the anchor, read 30–80 lines around matches, extract the next boundary contract (downstream URL, RPC stub, Topic, WS event), and chain hops.
- **Track B — Parallel Subagent Fan-Out (Complex / Multi-Repo)**:
  - For large monorepos, multi-repo workspaces, or fan-out across multiple callers/consumers.
  - Dispatch at most **2–3** read-only subagents scoped by layer/direction (target directory + exact anchor) requiring `file_path:line_number`, contract schema, and guard conditions.
- **Workspace Boundary Handling**: When a hop crosses into a gateway config, external webhook, or downstream service absent from the local workspace, stop tracing that branch and record it as an **Out-of-Workspace Boundary** (contract + expected target repo/config).

### Phase 3: Cross-Layer Inspection & History Verification
For **fault diagnosis**, audit every active layer against `<skill_base_dir>/references/layer-checklists.md` (and keep checking downstream after finding the first bug so secondary root causes aren't missed):
1. **Contract Alignment**: Payload casing/types, headers, route rewrites, topic/event naming across boundaries.
2. **Control Flow, State & Concurrency**: Early-return state guards, swallowed exceptions, transaction boundaries (`@Transactional` / DB commit vs MQ publish), distributed locks, ACK/DLQ semantics.
3. **Git & Config Diff (On-Demand)**: Run read-only `git log -n 5 -p -- <file>` or `git log -S "<anchor>" --oneline` for regressions; compare environment configs (`.env*`, `application-*.yml`, Dapr/K8s YAML) for drift.

*(Skip Phase 3 deep fault auditing if the user only requested end-to-end flow understanding without a bug.)*

### Phase 4: Dynamic Evidence-Graded Report
Follow three formatting rules:
- **Match Mode & Omit Inactive Layers**: Include only layers and Mermaid participants actually traversed (no `N/A` rows). For **pure flow tracing** (no fault), omit Sections 3 & 4 and summarize key boundary contracts instead.
- **Separate Proof from Hypothesis**: Confirmed root causes require directly verified `file_path:line_number` evidence; unverified runtime/env suspicions go under **Hypotheses**.
- **Actionable Read-Only Remediation**: Provide concrete code/config fix proposals and verification steps, then ask whether the user wants the fix applied.

#### Output Template (Fault Diagnosis Mode)

````markdown
## 🔍 业务链路分析报告：[故障/链路简述]

### 1. 活跃调用链路 (Active Call Chain)
<!-- 仅保留实际经过的层级，绝不输出 N/A 占位行 -->
- 🖥️ **前端视图/组件**: `file_path:line_number` — [组件/封装函数与入参契约]
- 🚪 **网关/BFF 路由**: `file_path:line_number` — [路由匹配与重写配置]
- ⚙️ **核心业务服务**: `file_path:line_number` — [Controller/Service 方法]
- 📨 **异步消息/实时通道**: `file_path:line_number` — [Topic / WS Event / Webhook]
- 🎯 **下游消费服务**: `file_path:line_number` — [Consumer / Worker 方法]
- 🚧 **工作区外边界** *(仅当目标代码不在当前工作区时保留)*: `[目标服务/仓库名]` — [已知跨边界契约与后续排查位置]

### 2. 端到端时序图 (End-to-End Sequence Flow)
```mermaid
sequenceDiagram
    autonumber
    actor User as 用户/调用方
    participant FE as [前端组件]
    participant BE as [后端服务]
    User->>FE: 触发操作
    FE->>BE: POST /api/v1/...
    Note over BE: ❌ 故障卡点：[简述原因]
    BE-->>FE: 异常返回 / 超时 / 静默退出
```

### 3. 排查结论与证据 (Findings & Evidence)
#### ✅ 已证实根因 (Confirmed Root Cause)
- **位置**: `file_path:line_number` *(回归问题附 `commit_hash`)*
- **证据**: [直接核验的代码逻辑 / Git 提交 / 配置差异]
- **机制**: [导致故障的具体执行流与边界失效]

#### ⚠️ 待验证假设 (Hypotheses — 仅静态代码无法完全闭环时保留)
- **假设**: [潜在运行时数据 / 线上环境配置原因]
- **验证方法**: `[只读日志检索 / 配置核查 / curl 验证命令]`

### 4. 修复方案与验证建议 (Remediation & Verification)
#### 🛠️ 建议代码修复 (Read-Only Proposal)
```language
// file_path:line_number
// 代码修复建议
```
#### 🧪 验证步骤
1. `[复现与回归验证命令或检查步骤]`

> 如需我将上述修复方案应用到代码库，请确认。
````
