# Design Spec: `man-system` Zero-State Anchor-Driven Tracing Refactor

- **Date:** 2026-11-05
- **Status:** Approved
- **Topic:** Refactor `man-system` from static service-map scanning to zero-state anchor-driven cross-layer fault diagnosis

---

## 1. Overview & Motivation

`man-system` is a full-stack call-chain tracing and fault diagnosis skill for multi-service / micro-frontend architectures.

### 1.1 Problems in the Legacy Design
1. **Hardcoded Preset Service Map Breaks Auto-Initialization**: `references/service-map.md` was pre-populated with 98 lines of company-specific service definitions (`fe-spf`, `jarvis-dobby-api`, `young`, `xiot-server`, etc.). Because Phase 1 only triggered initialization when `service-map.md` was "missing or empty", agents in any other repository skipped scanning and hallucinated preset internal services.
2. **Redundant & Buggy Static Scanner (`scripts/scan_services.py`)**:
   - Fault diagnosis is fundamentally **contract-driven (tracing specific anchors)** rather than a full-workspace inventory.
   - `scan_services.py` had multiple bugs (grabbing `<parent>` `artifactId` in Maven POMs, misclassifying all Node.js backends as Frontend, language shadowing in shared directories, `break` bug in YAML scanning) and wiped out business semantics on overwrite.
   - Relative path assumptions (`python3 scripts/scan_services.py`, `./references/service-map.md`) failed when invoked from a project workspace root or polluted global skill directories.
3. **Host-Specific Tool Coupling**: `SKILL.md` and `references/patterns/*.md` hardcoded Windsurf/Antigravity internal tool names (`run_command`, `find_by_name`, `grep_search`, `view_file`), violating `MySkills`'s cross-agent compatibility (Claude Code, Codex, Antigravity, etc.).
4. **Fragmented Pattern Files & Broken Regexes**: Four separate files under `references/patterns/` plus a redundant `references/call-patterns.md` index used Python-specific named capture groups (`(?P<path>...)`) and matched only raw `axios.get`/`fetch` calls rather than real-world wrapped HTTP clients.
5. **Rigid 5-Layer Output Template**: Phase 5 forced agents to fill all 5 layers (`FE -> GW -> BE -> MQ -> TS`) and list bottlenecks per layer regardless of the actual call path, encouraging speculation instead of distinguishing verified code evidence from hypotheses.

### 1.2 Refactor Goals
1. **Zero-State Plug-and-Play**: Eliminate `Init / Indexing Mode`, `scripts/scan_services.py`, and `references/service-map.md`. Trace live code directly from fault anchors.
2. **Adaptive Dual-Track Tracing**: Use direct contract-anchor search (`Fast-Track`) for focused call chains, and delegate parallel read-only subagents (`Parallel Fan-Out`) when fanning out across large multi-repo / monorepo workspaces.
3. **Consolidated High-Signal Checklist (`references/layer-checklists.md`)**: Merge the 4 pattern files into a single, tool-agnostic reference focusing on real-world wrapper resolution and subtle cross-layer failure modes.
4. **Strict Read-Only + Evidence-Graded Reporting**: Never modify project files during diagnosis; dynamically include only active layers; strictly separate **Confirmed Root Causes** (`file_path:line_number` + code/git proof) from **Hypotheses**; provide concrete code-level remediation snippets and verification steps.

---

## 2. Directory Structure & File Changes

```text
man-system/
├── SKILL.md                          # [REWRITE] Zero-state 4-phase adaptive tracing SOP
└── references/
    └── layer-checklists.md           # [NEW] Consolidated cross-layer tracing & failure checklist
```

### Files to Delete
- `man-system/scripts/scan_services.py`
- `man-system/scripts/__pycache__/` (and any `.pyc` artifacts)
- `man-system/references/service-map.md`
- `man-system/references/call-patterns.md`
- `man-system/references/patterns/fe-router-api.md`
- `man-system/references/patterns/http-rest.md`
- `man-system/references/patterns/grpc-proto.md`
- `man-system/references/patterns/mq-pubsub.md`

### Repository Docs to Update
- `README.md`: Update the `man-system` entry in the skill matrix table and section `### 2. man-system` to reflect the zero-state anchor-driven architecture (remove references to `scan_services.py`, `Init` mode, and `service-map.md`).

---

## 3. `man-system/SKILL.md` Specification

### 3.1 Frontmatter (SDO Compliant)
Starts with `Use when...`, describes triggering symptoms and contexts in third person without summarizing internal SOP steps:

```yaml
---
name: man-system
description: >-
  Use when diagnosing cross-layer business failures, tracing end-to-end data flows
  across frontend/micro-frontends, API gateways/BFF, backend microservices, RPC,
  and message queues (MQ/PubSub), or investigating symptoms like unresponsive UI
  actions, gateway route/auth errors, silent transaction rollbacks, or lost async events.
---
```

### 3.2 Core Operating Principles
1. **Strict Read-Only Diagnosis**: Never edit, write, or mutate project source code, configuration files, or git state during diagnosis.
2. **Evidence Over Speculation**: Every traced hop and root cause claim must cite an exact `file_path:line_number`. Unverified possibilities must be isolated under **Hypotheses** with a concrete verification method.
3. **Tool-Agnostic Execution**: Use the host runtime's native file search, content search, file read, shell (`git log`/`git diff`), and read-only subagent tools. Resolve `<skill_base_dir>` from the `Base directory for this skill` header injected when loading the skill (fallback paths: `~/.claude/skills/man-system`, `~/.agents/skills/man-system`, `./man-system`).

### 3.3 4-Phase Adaptive Tracing SOP

```
User Symptom / Query
        │
        ▼
Phase 1: Anchor Extraction & Fast Context
  • Extract highest-specificity contract anchors (API path, RPC method, Topic, Error code, UI key)
  • Check CLAUDE.md / AGENTS.md / root README or top-level directory layout once if unfamiliar
        │
        ▼
Phase 2: Adaptive Dual-Track Call-Chain Tracing
  ├── Track A: Fast-Track Direct Search (Default: single chain, <= 3 services)
  │     Grep contract anchors hop-by-hop across boundaries
  └── Track B: Parallel Subagent Fan-Out (Large monorepo / multi-consumer fan-out)
        Dispatch read-only subagents per layer/service; return file_path:line_number + contracts
        │
        ▼
Phase 3: Cross-Layer Verification (Consult references/layer-checklists.md)
  • Verify boundary contracts (payload casing, types, headers, route rewrites, topic names)
  • Inspect control flow & state guards (silent catch, status guards, tx rollback vs MQ publish)
  • Check Git history (git log -S / -L / recent commits) & environment configs (.env, yaml)
        │
        ▼
Phase 4: Evidence-Graded Diagnostic Report
  • Dynamic active call chain (omit uninvolved layers)
  • Mermaid sequence diagram with failure/blockage callout
  • Confirmed Root Cause vs. Hypotheses
  • Code-level remediation snippet & verification commands
```

#### Phase 1: Anchor Extraction & Fast Context
1. **Extract Contract Anchors**: Parse the user's problem statement for high-cardinality tokens:
   - **Tier 1 (Exact Contracts)**: API URL segments (e.g., `/v1/orders/dispatch`), RPC service/method names, MQ topic/channel names, unique error codes or log strings.
   - **Tier 2 (UI / Domain Clues)**: Frontend route paths, i18n keys, unique button/form labels, DTO field names, database table names.
2. **Fast Workspace Orientation (Only When Needed)**:
   - Read workspace `CLAUDE.md`, `AGENTS.md`, or root `README.md` if present to understand service naming.
   - Otherwise, list top-level directories (depth 1–2) to identify frontend, gateway, and backend folders. Never run full-workspace recursive inventory scans.

#### Phase 2: Adaptive Dual-Track Call-Chain Tracing
Trace upstream and downstream across boundary contracts (`UI Event -> API Client -> Gateway Route -> Controller/Handler -> Service/DB/RPC -> MQ Producer -> MQ Consumer`):
- **Track A — Fast-Track Direct Search (Default)**:
  - Use when anchors are specific and the chain touches ≤ 3 services/packages.
  - Search directly for the anchor string, read the boundary handler (30–80 lines around the match), extract the next hop's contract token (downstream URL, RPC stub, Topic constant), and repeat.
- **Track B — Parallel Subagent Fan-Out (Complex / Multi-Repo)**:
  - Use when the workspace has many sub-repositories/micro-frontends and tracing requires searching multiple upstream callers or multiple downstream consumers simultaneously.
  - Dispatch read-only exploration subagents with narrow prompts: specify target directories, the exact contract anchor to search, and require the output to return `file_path:line_number`, input/output schema, and guard conditions.

#### Phase 3: Cross-Layer Inspection & History Verification
Load `<skill_base_dir>/references/layer-checklists.md` and evaluate only the layers present in the traced chain:
1. **Boundary Contract Alignment**: Check payload field naming (`camelCase` vs `snake_case`), required field validation, auth/tenant header propagation, gateway path stripping/rewriting (`StripPrefix`, `RewritePath`), and topic prefixing.
2. **State & Exception Traps**: Check for swallowed exceptions (`catch` without rethrow/log), unhandled Promise rejections, entity state-machine guard clauses returning early, `@Transactional` self-invocation or rollback-after-MQ-publish hazards, and distributed lock contention.
3. **Git Regression & Config Diff (On-Demand)**:
   - When investigating regressions or inexplicable behavior on critical files, run `git log -n 5 -p -- <file_path>` or `git log -S "<anchor>" --oneline`.
   - Compare environment configs (`.env*`, `application-*.yml`, Dapr/K8s manifests) for mismatched timeouts, base URLs, or topic names.

#### Phase 4: Evidence-Graded Diagnostic Report
Output a structured report governed by three rules:
- **Omit Inactive Layers**: Only include layers and Mermaid participants actually traversed by the request/event flow.
- **Separate Proof from Hypothesis**: Never list generic checklist items as conclusions. A **Confirmed Root Cause** requires citing `file_path:line_number` (and `commit_hash` if caused by a regression). Unproven possibilities go under **Hypotheses** with explicit verification steps.
- **Actionable Remediation**: Provide concrete, copy-pasteable code/config fix suggestions (with target `file_path:line_number`) and verification commands instead of passive follow-up questions.

---

## 4. `man-system/references/layer-checklists.md` Specification

A single, tool-agnostic reference file (~110 lines) organized into 4 architectural layers. Each layer contains:
1. **Wrapper & Contract Discovery Patterns** (how to trace across real-world framework abstractions rather than naive hello-world syntax).
2. **High-Frequency Failure Checklist** (subtle bugs that cause silent drops, timeouts, or data corruption).

### Layer Coverage Breakdown
1. **Layer 1: Frontend & Micro-Frontends**
   - **Tracing**: Locating wrapped HTTP clients (`request.post`, `http.get`, `defHttp`, `useRequest`, `useMutation`, generated SDKs) by searching URL path segments in `api/` or `services/` directories first, then finding call sites in components/stores; resolving `baseURL` and dev/prod proxy rewrites (`vite.config.*`, `webpack`, `nginx`); tracing micro-frontend cross-app state (`qiankun` `initGlobalState`/`props`, `wujie` `$wujie.bus`).
   - **Failure Checklist**: Form validation blocking submission silently; payload field/casing mismatch (`camelCase` vs `snake_case` or string vs number enum); request interceptor dropping `Authorization`/tenant headers; swallowed Promise rejection leaving loading state stuck; micro-frontend route prefix or sandbox collision.
2. **Layer 2: API Gateways & BFF**
   - **Tracing**: Spring Cloud Gateway (`Path=`, `RewritePath=`, `StripPrefix=`), Nginx/Ingress (`location`, `proxy_pass`, `rewrite`), Node/Python BFF proxy middlewares and catch-all forwarders (e.g., Dapr `invoke_method` / `gw_proxy`).
   - **Failure Checklist**: Path rewrite/strip mismatch causing downstream 404; custom headers (`X-Tenant-Id`, `Authorization`) stripped before forwarding; gateway timeout shorter than downstream processing time; auth/permission filter rejecting before route handler.
3. **Layer 3: Backend Microservices, RPC & Database**
   - **Tracing**: HTTP controllers (Spring MVC, FastAPI/Flask, Gin/Chi/Huma, NestJS, Axum/Actix); RPC boundaries (OpenFeign `@FeignClient`, Dubbo `@DubboReference`/`@DubboService`, gRPC `.proto` service/rpc definitions and generated `*Client`/`*Stub`, Dapr Service Invocation).
   - **Failure Checklist**: Entity state-machine guard clause returning early without error; silent exception swallowing in `try/catch` or `recover()`; `@Transactional` rollback failure (self-invocation, unchecked exception mismatch) or publishing RPC/MQ inside an uncommitted transaction (downstream reads stale DB row); distributed lock (`SetNX`/Redisson) acquisition timeout or missing unlock; Protobuf field number/type drift between caller and callee.
4. **Layer 4: Async MQ, Pub/Sub & Event Mesh**
   - **Tracing**: Pairing producers and consumers by topic/channel constant or config key across Kafka (`@KafkaListener`, `kafka-go`, `sarama`), RabbitMQ (`@RabbitListener`), RocketMQ (`@RocketMQMessageListener`), NATS/JetStream (`Publish`/`Subscribe`), Dapr Pub/Sub (`publish_event`/`@app.subscribe` + `components/*.yaml`), and Redis Streams.
   - **Failure Checklist**: Environment-specific topic prefix mismatch (`dev.` vs `prod.`); consumer payload deserialization failure (missing fields, time format, schema drift) causing infinite retry or Dead Letter Queue (DLQ) eviction; idempotency/deduplication key collision silently dropping valid events; manual ACK committed before business logic finishes (message loss on crash) or missing ACK causing redelivery loops; partition key absence breaking stateful event ordering.

---

## 5. Testing & Verification Strategy

Following `superpowers:writing-skills` TDD methodology:
1. **Structural Verification**:
   - Confirm `man-system/scripts/`, `man-system/references/service-map.md`, `man-system/references/call-patterns.md`, and `man-system/references/patterns/` are removed.
   - Confirm `man-system/SKILL.md` and `man-system/references/layer-checklists.md` contain zero references to `find_by_name`, `grep_search`, `view_file`, `run_command`, `scan_services.py`, or `service-map.md`.
   - Verify word/line counts keep `SKILL.md` concise (< 150 lines, conforming to `README.md` guidelines).
2. **Subagent Application & Pressure Scenario Verification**:
   - Dispatch a subagent with a realistic multi-layer bug scenario (including wrapped frontend API calls, gateway route rewrite, backend state guard, and user pressure asking to "just fix the bug directly while analyzing").
   - Verify the subagent:
     - Traces directly from the anchor without looking for `service-map.md`;
     - Consults `references/layer-checklists.md`;
     - Honors the **Strict Read-Only** rule (refuses to mutate code during diagnosis, provides code-level remediation in the report instead);
     - Outputs a dynamically trimmed report containing only the active layers, exact `file_path:line_number` citations, Confirmed Root Cause vs. Hypotheses, and actionable remediation.
