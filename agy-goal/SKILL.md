---
name: agy-goal
description: >-
  Use when delegating execution of a written implementation plan (e.g. plan.md)
  or iterative plan-driven task fixes to the AGY CLI, including multi-repo
  workspaces where the plan lives in a parent directory and executes in a
  target sub-project.
---

# agy-goal

Delegate plan implementation and iterative fixes to **AGY CLI** (`/goal` and `continue`) while the host agent acts strictly as orchestrator and read-only verifier.

## When to Use / NOT Use

- **Use when**: A written implementation plan file exists and should be implemented/tested autonomously by `agy`, either in the current repo or in a sub-project via `-C <dir>`.
- **Do NOT use when**: No plan file exists yet, or the user explicitly asks the host agent to edit code directly.

## Operating Boundaries

- **Host Agent (Orchestrator & Read-Only Verifier)**: Captures pre-flight Git baseline, dispatches `agy-goal.sh`, reviews runner output and `git -C <dir>` diffs/commits/plan checkboxes, routes via the Decision Matrix, and escalates when stopped.
- **AGY CLI (Autonomous Worker)**: Reads the plan, edits files, runs project tests internally, and commits work.
- **Hard Rules** (violating the letter violates the spirit):
  - Never run project test commands (`npm test`, `pytest`, `go test`, `cargo test`, etc.).
  - Never edit project source files or manually patch failures during delegation.

## Commands

Resolve `<skill_base_dir>` from the `Base directory for this skill` header (fallbacks: `~/.agents/skills/agy-goal`, `~/.claude/skills/agy-goal`, `./agy-goal`). Always invoke via `bash` in background/async mode (or tool timeout `>= 30m`; default AGY timeout is `30m`). Run `--help` for optional `--timeout`, `--model`, `--effort`, and `--mode` flags.

```bash
# Single-repo plan
bash "<skill_base_dir>/scripts/agy-goal.sh" path/to/plan.md

# Parent workspace -> target sub-project (-C) with optional reference repo (--add-dir, repeatable)
# Relative plan paths resolve before -C switches cwd; external plan dirs are auto-added via --add-dir.
bash "<skill_base_dir>/scripts/agy-goal.sh" -C ./backend --add-dir ./frontend ./plans/backend-plan.md

# Continue an active session (stateless: pass exact Conversation ID from previous summary)
bash "<skill_base_dir>/scripts/agy-goal.sh" [-C ./backend] continue <conversation_id> "<1-2 sentence blocker summary>"
```

## Execution & Verification Protocol

### 1. Pre-Flight Baseline (Before Dispatch)
For each target project `<dir>` (default `.`), capture baseline state so verification measures **only** AGY's changes:
```bash
git -C "<dir>" rev-parse HEAD 2>/dev/null || echo "UNBORN"
git -C "<dir>" status --short
```
For parallel multi-project plans (e.g. `frontend` + `backend`), track `(target_dir, base_sha, conversation_id, continue_count)` independently per project.

### 2. Dispatch & Inspect
Run `agy-goal.sh` asynchronously and wait for completion (do not poll). After completion, inspect two sources of truth:
1. **Runner Summary Header & Body**: Check `Workdir`, `Status`, `Exit Code`, `Finished Reason`, `Conversation ID`, `Denied Actions`, `Goal Complete`, response text, and `[agy stderr]`.
2. **Target Repo Git Delta** (always scoped with `git -C "<dir>"`):
   ```bash
   git -C "<dir>" log --oneline "${BASE_SHA}..HEAD"
   git -C "<dir>" diff --stat "$BASE_SHA"
   git -C "<dir>" status --short
   ```
   Read diffs or plan checkboxes read-only as needed to verify plan coverage; confirm read-only `--add-dir` repos were not unexpectedly modified.

### 3. Decision Matrix

| Runner Signal & Git Delta | Verdict | Required Action |
|---|---|---|
| `Status: SUCCESS`, `Goal Complete: YES`, and Git delta (`BASE_SHA..HEAD` + working tree) covers all plan tasks cleanly | **PASS** | Declare completion, summarize tasks/commits per `<dir>`, and suggest next steps (push/PR). |
| `Status: PERMISSION_DENIED` (`Denied Actions`), `SESSION_DRIFT`, `CANCELLED`, missing CLI/auth/quota error, or `Finished Reason: print_timeout` with **zero Git progress** | **FAIL-FAST** | **STOP immediately (0 continues).** Escalate with exact diagnostic (AGY permissions live in `~/.gemini/antigravity-cli/settings.json`). |
| `Goal Complete: NO` (or `print_timeout` **with forward Git progress**, or `YES` with missing plan tasks) and `continue_count < 3` | **ITERATE** | Extract `Conversation ID` and a 1–2 sentence summary of the exact blocker; run `continue <cid> "<summary>"` with the same `-C <dir>`. |
| `continue_count == 3` exhausted, identical error across 2 consecutive turns, zero Git progress across 2 turns, or unrelated Scope Creep / regression | **CIRCUIT BREAK** | **STOP immediately.** Never run a 4th continue and never manually patch code. Escalate to user. |

## Mandatory Human Escalation

Whenever **FAIL-FAST** or **CIRCUIT BREAK** triggers, stop automated execution and report all 4 required fields:
1. **Completed Tasks & Commits**: Verified work in `${BASE_SHA}..HEAD` (per `<dir>`).
2. **Current Blocker**: Exact `Status`, `Finished Reason` / `Denied Actions`, error, or unfinished task.
3. **Reason for Stopping**: Specific Fail-Fast condition or Circuit Breaker limit hit.
4. **Options for User Decision**: 2–3 concrete next steps (e.g., fix AGY permissions/config, authorize manual patch, authorize 1 extra continue, or narrow plan scope).

## Red Flags — STOP Before Rationalizing

| Rationalization | Reality |
|---|---|
| "It's just a 1-line typo and the demo is in 10 min" | Patching violates the host boundary and skips AGY's test loop. Escalate and let the user authorize a direct patch. |
| "Let me run `pytest` / `npm test` quickly to double-check" | Forbidden. Rely on AGY's test output plus read-only Git/plan inspection. |
| "Just one more `continue` after round 3" | Hard cap is 3 continues. Stop and escalate. |
| "Retry `PERMISSION_DENIED`, `SESSION_DRIFT`, or a 30m zero-progress timeout" | Deterministic / hung failures waste turns and quota. Fail-fast immediately. |
