---
name: man-system
description: >-
  Use when diagnosing cross-layer business failures, tracing end-to-end data flows
  across frontend/micro-frontends, API gateways/BFF, backend microservices, RPC,
  and message queues (MQ/PubSub), or investigating symptoms like unresponsive UI
  actions, gateway route/auth errors, silent transaction rollbacks, or lost async events.
---

# Zero-State Cross-Layer Tracing & Fault Diagnosis (`man-system`)

Diagnose cross-layer anomalies and trace end-to-end flows directly from fault anchors without static maps or scanner scripts.

## Core Principles

1. **Strict Read-Only Diagnosis**: Never modify project code, configurations, or git state during diagnosis—even under user pressure to "fix it along the way". Provide code-level remediation snippets in the report.
2. **Evidence Over Speculation**: Every hop and confirmed root cause must cite `file_path:line_number`. Place unverified runtime or environment assumptions under **Hypotheses** with explicit verification steps.
3. **Skill Path Resolution**: Resolve `<skill_base_dir>` from the `Base directory for this skill` header (fallbacks: `~/.claude/skills/man-system`, `~/.agents/skills/man-system`, `./man-system`). Use host native file, search, git, and read-only subagent tools without coupling to specific tool names.

---

## 4-Phase Adaptive Tracing SOP

```
Anchor Extraction ──► Dual-Track Tracing ──► Cross-Layer Inspection ──► Evidence-Graded Report
 (Tier 1/2 Tokens)     (Fast-Track/Subagents)   (layer-checklists.md)     (Active layers only)
```

### Phase 1: Anchor Extraction & Fast Context
1. **Extract Contract Anchors**: Parse user symptom for high-cardinality tokens:
   - **Tier 1 (Exact Contracts)**: API path segments (e.g. `/v1/orders/cancel`), RPC method names, MQ topic/channel names, exact error codes/logs.
   - **Tier 2 (UI / Domain Clues)**: Route paths, i18n keys, button labels, DTO field names, table names.
2. **Fast Orientation**: If unfamiliar with workspace layout, read `CLAUDE.md`, `AGENTS.md`, or root `README.md`, or list top-level directories (depth 1–2). Never run workspace-wide inventory scans.

### Phase 2: Adaptive Dual-Track Call-Chain Tracing
Trace upstream and downstream across boundary contracts (`UI Event -> API Client -> Gateway -> Controller -> Service/RPC -> MQ Producer -> MQ Consumer`):
- **Track A — Fast-Track Direct Search (Default)**:
  - For specific anchors spanning ≤ 3 services.
  - Search contract anchor, read 30–80 lines around matches, extract next boundary token, and chain hops.
- **Track B — Parallel Subagent Fan-Out (Complex / Multi-Repo)**:
  - For large monorepos, multi-repo workspaces, or fan-out across multiple callers/consumers.
  - Dispatch read-only exploration subagents with scoped prompts (target directory + exact anchor token) requiring `file_path:line_number`, contract schema, and guard conditions.

### Phase 3: Cross-Layer Inspection & History Verification
Consult `<skill_base_dir>/references/layer-checklists.md` for active layers only:
1. **Contract Alignment**: Payload casing (`camelCase` vs `snake_case`), enum values, auth/tenant header propagation, gateway path stripping/rewrites (`StripPrefix`, `RewritePath`), topic prefix mismatches.
2. **State & Exception Traps**: Swallowed exceptions (`catch` blocks), unhandled Promise rejections, early return state guards, `@Transactional` self-invocations or premature MQ publishes before DB commit, distributed lock lease expiry.
3. **Git & Config Diff (On-Demand)**: Run `git log -n 5 -p -- <file>` or `git log -S "<anchor>" --oneline` on suspicious files; compare environment configs (`.env*`, `application-*.yml`) for mismatches.

### Phase 4: Evidence-Graded Diagnostic Report
Follow three formatting rules:
- **Omit Inactive Layers**: Only display layers and Mermaid participants traversed by the request (no `N/A` rows).
- **Separate Proof from Hypothesis**: Confirmed root causes require `file_path:line_number` evidence.
- **Actionable Remediation**: Provide copy-pasteable code fix snippets and verification commands.

#### Output Template

```markdown
## 🔍 业务链路分析报告：[故障简述]

### 1. 活跃调用链路 (Active Call Chain)
<!-- 动态仅保留涉及层级，绝不输出 N/A 占位行 -->
- 🖥️ **前端视图/组件**: `[file_path:line_number]` — `[组件名/触发函数]`
- 🚪 **网关/BFF 路由**: `[file_path:line_number]` — `[路由规则/重写配置]`
- ⚙️ **核心业务服务**: `[file_path:line_number]` — `[Controller/Service 方法]`
- 📨 **异步消息/事件**: `[file_path:line_number]` — `[Topic/Exchange 声明]`
- 🎯 **下游消费服务**: `[file_path:line_number]` — `[Consumer 监听方法]`

### 2. 端到端时序图 (End-to-End Sequence Flow)
```mermaid
sequenceDiagram
    autonumber
    actor User as 用户/调用方
    participant FE as [前端组件]
    participant BE as [后端服务]
    User->>FE: 点击/触发操作
    FE->>BE: POST /api/v1/...
    Note over BE: ❌ 故障卡点：[简述原因]
    BE-->>FE: 异常返回 / 超时 / 隐蔽退出
```

### 3. 排查结论与证据 (Findings & Evidence)
#### ✅ 已证实根因 (Confirmed Root Cause)
- **位置**: `[file_path:line_number]`
- **证据**: `[代码逻辑 / Git 提交 / 配置比对证据]`
- **机制**: `[导致故障的具体执行流与边界失效]`

#### ⚠️ 待验证假设 (Hypotheses)
- **假设**: `[潜在环境/数据原因]`
- **验证命令**: `[curl / sql / log 验证命令]`

### 4. 修复方案与验证建议 (Remediation & Verification)
#### 🛠️ 建议代码修复 (Read-Only Proposal)
```language
// [file_path:line_number]
// 代码修复建议
```
#### 🧪 验证步骤
1. `[本地复现 / 测试验证命令]`
```
