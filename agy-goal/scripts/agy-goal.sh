#!/usr/bin/env bash
# ==============================================================================
# agy-goal.sh - Multi-turn runner for AGY plan execution
#
# Execution Timeout: 30m
#
# Commands:
#   <plan.md>                                    - Execute implementation plan via /goal
#   continue <conversation_id> [instructions...] - Continue plan implementation or supply feedback
# ==============================================================================

set -uo pipefail

TIMEOUT="30m"

show_help() {
  cat <<'EOF'
Usage:
  agy-goal.sh <path/to/plan.md>                              Implement a plan file via /goal
  agy-goal.sh continue <conversation_id> [instructions...]   Continue a specific AGY session or supply feedback
  agy-goal.sh -h, --help                                     Show this help message

Notes:
  - Execution timeout is set to 30 minutes.
EOF
}

if [ $# -lt 1 ]; then
  show_help >&2
  exit 1
fi

ACTION="$1"
shift

# Check agy CLI
if ! command -v agy >/dev/null 2>&1; then
  echo "[agy-goal] Error: 'agy' CLI is not found in PATH." >&2
  exit 127
fi

PROMPT=""
CMD_EXTRA_ARGS=()

case "$ACTION" in
  -h|--help|help)
    show_help
    exit 0
    ;;

  goal)
    echo "[agy-goal] Note: The 'goal' subcommand has been removed for simplicity." >&2
    echo "Usage: $0 <path/to/plan.md>" >&2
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
    if [[ "$CONV_ID" =~ [[:space:]] ]]; then
      echo "[agy-goal] Error: Invalid <conversation_id> '$CONV_ID' (must not contain whitespace)." >&2
      show_help >&2
      exit 1
    fi

    INSTRUCTIONS="$*"
    echo "=== Continuing AGY Session ($CONV_ID) ==="
    echo "Timeout: $TIMEOUT"
    CMD_EXTRA_ARGS+=(--conversation "$CONV_ID")

    if [ -z "$INSTRUCTIONS" ]; then
      PROMPT="Continue implementing the plan. Check current progress, finish all remaining tasks, and ensure all tests pass until <!-- GOAL_COMPLETE --> is reached."
    elif [[ "$INSTRUCTIONS" == *"<!-- GOAL_COMPLETE -->"* ]] || [[ "$INSTRUCTIONS" == *"Finish remaining tasks"* ]]; then
      echo "Instructions: $INSTRUCTIONS"
      PROMPT="Continue implementing the plan: ${INSTRUCTIONS}"
    else
      echo "Instructions: $INSTRUCTIONS"
      PROMPT="Continue implementing the plan: ${INSTRUCTIONS}. Finish remaining tasks and ensure tests pass until <!-- GOAL_COMPLETE --> is reached."
    fi
    ;;

  *)
    # Check if ACTION itself is a plan file
    if [ -f "$ACTION" ]; then
      PLAN_FILE="$ACTION"
      echo "=== Running AGY Plan Implementation ==="
      echo "Plan:    $PLAN_FILE"
      echo "Timeout: $TIMEOUT"
      PROMPT="/goal Implement Plan @${PLAN_FILE}"
    else
      echo "[agy-goal] Error: Unknown command or plan file not found: '$ACTION'." >&2
      show_help >&2
      exit 1
    fi
    ;;
esac

CMD=(agy --mode accept-edits --print-timeout "$TIMEOUT" --output-format json)
[ ${#CMD_EXTRA_ARGS[@]} -gt 0 ] && CMD+=("${CMD_EXTRA_ARGS[@]}")
CMD+=(-p "$PROMPT")

TMP_OUT="$(mktemp -t agy-out.XXXXXX)"
TMP_ERR="$(mktemp -t agy-err.XXXXXX)"
trap 'rm -f "$TMP_OUT" "$TMP_ERR"' EXIT

CMD_STR="$(printf '%q ' "${CMD[@]}")"
echo "[agy-goal] Executing: ${CMD_STR% }"
AGY_EXIT=0
"${CMD[@]}" > "$TMP_OUT" 2> "$TMP_ERR" || AGY_EXIT=$?

# Parse output and display summary
python3 -c '
import json, sys

out_path, err_path, exit_code_str = sys.argv[1], sys.argv[2], sys.argv[3]
exit_code = int(exit_code_str)

def read_text(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return ""

err_text = read_text(err_path)

try:
    with open(out_path) as f:
        data = json.load(f)
    cid = str(data.get("conversation_id", "") or "").strip()
    status = str(data.get("status", "UNKNOWN") or "UNKNOWN")
    if exit_code != 0 and status == "SUCCESS":
        status = "ERROR"
    duration = float(data.get("duration_seconds", 0) or 0)
    response_text = str(data.get("response", "") or "").strip()
    is_complete = (
        exit_code == 0
        and status == "SUCCESS"
        and "<!-- GOAL_COMPLETE -->" in response_text
    )
    goal_complete = "YES" if is_complete else "NO"
    print("\n" + "=" * 60)
    print("Status:         ", status)
    if cid:
        print("Conversation ID:", cid)
    print(f"Duration:        {duration:.1f}s")
    print("Goal Complete:  ", goal_complete)
    print("=" * 60 + "\n")
    if response_text:
        print(response_text)
    elif err_text:
        print(err_text)
except Exception:
    raw_out = read_text(out_path)
    if raw_out:
        print(raw_out)
    if err_text:
        print(err_text)
' "$TMP_OUT" "$TMP_ERR" "$AGY_EXIT"

exit "$AGY_EXIT"
