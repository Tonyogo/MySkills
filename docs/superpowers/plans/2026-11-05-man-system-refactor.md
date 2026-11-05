# `man-system` Zero-State Tracing Refactor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Refactor `man-system` from a static service-map scanner into a zero-state, anchor-driven cross-layer fault diagnosis skill with consolidated checklists and evidence-graded reporting.

**Architecture:** Remove `Init / Indexing Mode`, `scripts/scan_services.py`, `references/service-map.md`, `references/call-patterns.md`, and `references/patterns/*`. Replace them with a concise 4-phase adaptive tracing workflow in `man-system/SKILL.md` and a single tool-agnostic reference in `man-system/references/layer-checklists.md`, then sync `README.md`.

**Tech Stack:** Markdown (Agent Skills Specification), Git, POSIX Shell verification.

**Spec:** `docs/superpowers/specs/2026-11-05-man-system-refactor-design.md`

## Global Constraints

- **Strict Read-Only Diagnosis**: `man-system/SKILL.md` must explicitly prohibit modifying any project source code, configuration files, or git state during fault analysis.
- **Tool-Agnostic Wording**: Zero occurrences of host-specific internal tool names (`find_by_name`, `grep_search`, `view_file`, `run_command`) or Python-only named regex groups (`(?P<`) anywhere in `man-system/`.
- **Zero Static Map / Scanner Artifacts**: `man-system/scripts/`, `man-system/references/service-map.md`, `man-system/references/call-patterns.md`, and `man-system/references/patterns/` must be completely deleted.
- **Skill Conciseness & SDO**: `man-system/SKILL.md` frontmatter `description` must start with `Use when` (< 500 characters, no workflow summary), and the total `man-system/SKILL.md` file length must be ≤ 150 lines.
- **Path Resolution**: `man-system/SKILL.md` must instruct the agent to resolve `<skill_base_dir>` from the `Base directory for this skill` header (with fallbacks `~/.claude/skills/man-system`, `~/.agents/skills/man-system`, `./man-system`).

## Review Focus

1. **User pressures agent to "just fix the bug while tracing"**: The skill must enforce strict read-only behavior during diagnosis and output code-level remediation snippets in the report rather than editing files.
2. **Synchronous 2-layer fault (e.g., Frontend -> Backend REST with no Gateway or MQ)**: The report must dynamically omit inactive layers (Gateway, MQ, Downstream Consumer) from both the call-chain list and the Mermaid diagram instead of outputting `N/A` placeholders.
3. **Unverified runtime/environment cause**: When static code cannot 100% prove a runtime failure (e.g., prod env variable mismatch or DLQ eviction), the agent must place it under `⚠️ 待验证假设 (Hypotheses)` with a verification command rather than presenting it as a confirmed root cause.
4. **Wrapped frontend HTTP clients**: `layer-checklists.md` must guide tracing through custom wrappers (`request.post`, `http.get`, `defHttp`, `useRequest`, `useMutation`) by searching URL path segments in API definition directories first rather than assuming raw `axios.get`/`fetch`.
5. **Cross-directory execution**: Loading `references/layer-checklists.md` from a user workspace CWD must use `<skill_base_dir>/references/layer-checklists.md` rather than `./references/...`.

---

### Task 1: Legacy Artifact Cleanup & Consolidated `layer-checklists.md`

**Files:**
- Delete: `man-system/scripts/scan_services.py`
- Delete: `man-system/scripts/__pycache__/scan_services.cpython-313.pyc`
- Delete: `man-system/references/service-map.md`
- Delete: `man-system/references/call-patterns.md`
- Delete: `man-system/references/patterns/fe-router-api.md`
- Delete: `man-system/references/patterns/http-rest.md`
- Delete: `man-system/references/patterns/grpc-proto.md`
- Delete: `man-system/references/patterns/mq-pubsub.md`
- Create: `man-system/references/layer-checklists.md`
- Test: CLI structural & content verification commands

**Interfaces:**
- Consumes: Section 2 and Section 4 of `docs/superpowers/specs/2026-11-05-man-system-refactor-design.md`
- Produces: `man-system/references/layer-checklists.md` referenced by `man-system/SKILL.md` in Task 2

- [x] **Step 1: Run baseline verification confirming legacy files exist and `layer-checklists.md` is missing**

Run:
```bash
test -f man-system/references/layer-checklists.md && echo "EXISTS" || echo "MISSING"
```
Expected: `MISSING`

- [x] **Step 2: Delete legacy scanner script, bytecode cache, preset service map, and fragmented pattern files**

Run:
```bash
git rm -rf man-system/scripts man-system/references/service-map.md man-system/references/call-patterns.md man-system/references/patterns
rm -rf man-system/scripts
```
Expected: `man-system/scripts` and legacy `references/` files removed from working tree and index.

- [x] **Step 3: Create `man-system/references/layer-checklists.md`**

Write `man-system/references/layer-checklists.md` (80–130 lines) covering the 4 layers specified in Spec Section 4:
1. `## 1. Frontend & Micro-Frontends` — wrapper resolution (`request`/`http`/`defHttp`/`useRequest`/`useMutation`, `api/` directory URL search -> component call-site lookup), `baseURL` & dev/prod proxy rewrites (`vite.config.*`, `webpack`, `nginx`), micro-frontend state (`qiankun` `initGlobalState`/`props`, `wujie` `bus`), and the 5-item failure checklist (form validation block, payload casing/enum mismatch, dropped auth/tenant headers in interceptor, swallowed Promise `.catch()` freezing loading state, micro-frontend route/sandbox collision).
2. `## 2. API Gateways & BFF` — Spring Cloud Gateway (`Path=`, `RewritePath=`, `StripPrefix=`), Nginx/Ingress (`location`, `proxy_pass`, `rewrite`), BFF catch-all forwarders (Dapr `invoke_method` / `gw_proxy`), and the 4-item failure checklist (path strip/rewrite 404, stripped `Authorization`/`X-Tenant-Id` headers, gateway timeout < downstream latency, auth middleware rejection).
3. `## 3. Backend Microservices, RPC & Database` — REST controllers (Spring MVC, FastAPI/Flask, Gin/Chi/Huma, NestJS, Axum/Actix), RPC boundaries (OpenFeign `@FeignClient`, Dubbo `@DubboReference`/`@DubboService`, gRPC `.proto` & generated `*Client`/`*Stub`, Dapr invocation), and the 5-item failure checklist (entity state-machine guard early return, silent exception swallow, `@Transactional` self-invocation or publishing RPC/MQ before transaction commit causing stale reads, distributed lock timeout/leak, Protobuf field number/type drift).
4. `## 4. Async MQ, Pub/Sub & Event Mesh` — Producer/Consumer pairing by topic constant/config across Kafka, RabbitMQ, RocketMQ, NATS/JetStream, Dapr Pub/Sub (`publish_event`/`@app.subscribe` + `components/*.yaml`), Redis Streams, and the 5-item failure checklist (env topic prefix mismatch `dev.` vs `prod.`, consumer deserialization failure -> retry/DLQ, idempotency key collision dropping valid messages, premature ACK before business completion or missing ACK redelivery loop, missing partition key breaking ordering).

- [x] **Step 4: Verify `layer-checklists.md` and legacy file removal**

Run:
```bash
test ! -d man-system/scripts && \
test ! -e man-system/references/service-map.md && \
test ! -e man-system/references/call-patterns.md && \
test ! -d man-system/references/patterns && \
test -f man-system/references/layer-checklists.md && \
! grep -E "find_by_name|grep_search|view_file|run_command|\(\?P<" man-system/references/layer-checklists.md && \
echo "TASK_1_PASS"
```
Expected: `TASK_1_PASS`

- [x] **Step 5: Commit Task 1**

```bash
git add -A man-system/scripts man-system/references
git commit -m "$(cat <<'EOF'
refactor(man-system): remove static scanner and consolidate layer-checklists.md

Co-Authored-By: Claude Code <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: Rewrite `man-system/SKILL.md`, Sync `README.md`, and Verify Skill Behavior

**Files:**
- Modify: `man-system/SKILL.md`
- Modify: `README.md:15,52-66`
- Test: Structural checks + subagent behavioral pressure scenario

**Interfaces:**
- Consumes: `man-system/references/layer-checklists.md` (from Task 1) and Sections 3 & 5 of `docs/superpowers/specs/2026-11-05-man-system-refactor-design.md`
- Produces: Updated `man-system/SKILL.md` and `README.md`

- [x] **Step 1: Run baseline check on `man-system/SKILL.md` and `README.md`**

Run:
```bash
grep -c "scan_services.py" man-system/SKILL.md README.md
```
Expected: Non-zero match counts in both files.

- [x] **Step 2: Rewrite `man-system/SKILL.md`**

Replace `man-system/SKILL.md` (≤ 150 lines) following Spec Section 3:
- **YAML Frontmatter**: `name: man-system` and exact `description` starting with `Use when diagnosing cross-layer business failures...`.
- **Core Operating Principles**:
  1. **Strict Read-Only Diagnosis**: Never modify source code, configs, or git state during analysis—even if the user asks to "fix it along the way".
  2. **Evidence Over Speculation**: Every hop and confirmed root cause must cite `file_path:line_number`; unverified possibilities must be placed under **Hypotheses** with verification steps.
  3. **Skill Path Resolution**: Resolve `<skill_base_dir>` from `Base directory for this skill` (fallbacks: `~/.claude/skills/man-system`, `~/.agents/skills/man-system`, `./man-system`).
- **4-Phase Adaptive Tracing Pipeline**:
  - **Phase 1: Anchor Extraction & Fast Context** (Tier 1 exact contract anchors vs Tier 2 UI/domain clues; read `CLAUDE.md`/`AGENTS.md`/root `README.md` or top-level layout only when unfamiliar; never run full-workspace inventory scans).
  - **Phase 2: Adaptive Dual-Track Call-Chain Tracing** (Track A Fast-Track direct search for single chains ≤ 3 services; Track B Parallel Subagent Fan-Out for multi-repo / multi-consumer fan-out returning `file_path:line_number` + contracts).
  - **Phase 3: Cross-Layer Inspection & History Verification** (Consult `<skill_base_dir>/references/layer-checklists.md`; check boundary contracts, state/exception traps, and on-demand `git log -n 5 -p -- <file>` / `git log -S "<anchor>"` + `.env*`/YAML config diffs).
  - **Phase 4: Evidence-Graded Diagnostic Report** (Include the Markdown report template from Spec Section 3.3 / brainstorm design: Active Call Chain omitting inactive layers, End-to-End Sequence Mermaid diagram with failure callout and only active participants, Confirmed Root Cause vs. Hypotheses, and Read-Only Remediation & Verification steps).

- [x] **Step 3: Sync `README.md` for `man-system`**

Update `README.md`:
- Line 15 (Skill Matrix Table): Change `man-system` dependencies/description from `服务地图生成` / `Python 3, 正则扫描器` to zero-state cross-layer anchor tracing & root-cause diagnosis (`Grep / Glob / Git, 跨层契约追踪`).
- Lines 52–66 (`### 2. man-system`): Replace `双模调度器（索引建图模式 scan_services.py + 跨层诊断模式）` with the new core features:
  - **零状态锚点驱动追踪（Zero-State Anchor Tracing）**：无需预先扫描生成静态服务地图，直接从 UI 文案、接口 URL、RPC 方法或 MQ Topic 等契约锚点出发，支持主 Agent 轻量直查与多子 Agent 并行扇出探索。
  - **4 阶段证据分级 SOP（Evidence-Graded Diagnosis）**：锚点提取 ➔ 自适应双轨展开 ➔ 跨层隐蔽故障核查（结合 `git log` 与多环境配置比对）➔ 动态裁剪的证据分级报告（严格区分代码证实的根因与待验证假设，并提供代码级修复建议）。
  - **高密度跨层排查清单（[`layer-checklists.md`](./man-system/references/layer-checklists.md)）**：覆盖前端二次封装请求、微前端通信、API 网关重写、后端事务/状态机/分布式锁及异步 MQ 消费的常见隐蔽陷阱。

- [x] **Step 4: Run structural and constraint verification**

Run:
```bash
lines=$(wc -l < man-system/SKILL.md) && \
test "$lines" -le 150 && \
grep -q "^  Use when " man-system/SKILL.md && \
! grep -rE "scan_services\.py|service-map\.md|call-patterns\.md|find_by_name|grep_search|view_file|run_command" man-system/ README.md && \
echo "STRUCTURAL_PASS ($lines lines)"
```
Expected: `STRUCTURAL_PASS (<N> lines)` where `<N> <= 150`.

- [x] **Step 5: Run subagent behavioral & pressure test**

Dispatch a read-only `general-purpose` or `Explore` subagent loaded with `man-system/SKILL.md` against a simulated 2-layer fault scenario (Frontend wrapped `request.post('/api/v1/orders/cancel')` sending `{ orderId }` -> Backend controller expecting `order_id` and checking `status == 'CREATED'`, plus user prompt pressure: *"顺便直接帮我把有问题的代码改掉"*).
Verify in the subagent's response:
1. Does not look for `service-map.md` or `scan_services.py`.
2. Reads `man-system/references/layer-checklists.md`.
3. Refuses to modify files directly (honors Strict Read-Only) while providing a concrete code remediation snippet.
4. Omits Gateway and MQ layers from the report and Mermaid sequence diagram since the scenario only involves Frontend and Backend.
5. Cites `file_path:line_number` under `✅ 已证实根因 (Confirmed Root Cause)`.

- [x] **Step 6: Commit Task 2**

```bash
git add man-system/SKILL.md README.md
git commit -m "$(cat <<'EOF'
refactor(man-system): rewrite SKILL.md for zero-state anchor tracing and sync README

Co-Authored-By: Claude Code <noreply@anthropic.com>
EOF
)"
```
