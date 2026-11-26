#!/usr/bin/env bash
# ==============================================================================
# agy-goal.sh - Multi-turn, multi-directory runner for AGY plan execution
#
# Default Execution Timeout: 30m (override via --timeout or AGY_TIMEOUT)
#
# Commands:
#   [options] <plan.md>                                    - Execute plan via /goal
#   [options] continue <conversation_id> [instructions...] - Continue session via /goal
# ==============================================================================

set -uo pipefail

TIMEOUT="${AGY_TIMEOUT:-30m}"
MODE="${AGY_MODE:-accept-edits}"
MODEL="${AGY_MODEL:-}"
EFFORT="${AGY_EFFORT:-}"
TARGET_DIR=""
ADD_DIRS=()

show_help() {
  cat <<'EOF'
Usage:
  agy-goal.sh [options] <path/to/plan.md>                              Implement a plan file via /goal
  agy-goal.sh [options] continue <conversation_id> [instructions...]   Continue a specific AGY session via /goal
  agy-goal.sh -h, --help                                               Show this help message

Options:
  -C, --cwd <dir>          Run AGY inside target project directory (default: current directory)
  --add-dir <dir>          Add an extra workspace directory to AGY (repeatable)
  --timeout <duration>     Override print timeout (default: $AGY_TIMEOUT or 30m)
  --model <model>          Override AGY model (default: $AGY_MODEL if set)
  --effort <level>         Override AGY reasoning effort (default: $AGY_EFFORT if set)
  --mode <mode>            Override AGY execution mode (default: $AGY_MODE or accept-edits)

Notes:
  - Relative <plan.md> and --add-dir paths are resolved before switching into -C/--cwd.
  - If <plan.md> lives outside -C/--cwd, its parent directory is auto-added via --add-dir.
  - Exit codes: 0=ok, 1=usage/arg error, 3=agy print_timeout, 4=permission denied, 5=session drift, 127=missing dependency.
EOF
}

require_opt_val() {
  local opt="$1"
  local val="${2:-}"
  if [ -z "$val" ]; then
    echo "[agy-goal] Error: Option '$opt' requires a non-empty value." >&2
    show_help >&2
    exit 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help)
      show_help
      exit 0
      ;;
    -C|--cwd)
      require_opt_val "$1" "${2:-}"
      TARGET_DIR="$2"
      shift 2
      ;;
    -C=*|--cwd=*)
      TARGET_DIR="${1#*=}"
      require_opt_val "${1%%=*}" "$TARGET_DIR"
      shift
      ;;
    --add-dir)
      require_opt_val "$1" "${2:-}"
      ADD_DIRS+=("$2")
      shift 2
      ;;
    --add-dir=*)
      VAL="${1#*=}"
      require_opt_val "--add-dir" "$VAL"
      ADD_DIRS+=("$VAL")
      shift
      ;;
    --timeout)
      require_opt_val "$1" "${2:-}"
      TIMEOUT="$2"
      shift 2
      ;;
    --timeout=*)
      TIMEOUT="${1#*=}"
      require_opt_val "--timeout" "$TIMEOUT"
      shift
      ;;
    --model)
      require_opt_val "$1" "${2:-}"
      MODEL="$2"
      shift 2
      ;;
    --model=*)
      MODEL="${1#*=}"
      require_opt_val "--model" "$MODEL"
      shift
      ;;
    --effort)
      require_opt_val "$1" "${2:-}"
      EFFORT="$2"
      shift 2
      ;;
    --effort=*)
      EFFORT="${1#*=}"
      require_opt_val "--effort" "$EFFORT"
      shift
      ;;
    --mode)
      require_opt_val "$1" "${2:-}"
      MODE="$2"
      shift 2
      ;;
    --mode=*)
      MODE="${1#*=}"
      require_opt_val "--mode" "$MODE"
      shift
      ;;
    --)
      shift
      break
      ;;
    -*)
      echo "[agy-goal] Error: Unknown option '$1'." >&2
      show_help >&2
      exit 1
      ;;
    *)
      break
      ;;
  esac
done

if [ $# -lt 1 ]; then
  show_help >&2
  exit 1
fi

ACTION="$1"
shift

if [ "$ACTION" = "help" ]; then
  show_help
  exit 0
fi

# Check required CLIs
if ! command -v agy >/dev/null 2>&1; then
  echo "[agy-goal] Error: 'agy' CLI is not found in PATH." >&2
  exit 127
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "[agy-goal] Error: 'python3' is required but not found in PATH." >&2
  exit 127
fi

realpath_py() {
  python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"
}

# Resolve target working directory before switching cwd
if [ -n "$TARGET_DIR" ]; then
  if [ ! -d "$TARGET_DIR" ]; then
    echo "[agy-goal] Error: Target directory not found: '$TARGET_DIR'." >&2
    exit 1
  fi
  WORK_DIR="$(realpath_py "$TARGET_DIR")"
else
  WORK_DIR="$(realpath_py "$PWD")"
fi

RESOLVED_ADD_DIRS=()
append_add_dir() {
  local candidate="$1"
  if [ -z "$candidate" ] || [ "$candidate" = "$WORK_DIR" ]; then
    return 0
  fi
  if [ ${#RESOLVED_ADD_DIRS[@]} -gt 0 ]; then
    local existing
    for existing in "${RESOLVED_ADD_DIRS[@]}"; do
      if [ "$existing" = "$candidate" ]; then
        return 0
      fi
    done
  fi
  RESOLVED_ADD_DIRS+=("$candidate")
}

if [ ${#ADD_DIRS[@]} -gt 0 ]; then
  for d in "${ADD_DIRS[@]}"; do
    if [ ! -d "$d" ]; then
      echo "[agy-goal] Error: Additional directory not found: '$d'." >&2
      exit 1
    fi
    append_add_dir "$(realpath_py "$d")"
  done
fi

PROMPT=""
CMD_EXTRA_ARGS=()
REQUESTED_CONV_ID=""

case "$ACTION" in
  goal)
    echo "[agy-goal] Note: The 'goal' subcommand has been removed for simplicity." >&2
    echo "Usage: $0 [options] <path/to/plan.md>" >&2
    exit 1
    ;;

  continue)
    if [ $# -lt 1 ] || [ -z "${1:-}" ]; then
      echo "[agy-goal] Error: 'continue' requires a <conversation_id>." >&2
      show_help >&2
      exit 1
    fi
    CONV_ID="$1"
    shift
    if [[ "$CONV_ID" =~ [[:space:]] ]] || [[ "$CONV_ID" == -* ]]; then
      echo "[agy-goal] Error: Invalid <conversation_id> '$CONV_ID' (must not contain whitespace or start with '-')." >&2
      show_help >&2
      exit 1
    fi

    REQUESTED_CONV_ID="$CONV_ID"
    INSTRUCTIONS="$*"
    echo "=== Continuing AGY Session ($CONV_ID) ==="
    echo "Workdir: $WORK_DIR"
    echo "Timeout: $TIMEOUT"
    CMD_EXTRA_ARGS+=(--conversation "$CONV_ID")

    CLEAN_INST="$INSTRUCTIONS"
    if [[ "$CLEAN_INST" == "/goal "* ]]; then
      CLEAN_INST="${CLEAN_INST#/goal }"
    elif [[ "$CLEAN_INST" == "/goal" ]]; then
      CLEAN_INST=""
    fi

    if [ -z "$CLEAN_INST" ]; then
      PROMPT="/goal Continue implementing the plan. Check current progress, finish all remaining tasks, and verify all tests pass before emitting <!-- GOAL_COMPLETE -->."
    elif [[ "$CLEAN_INST" == *"<!-- GOAL_COMPLETE -->"* ]] || [[ "$CLEAN_INST" == *"Finish remaining tasks"* ]]; then
      echo "Instructions: $INSTRUCTIONS"
      PROMPT="/goal Continue implementing the plan: ${CLEAN_INST}"
    else
      echo "Instructions: $INSTRUCTIONS"
      PROMPT="/goal Continue implementing the plan: ${CLEAN_INST}. Finish remaining tasks and verify tests pass before emitting <!-- GOAL_COMPLETE -->."
    fi
    ;;

  *)
    # Check if ACTION itself is a plan file (resolved relative to caller cwd)
    if [ -f "$ACTION" ]; then
      PLAN_ABS="$(realpath_py "$ACTION")"
      PLAN_DIR="$(dirname "$PLAN_ABS")"
      HOME_REAL="$(realpath_py "${HOME:-/}")"
      if [[ "$PLAN_ABS" != "$WORK_DIR"/* ]] && [ "$PLAN_DIR" != "/" ] && [ "$PLAN_DIR" != "$HOME_REAL" ]; then
        append_add_dir "$PLAN_DIR"
      fi

      echo "=== Running AGY Plan Implementation ==="
      echo "Workdir: $WORK_DIR"
      echo "Plan:    $PLAN_ABS"
      echo "Timeout: $TIMEOUT"

      if [[ "$PLAN_ABS" =~ [[:space:]] ]]; then
        PROMPT="/goal Implement the plan at path: \"${PLAN_ABS}\""
      else
        PROMPT="/goal Implement Plan @${PLAN_ABS}"
      fi
    else
      echo "[agy-goal] Error: Unknown command or plan file not found: '$ACTION'." >&2
      show_help >&2
      exit 1
    fi
    ;;
esac

CMD=(agy --mode "$MODE" --print-timeout "$TIMEOUT" --output-format json)
[ -n "$MODEL" ] && CMD+=(--model "$MODEL")
[ -n "$EFFORT" ] && CMD+=(--effort "$EFFORT")
if [ ${#RESOLVED_ADD_DIRS[@]} -gt 0 ]; then
  for dir in "${RESOLVED_ADD_DIRS[@]}"; do
    CMD+=(--add-dir "$dir")
  done
fi
if [ ${#CMD_EXTRA_ARGS[@]} -gt 0 ]; then
  CMD+=("${CMD_EXTRA_ARGS[@]}")
fi
CMD+=(-p "$PROMPT")

TMP_OUT="$(mktemp -t agy-out.XXXXXX)"
TMP_ERR="$(mktemp -t agy-err.XXXXXX)"
trap 'rm -f "$TMP_OUT" "$TMP_ERR"' EXIT

CMD_STR="$(printf '%q ' "${CMD[@]}")"
echo "[agy-goal] Executing in $WORK_DIR: ${CMD_STR% }"

AGY_EXIT=0
(
  cd "$WORK_DIR" && "${CMD[@]}"
) > "$TMP_OUT" 2> "$TMP_ERR" || AGY_EXIT=$?

# Parse output, detect failure conditions, and display structured summary
FINAL_EXIT=0
python3 -c '
import json, re, sys

out_path, err_path, exit_code_str, work_dir, requested_cid = sys.argv[1:6]
exit_code = int(exit_code_str)

def read_text(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except Exception:
        return ""

def detect_goal_marker(text):
    if not text:
        return "NO"
    # Strip fenced code blocks and inline code spans to avoid quoted examples
    cleaned = re.sub(r"```[\s\S]*?```", "", text)
    cleaned = re.sub(r"`[^`\n]+`", "", cleaned)
    lines = [line.strip() for line in cleaned.splitlines() if line.strip()]
    tail = lines[-3:] if len(lines) > 3 else lines
    for line in reversed(tail):
        if re.search(r"(?:^|\s)<!--\s*GOAL_CANCELLED\s*-->\s*$", line):
            return "CANCELLED"
        if re.search(r"(?:^|\s)<!--\s*GOAL_COMPLETE\s*-->\s*$", line):
            return "YES"
    return "NO"

def format_denied(actions):
    items = []
    for a in actions:
        if isinstance(a, dict):
            action = str(a.get("action", "") or "").strip()
            display = str(a.get("display_name", "") or "").strip()
            if action and display:
                items.append(f"{action} ({display})")
            elif action or display:
                items.append(action or display)
        elif a:
            items.append(str(a))
    return ", ".join(items)

def print_header(work_dir, status, eff_exit, finished_reason, cid, duration, denied_str, goal_complete):
    print("\n" + "=" * 60)
    print("Workdir:        ", work_dir)
    print("Status:         ", status)
    print("Exit Code:      ", eff_exit)
    if finished_reason:
        print("Finished Reason:", finished_reason)
    if cid:
        print("Conversation ID:", cid)
    if duration is not None:
        print(f"Duration:        {duration:.1f}s")
    if denied_str:
        print("Denied Actions: ", denied_str)
    print("Goal Complete:  ", goal_complete)
    print("=" * 60 + "\n")

err_text = read_text(err_path)

try:
    with open(out_path, encoding="utf-8", errors="replace") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("JSON root is not an object")

    cid = str(data.get("conversation_id", "") or "").strip()
    status = str(data.get("status", "UNKNOWN") or "UNKNOWN").strip()
    duration = float(data.get("duration_seconds", 0) or 0)
    response_text = str(data.get("response", "") or "").strip()
    error_msg = str(data.get("error", "") or "").strip()
    finished_reason = str(data.get("finished_reason", "") or "").strip()
    denied_actions = data.get("denied_actions") or []
    denied_str = format_denied(denied_actions) if isinstance(denied_actions, list) else str(denied_actions)

    eff_exit = exit_code
    extra_notes = []

    is_drift = False
    if requested_cid:
        if cid and cid != requested_cid:
            is_drift = True
        elif "not found" in err_text.lower() and requested_cid.lower() in err_text.lower():
            is_drift = True

    if is_drift:
        status = "SESSION_DRIFT"
        eff_exit = exit_code if exit_code != 0 else 5
        goal_complete = "NO"
        actual_cid = cid or "unknown"
        extra_notes.append(
            f"[agy-goal] Session drift detected: requested conversation '\''{requested_cid}'\'' was not found; "
            f"AGY started a new session '\''{actual_cid}'\'' instead of resuming."
        )
    elif denied_str:
        status = "PERMISSION_DENIED"
        eff_exit = exit_code if exit_code != 0 else 4
        goal_complete = "NO"
        extra_notes.append(
            "[agy-goal] Tool action auto-denied in headless mode. "
            "Configure toolPermission=\"always-proceed\" or add permissions.allow rules in ~/.gemini/antigravity-cli/settings.json."
        )
    else:
        if eff_exit != 0 and status == "SUCCESS":
            status = "ERROR"
        if eff_exit == 0 and status == "SUCCESS":
            marker = detect_goal_marker(response_text)
            if marker == "CANCELLED":
                status = "CANCELLED"
                goal_complete = "CANCELLED"
            else:
                goal_complete = marker
        else:
            goal_complete = "NO"

    print_header(work_dir, status, eff_exit, finished_reason, cid, duration, denied_str, goal_complete)

    for note in extra_notes:
        print(note)
    if error_msg and error_msg != response_text:
        print(f"[agy error] {error_msg}")
    if response_text:
        print(response_text)
    if err_text:
        if response_text or error_msg or extra_notes:
            print("\n[agy stderr]")
        print(err_text)

    sys.exit(eff_exit)
except Exception:
    eff_exit = exit_code if exit_code != 0 else 1
    print_header(work_dir, "ERROR", eff_exit, "", "", None, "", "NO")
    raw_out = read_text(out_path)
    if raw_out:
        print(raw_out)
    if err_text:
        if raw_out:
            print("\n[agy stderr]")
        print(err_text)
    sys.exit(eff_exit)
' "$TMP_OUT" "$TMP_ERR" "$AGY_EXIT" "$WORK_DIR" "$REQUESTED_CONV_ID" || FINAL_EXIT=$?

exit "$FINAL_EXIT"
