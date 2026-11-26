#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$SCRIPT_DIR/scripts/agy-goal.sh"

echo "=== Test 1: CLI Help output ==="
"$BIN" -h | grep -q "Usage:"
"$BIN" --help | grep -q "agy-goal.sh"
echo "PASS: Help output"

echo "=== Test 2: Missing arguments ==="
OUTPUT="$("$BIN" 2>&1 || true)"
echo "$OUTPUT" | grep -q "Usage:"
echo "PASS: Missing arguments handled"

echo "=== Test 3: Plan file validation ==="
OUTPUT="$("$BIN" nonexistent_plan_file_12345.md 2>&1 || true)"
echo "$OUTPUT" | grep -q "Error: Unknown command or plan file not found"
echo "PASS: Plan file validation handled"

# Setup temporary mock agy environment for E2E tests
MOCK_DIR="$(mktemp -d -t mock-agy.XXXXXX)"
trap 'rm -rf "$MOCK_DIR"' EXIT

cat << 'EOF' > "$MOCK_DIR/agy"
#!/usr/bin/env bash
# Extract --conversation value if provided for realistic resume mocking
REQ_CID="mock-cid-99"
ARGS=("$@")
for ((i=0; i<${#ARGS[@]}; i++)); do
  if [ "${ARGS[$i]}" = "--conversation" ] && [ $((i+1)) -lt ${#ARGS[@]} ]; then
    REQ_CID="${ARGS[$((i+1))]}"
  fi
done

case "${MOCK_AGY_MODE:-completed}" in
  completed)
    echo '{"conversation_id":"mock-1","status":"SUCCESS","duration_seconds":1.5,"response":"All plan tasks implemented successfully.\n<!-- GOAL_COMPLETE -->"}'
    exit 0
    ;;
  error)
    echo '{"conversation_id":"mock-2","status":"ERROR","duration_seconds":1.0,"response":"Test failed on line 12."}'
    exit 1
    ;;
  empty)
    exit 1
    ;;
  malformed)
    echo 'RAW_OUTPUT_NOT_JSON: something broke'
    exit 1
    ;;
  bare_keyword_without_html_comment)
    echo '{"conversation_id":"mock-3","status":"SUCCESS","duration_seconds":1.0,"response":"Working on GOAL_COMPLETE condition but not done yet."}'
    exit 0
    ;;
  quoted_marker_false_positive)
    echo '{"conversation_id":"mock-3b","status":"SUCCESS","duration_seconds":1.0,"response":"Tests still failing. I will not emit `<!-- GOAL_COMPLETE -->` yet.\n```html\n<!-- GOAL_COMPLETE -->\n```\nStill fixing auth middleware."}'
    exit 0
    ;;
  inline_negated_marker)
    echo '{"conversation_id":"mock-3c","status":"SUCCESS","duration_seconds":1.0,"response":"Cannot emit <!-- GOAL_COMPLETE --> because 2 tests failed."}'
    exit 0
    ;;
  cancelled)
    echo '{"conversation_id":"mock-cancel","status":"SUCCESS","duration_seconds":2.0,"response":"Stopping as requested.\n<!-- GOAL_CANCELLED -->"}'
    exit 0
    ;;
  marker_on_error_exit)
    echo '{"conversation_id":"mock-4","status":"ERROR","duration_seconds":1.0,"response":"Failed tests.\n<!-- GOAL_COMPLETE -->"}'
    exit 1
    ;;
  stderr_only_crash)
    echo "Fatal CLI error on stderr: authentication expired" >&2
    exit 1
    ;;
  permission_denied)
    echo '{"conversation_id":"mock-perm","status":"SUCCESS","duration_seconds":4.3,"response":"","denied_actions":[{"action":"command","display_name":"Bash"}]}'
    echo 'jetski: no output produced — a tool required the "command" permission that headless mode cannot prompt for, so it was auto-denied.' >&2
    exit 0
    ;;
  print_timeout)
    echo '{"conversation_id":"mock-to","status":"ERROR","response":"","error":"print timeout after 30m with the turn still in progress; the response is partial","duration_seconds":1800.0,"finished_reason":"print_timeout"}'
    echo '[agy] print timeout after 30m with turn in progress; returning partial output' >&2
    exit 3
    ;;
  session_drift)
    echo '{"conversation_id":"brand-new-uuid-999","status":"SUCCESS","duration_seconds":2.8,"response":"Hello! How can I help you today?"}'
    echo "warning: conversation \"${REQ_CID}\" not found" >&2
    exit 0
    ;;
  response_with_stderr_warning)
    echo '{"conversation_id":"mock-warn","status":"SUCCESS","duration_seconds":2.0,"response":"Task completed.\n<!-- GOAL_COMPLETE -->"}'
    echo 'warning: --mode auto is not available for this account; continuing in the default mode.' >&2
    exit 0
    ;;
  echo_args)
    python3 -c '
import json, os, sys
cid = sys.argv[1]
args = sys.argv[2:]
print(json.dumps({
    "conversation_id": cid,
    "status": "SUCCESS",
    "duration_seconds": 0.5,
    "response": "PWD: " + os.getcwd() + "\nARGS: " + " ".join(args)
}))
' "$REQ_CID" "$@"
    exit 0
    ;;
esac
EOF
chmod +x "$MOCK_DIR/agy"

DUMMY_PLAN="$MOCK_DIR/test_plan.md"
echo "# Dummy Test Plan" > "$DUMMY_PLAN"

echo "=== Test 4: E2E Output rendering for success status ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=completed "$BIN" "$DUMMY_PLAN")"
echo "$OUT" | grep -q "Status:          SUCCESS"
echo "$OUT" | grep -q "Conversation ID: mock-1"
echo "$OUT" | grep -q "Goal Complete:   YES"
echo "$OUT" | grep -q "All plan tasks implemented successfully."
echo "PASS: Success status rendered correctly"

echo "=== Test 5: E2E Output rendering for error status ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=error "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT" | grep -q "Status:          ERROR"
echo "$OUT" | grep -q "Goal Complete:   NO"
echo "$OUT" | grep -q "Test failed on line 12."
echo "PASS: Error status rendered correctly"

echo "=== Test 6: E2E Output rendering for empty output crash ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=empty "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT" | grep -q "Status:          ERROR"
echo "$OUT" | grep -q "Goal Complete:   NO"
echo "PASS: Empty output handled cleanly with structured error header"

echo "=== Test 7: E2E Output rendering for malformed raw output ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=malformed "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT" | grep -q "Status:          ERROR"
echo "$OUT" | grep -q "RAW_OUTPUT_NOT_JSON: something broke"
echo "PASS: Malformed raw output fallback rendered correctly"

echo "=== Test 8: Reject bare GOAL_COMPLETE without HTML comment marker ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=bare_keyword_without_html_comment "$BIN" "$DUMMY_PLAN")"
echo "$OUT" | grep -q "Goal Complete:   NO"
echo "PASS: Bare GOAL_COMPLETE without HTML comment is not treated as complete"

echo "=== Test 9: Reject HTML comment marker when exit code or status is ERROR ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=marker_on_error_exit "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT" | grep -q "Goal Complete:   NO"
echo "PASS: Marker on error exit is not treated as complete"

echo "=== Test 10: Capture stderr output when agy crashes with empty stdout ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=stderr_only_crash "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT" | grep -q "Fatal CLI error on stderr: authentication expired"
echo "PASS: Stderr output captured on crash"

echo "=== Test 11: Stateless continue with explicit <conversation_id> ==="
CONT_OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-session-A" "Fix line 10")"
echo "$CONT_OUT" | grep -q -- "--conversation conv-session-A"
echo "$CONT_OUT" | grep -q "Fix line 10"
CONT_OUT_B="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-session-B")"
echo "$CONT_OUT_B" | grep -q -- "--conversation conv-session-B"
echo "PASS: Stateless continue binds explicit conversation_id without conflict"

echo "=== Test 12: Continue rejects missing, invalid, or flag-like <conversation_id> ==="
MISSING_CID_OUT="$("$BIN" continue 2>&1 || true)"
echo "$MISSING_CID_OUT" | grep -q "Error: 'continue' requires a <conversation_id>"
INVALID_CID_OUT="$("$BIN" continue "Fix test failure with spaces" 2>&1 || true)"
echo "$INVALID_CID_OUT" | grep -q "Error: Invalid <conversation_id>"
FLAG_CID_OUT="$("$BIN" continue "--malicious-flag" 2>&1 || true)"
echo "$FLAG_CID_OUT" | grep -q "Error: Invalid <conversation_id>"
echo "PASS: Missing, invalid, or flag-like conversation_id rejected cleanly"

echo "=== Test 13: Continue prompt reactivates /goal and includes <!-- GOAL_COMPLETE --> without duplication ==="
CONT_DEFAULT_ARGS="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-123" | grep "^ARGS:")"
echo "$CONT_DEFAULT_ARGS" | grep -q "/goal "
echo "$CONT_DEFAULT_ARGS" | grep -q "<!-- GOAL_COMPLETE -->"
CONT_DEDUP_ARGS="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-123" "Fix bug. Finish remaining tasks until <!-- GOAL_COMPLETE --> is reached." | grep "^ARGS:")"
MARKER_COUNT="$(echo "$CONT_DEDUP_ARGS" | grep -o "<!-- GOAL_COMPLETE -->" | wc -l | tr -d ' ')"
[ "$MARKER_COUNT" -eq 1 ]
CONT_NODOUBLE_GOAL="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-123" "/goal Fix bug" | grep "^ARGS:")"
GOAL_COUNT="$(echo "$CONT_NODOUBLE_GOAL" | grep -o "/goal" | wc -l | tr -d ' ')"
[ "$GOAL_COUNT" -eq 1 ]
echo "PASS: Continue prompt reactivates /goal without duplication"

echo "=== Test 14: Reject quoted, fenced-code-block, and mid-sentence GOAL_COMPLETE false positives ==="
OUT_Q="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=quoted_marker_false_positive "$BIN" "$DUMMY_PLAN")"
echo "$OUT_Q" | grep -q "Goal Complete:   NO"
OUT_I="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=inline_negated_marker "$BIN" "$DUMMY_PLAN")"
echo "$OUT_I" | grep -q "Goal Complete:   NO"
echo "PASS: Quoted, fenced, and mid-sentence markers are not falsely treated as complete"

echo "=== Test 15: Detect GOAL_CANCELLED marker ==="
OUT_C="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=cancelled "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
echo "$OUT_C" | grep -q "Status:          CANCELLED"
echo "$OUT_C" | grep -q "Goal Complete:   CANCELLED"
echo "PASS: GOAL_CANCELLED detected and surfaced"

echo "=== Test 16: Detect denied_actions as PERMISSION_DENIED with non-zero exit ==="
PERM_EXIT=0
OUT_P="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=permission_denied "$BIN" "$DUMMY_PLAN" 2>&1)" || PERM_EXIT=$?
[ "$PERM_EXIT" -eq 4 ]
echo "$OUT_P" | grep -q "Status:          PERMISSION_DENIED"
echo "$OUT_P" | grep -q "Denied Actions:  command (Bash)"
echo "$OUT_P" | grep -q "Goal Complete:   NO"
echo "$OUT_P" | grep -q "auto-denied"
echo "PASS: Permission denial overrides false SUCCESS and exits 4"

echo "=== Test 17: Surface finished_reason and error on print_timeout ==="
TO_EXIT=0
OUT_TO="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=print_timeout "$BIN" "$DUMMY_PLAN" 2>&1)" || TO_EXIT=$?
[ "$TO_EXIT" -eq 3 ]
echo "$OUT_TO" | grep -q "Status:          ERROR"
echo "$OUT_TO" | grep -q "Finished Reason: print_timeout"
echo "$OUT_TO" | grep -q "Goal Complete:   NO"
echo "$OUT_TO" | grep -q "print timeout after 30m"
echo "PASS: print_timeout error and finished_reason rendered"

echo "=== Test 18: Detect SESSION_DRIFT when continue starts a different conversation ==="
DRIFT_EXIT=0
OUT_DRIFT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=session_drift "$BIN" continue "requested-cid-123" "Keep going" 2>&1)" || DRIFT_EXIT=$?
[ "$DRIFT_EXIT" -eq 5 ]
echo "$OUT_DRIFT" | grep -q "Status:          SESSION_DRIFT"
echo "$OUT_DRIFT" | grep -q "Goal Complete:   NO"
echo "$OUT_DRIFT" | grep -q "requested-cid-123"
echo "$OUT_DRIFT" | grep -q "brand-new-uuid-999"
echo "PASS: Session drift detected and fails fast with exit 5"

echo "=== Test 19: Preserve stderr warnings even when response is non-empty ==="
OUT_W="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=response_with_stderr_warning "$BIN" "$DUMMY_PLAN")"
echo "$OUT_W" | grep -q "Goal Complete:   YES"
echo "$OUT_W" | grep -q "Task completed."
echo "$OUT_W" | grep -q "not available for this account"
echo "PASS: Stderr warnings preserved alongside non-empty response"

echo "=== Test 20: Multi-directory execution with -C / --cwd and --add-dir ==="
MULTI_ROOT="$MOCK_DIR/workspace"
mkdir -p "$MULTI_ROOT/plans" "$MULTI_ROOT/backend" "$MULTI_ROOT/frontend"
echo "# Backend Plan" > "$MULTI_ROOT/plans/backend-plan.md"
BACKEND_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$MULTI_ROOT/backend")"
FRONTEND_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$MULTI_ROOT/frontend")"
PLANS_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$MULTI_ROOT/plans")"
MULTI_OUT="$(
  cd "$MULTI_ROOT"
  PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" -C ./backend --add-dir ./frontend ./plans/backend-plan.md
)"
echo "$MULTI_OUT" | grep -q "Workdir:         $BACKEND_REAL"
echo "$MULTI_OUT" | grep -q "PWD: $BACKEND_REAL"
echo "$MULTI_OUT" | grep -q -- "--add-dir $FRONTEND_REAL"
echo "$MULTI_OUT" | grep -q -- "--add-dir $PLANS_REAL"
echo "$MULTI_OUT" | grep -q "@${PLANS_REAL}/backend-plan.md"
echo "PASS: -C switches workdir, resolves relative plan, and auto-adds external plan dir + explicit --add-dir"

echo "=== Test 21: -C works with continue and validates nonexistent dirs / unknown flags ==="
CONT_C_OUT="$(
  cd "$MULTI_ROOT"
  PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" --cwd ./backend continue "conv-multi-1" "Fix test"
)"
echo "$CONT_C_OUT" | grep -q "Workdir:         $BACKEND_REAL"
echo "$CONT_C_OUT" | grep -q "PWD: $BACKEND_REAL"
echo "$CONT_C_OUT" | grep -q -- "--conversation conv-multi-1"

BAD_DIR_OUT="$("$BIN" -C "$MOCK_DIR/no-such-dir" "$DUMMY_PLAN" 2>&1 || true)"
echo "$BAD_DIR_OUT" | grep -q "Target directory not found"
BAD_FLAG_OUT="$("$BIN" --unknown-flag "$DUMMY_PLAN" 2>&1 || true)"
echo "$BAD_FLAG_OUT" | grep -q "Unknown option"
echo "PASS: -C continue, missing target dir, and unknown flag validation work"

echo "=== Test 22: Optional CLI & env overrides (--timeout, --model, --effort, --mode) ==="
OVR_OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" --timeout 15m --model gemini-4 --effort high --mode auto "$DUMMY_PLAN")"
echo "$OVR_OUT" | grep -q -- "--print-timeout 15m"
echo "$OVR_OUT" | grep -q -- "--model gemini-4"
echo "$OVR_OUT" | grep -q -- "--effort high"
echo "$OVR_OUT" | grep -q -- "--mode auto"

ENV_OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args AGY_TIMEOUT=20m AGY_MODEL=test-model AGY_EFFORT=medium AGY_MODE=accept-edits "$BIN" "$DUMMY_PLAN")"
echo "$ENV_OUT" | grep -q -- "--print-timeout 20m"
echo "$ENV_OUT" | grep -q -- "--model test-model"
echo "$ENV_OUT" | grep -q -- "--effort medium"
echo "PASS: CLI flags and environment overrides passed through cleanly"

echo "=== Test 23: Plan path with spaces handled without broken @ token ==="
SPACE_PLAN="$MOCK_DIR/my plan with spaces.md"
echo "# Spaced Plan" > "$SPACE_PLAN"
SPACE_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$SPACE_PLAN")"
SPACE_OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" "$SPACE_PLAN")"
echo "$SPACE_OUT" | grep -q "$SPACE_REAL"
! echo "$SPACE_OUT" | grep -q "@$SPACE_REAL"
echo "PASS: Plan path with spaces quoted instead of broken @-mention"

echo "=== All runner tests passed! ==="
