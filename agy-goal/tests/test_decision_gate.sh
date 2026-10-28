#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$SCRIPT_DIR/scripts/agy-goal.sh"

echo "=== Test 1: CLI Help output ==="
"$BIN" -h | grep -q "Usage:"
"$BIN" --help | grep -q "agy-goal.sh <path/to/plan.md>"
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
    # Output nothing and exit non-zero (simulating crash)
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
  marker_on_error_exit)
    echo '{"conversation_id":"mock-4","status":"ERROR","duration_seconds":1.0,"response":"Failed tests.\n<!-- GOAL_COMPLETE -->"}'
    exit 1
    ;;
  stderr_only_crash)
    echo "Fatal CLI error on stderr: authentication expired" >&2
    exit 1
    ;;
  echo_args)
    echo "{\"conversation_id\":\"mock-cid-99\",\"status\":\"SUCCESS\",\"duration_seconds\":0.5,\"response\":\"ARGS: $*\"}"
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
echo "PASS: Empty output handled cleanly without script explosion"

echo "=== Test 7: E2E Output rendering for malformed raw output ==="
OUT="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=malformed "$BIN" "$DUMMY_PLAN" 2>&1 || true)"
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

echo "=== Test 12: Continue rejects missing or invalid <conversation_id> ==="
MISSING_CID_OUT="$("$BIN" continue 2>&1 || true)"
echo "$MISSING_CID_OUT" | grep -q "Error: 'continue' requires a <conversation_id>"
INVALID_CID_OUT="$("$BIN" continue "Fix test failure with spaces" 2>&1 || true)"
echo "$INVALID_CID_OUT" | grep -q "Error: Invalid <conversation_id>"
echo "PASS: Missing or invalid conversation_id rejected cleanly"

echo "=== Test 13: Continue prompt includes <!-- GOAL_COMPLETE --> without duplication ==="
CONT_DEFAULT_ARGS="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-123" | grep "^ARGS:")"
echo "$CONT_DEFAULT_ARGS" | grep -q "<!-- GOAL_COMPLETE -->"
CONT_DEDUP_ARGS="$(PATH="$MOCK_DIR:$PATH" MOCK_AGY_MODE=echo_args "$BIN" continue "conv-123" "Fix bug. Finish remaining tasks until <!-- GOAL_COMPLETE --> is reached." | grep "^ARGS:")"
MARKER_COUNT="$(echo "$CONT_DEDUP_ARGS" | grep -o "<!-- GOAL_COMPLETE -->" | wc -l | tr -d ' ')"
[ "$MARKER_COUNT" -eq 1 ]
echo "PASS: Continue prompt includes <!-- GOAL_COMPLETE --> without duplication"

echo "=== All runner tests passed! ==="
