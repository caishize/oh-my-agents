#!/usr/bin/env bash
#
# Unit tests for oh-my-agents hooks.
# Run: bash tests/test-hooks.sh
#
# Uses a minimal test harness — no external dependencies required.
# Each test feeds JSON input to a hook on stdin and checks the exit code.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOKS_DIR="${SCRIPT_DIR}/../hooks"

# Tier 1 of get_project_dir reads $CLAUDE_PROJECT_DIR. Under a real session it is set to
# THIS repo, which would win for every fixture below. Unset it; the tier-1 test sets it
# explicitly for the one case that asserts its precedence.
unset CLAUDE_PROJECT_DIR

GIT_Q() { git -c user.email=t@t -c user.name=t "$@"; }

assert_true() {
    local name="$1"; shift
    TOTAL=$((TOTAL + 1))
    if "$@"; then
        PASS=$((PASS + 1)); echo "PASS: $name"
    else
        FAIL=$((FAIL + 1)); echo "FAIL: $name"
    fi
}

PASS=0
FAIL=0
TOTAL=0

# --- Test harness ---

run_test() {
    local name="$1"
    local hook="$2"
    local input="$3"
    local expected_exit="$4"
    local expected_stderr_pattern="${5:-}"

    TOTAL=$((TOTAL + 1))

    local actual_exit=0
    local stderr_output
    stderr_output=$(echo "$input" | bash "$HOOKS_DIR/$hook" 2>&1 >/dev/null) || actual_exit=$?

    if [ "$actual_exit" != "$expected_exit" ]; then
        FAIL=$((FAIL + 1))
        echo "FAIL: $name"
        echo "  Expected exit $expected_exit, got $actual_exit"
        echo "  Stderr: $stderr_output"
        return
    fi

    if [ -n "$expected_stderr_pattern" ] && [ "$expected_exit" = "2" ]; then
        if ! grep -qE "$expected_stderr_pattern" <<< "$stderr_output"; then
            FAIL=$((FAIL + 1))
            echo "FAIL: $name"
            echo "  Expected stderr matching: $expected_stderr_pattern"
            echo "  Got: $stderr_output"
            return
        fi
    fi

    PASS=$((PASS + 1))
    echo "PASS: $name"
}

echo "=== oh-my-agents Hook Tests ==="
echo ""

# =============================================
# arch-check.sh tests
# =============================================

echo "--- arch-check.sh ---"

run_test "arch-check: allow non-layer file" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/tmp/foo.ts","new_string":"import x from \"y\""}}' \
    0

run_test "arch-check: allow same-layer import" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/types/foo.ts","new_string":"import { Bar } from \"../types/bar\""}}' \
    0

run_test "arch-check: allow lower-layer import" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/service/foo.ts","new_string":"import { Bar } from \"../types/bar\""}}' \
    0

run_test "arch-check: block higher-layer import (types importing from ui)" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/types/foo.ts","new_string":"import { Component } from \"../components/bar\""}}' \
    2 \
    "Layer violation"

run_test "arch-check: block service importing from ui" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/service/auth.ts","new_string":"import { Button } from \"../ui/button\""}}' \
    2 \
    "Layer violation"

run_test "arch-check: allow empty content" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/types/foo.ts","new_string":""}}' \
    0

run_test "arch-check: allow empty file_path" \
    "arch-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"","new_string":"import x"}}' \
    0

# =============================================
# safety-check.sh tests
# =============================================

echo ""
echo "--- safety-check.sh ---"

run_test "safety: allow normal code" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"const x = process.env.API_KEY"}}' \
    0

run_test "safety: block hardcoded password" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"password = \"hunter2\""}}' \
    2 \
    "Hardcoded credential"

run_test "safety: block AWS key" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"const key = \"AKIAIOSFODNN7EXAMPLE\""}}' \
    2 \
    "AWS Access Key"

run_test "safety: block GitHub token" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"token = \"ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij\""}}' \
    2 \
    "GitHub Personal Access Token"

run_test "safety: skip test files" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/__tests__/auth.test.ts","new_string":"password = \"test123\""}}' \
    0

run_test "safety: skip commented-out secrets" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"// password = \"hunter2\""}}' \
    0

run_test "safety: block API key assignment" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/config.ts","new_string":"api_key = \"sk-proj-abc123def456ghi789\""}}' \
    2 \
    "Hardcoded API key"

# =============================================
# bash-safety-check.sh tests
# =============================================

echo ""
echo "--- bash-safety-check.sh ---"

run_test "bash-safety: allow normal command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"npm test"}}' \
    0

run_test "bash-safety: block AWS key in command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"aws s3 ls --access-key AKIAIOSFODNN7EXAMPLE"}}' \
    2 \
    "AWS Access Key"

run_test "bash-safety: block GitHub token in curl" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"curl -H \"Authorization: ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghij\""}}' \
    2 \
    "GitHub token"

run_test "bash-safety: allow env var in Authorization" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"curl -H \"Authorization: Bearer $TOKEN\""}}' \
    0

run_test "bash-safety: allow env var with braces in Authorization" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"curl -H \"Authorization: Bearer ${MY_TOKEN}\""}}' \
    0

run_test "bash-safety: allow empty command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":""}}' \
    0

# =============================================
# session-metrics.sh tests
# =============================================

echo ""
echo "--- session-metrics.sh ---"

# session-metrics always exits 0 (never blocks)
run_test "metrics: always exits 0 for valid input" \
    "session-metrics.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/tmp/test.ts"},"cwd":"/tmp"}' \
    0

run_test "metrics: always exits 0 for empty input" \
    "session-metrics.sh" \
    '{"tool_name":"Bash","tool_input":{}}' \
    0

# =============================================
# common.sh library tests
# =============================================

echo ""
echo "--- lib/common.sh ---"

# Test resolve_layer via sourcing
test_resolve_layer() {
    local path="$1"
    local expected="$2"
    local name="$3"

    TOTAL=$((TOTAL + 1))

    # Source common.sh and test resolve_layer
    local actual
    actual=$(
        HARNESS_LAYER_DIRS=""
        source "${HOOKS_DIR}/lib/common.sh"
        resolve_layer "$path"
    )

    if [ "$actual" = "$expected" ]; then
        PASS=$((PASS + 1))
        echo "PASS: $name"
    else
        FAIL=$((FAIL + 1))
        echo "FAIL: $name"
        echo "  Expected: '$expected', Got: '$actual'"
    fi
}

test_resolve_layer "/project/src/types/user.ts" "types" "resolve_layer: types directory"
test_resolve_layer "/project/src/models/user.ts" "types" "resolve_layer: models maps to types"
test_resolve_layer "/project/src/config/db.ts" "config" "resolve_layer: config directory"
test_resolve_layer "/project/src/repository/users.ts" "repo" "resolve_layer: repository maps to repo"
test_resolve_layer "/project/src/services/auth.ts" "service" "resolve_layer: services maps to service"
test_resolve_layer "/project/src/api/routes.ts" "runtime" "resolve_layer: api maps to runtime"
test_resolve_layer "/project/src/components/button.tsx" "ui" "resolve_layer: components maps to ui"
test_resolve_layer "/project/src/utils/helper.ts" "" "resolve_layer: unknown path returns empty"

# =============================================
# safety-check.sh — additional edge case tests
# =============================================

echo ""
echo "--- safety-check.sh (edge cases) ---"

run_test "safety: block JWT token" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"const token = \"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ\""}}' \
    2 \
    "JWT token"

run_test "safety: block Slack token" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"const slack = \"xoxb-1234567890123-1234567890123-AbCdEfGhIjKlMnOpQrStUv\""}}' \
    2 \
    "Slack token"

run_test "safety: block PEM private key" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"-----BEGIN RSA PRIVATE KEY-----"}}' \
    2 \
    "Private key"

run_test "safety: block Google API key" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/app.ts","new_string":"const key = \"AIzaSyA1B2C3D4E5F6G7H8I9J0K1L2M3N4O5P6Q\""}}' \
    2 \
    "Google API key"

run_test "safety: allow binary files" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/assets/icon.png","new_string":"password = \"hunter2\""}}' \
    0

run_test "safety: block SECRET variable" \
    "safety-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"/project/src/config.ts","new_string":"MY_SECRET_KEY = \"super_secret_value_123\""}}' \
    2 \
    "Hardcoded secret"

# =============================================
# bash-safety-check.sh — additional edge case tests
# =============================================

echo ""
echo "--- bash-safety-check.sh (edge cases) ---"

run_test "bash-safety: block JWT in command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"curl -H \"Authorization: eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0\""}}' \
    2 \
    "JWT token"

run_test "bash-safety: block Slack token in command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"curl -H \"Authorization: xoxb-1234567890123-AbCdEfGhIjKl\""}}' \
    2 \
    "Slack token"

run_test "bash-safety: block PEM key in command" \
    "bash-safety-check.sh" \
    '{"tool_name":"Bash","tool_input":{"command":"echo \"-----BEGIN RSA PRIVATE KEY-----\" | base64"}}' \
    2 \
    "Private key"

# Test-only deterministic synthetic fixture composed at runtime (not a real credential)
SYNTHETIC_BEARER_PREFIX="sk"
SYNTHETIC_BEARER_ENV="live"
SYNTHETIC_BEARER_FILLER="$(printf 'SYNTHETIC0%.0s' {1..3})"
SYNTHETIC_BEARER_TOKEN="${SYNTHETIC_BEARER_PREFIX}_${SYNTHETIC_BEARER_ENV}_${SYNTHETIC_BEARER_FILLER}"
run_test "bash-safety: block inline Bearer token" \
    "bash-safety-check.sh" \
    "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"curl -H \\\"Authorization: Bearer ${SYNTHETIC_BEARER_TOKEN}\\\"\"}}" \
    2 \
    "inline auth token"

# =============================================
# doc-drift-check.sh tests
# =============================================

echo ""
echo "--- doc-drift-check.sh ---"

# doc-drift-check always exits 0 (advisory only, never blocks)
run_test "doc-drift: always exits 0 for valid input" \
    "doc-drift-check.sh" \
    '{"hook_event_name":"Stop","session_id":"test","cwd":"/tmp"}' \
    0

run_test "doc-drift: always exits 0 for empty cwd" \
    "doc-drift-check.sh" \
    '{"hook_event_name":"Stop","session_id":"test","cwd":""}' \
    0

# Test with a non-existent project dir (should gracefully handle)
run_test "doc-drift: handles non-existent project dir gracefully" \
    "doc-drift-check.sh" \
    '{"hook_event_name":"Stop","session_id":"test","cwd":"/nonexistent/path/xyz"}' \
    0

# =============================================
# plan-validation-check.sh tests (feedforward GUIDE — always exits 0)
# =============================================

echo ""
echo "--- plan-validation-check.sh ---"

run_test "plan-validation: silent + exit 0 on non-plan file" \
    "plan-validation-check.sh" \
    '{"tool_name":"Write","tool_input":{"file_path":"src/foo.ts","content":"const x=1"}}' \
    0

run_test "plan-validation: exit 0 on well-specified in-progress task" \
    "plan-validation-check.sh" \
    '{"tool_name":"Write","tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\",\"acceptance\":\"ok\",\"context_files\":[\"a\"],\"failing_tests\":[\"t\"]}]}"}}' \
    0

run_test "plan-validation: exit 0 (never blocks) on under-specified task" \
    "plan-validation-check.sh" \
    '{"tool_name":"Write","tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\"}]}"}}' \
    0

run_test "plan-validation: exit 0 on invalid/mid-edit JSON" \
    "plan-validation-check.sh" \
    '{"tool_name":"Edit","tool_input":{"file_path":"docs/exec-plans/active/p.json","new_string":"{not valid json"}}' \
    0

# Custom assertion: advisory message MUST appear for an under-specified in-progress task,
# and MUST NOT appear for a well-specified one. Since v3.10.0 the advisory is a JSON
# envelope on STDOUT (emit_advisory) — stderr at exit 0 reaches neither the model nor a
# parsed envelope — so this reads stdout and requires the additionalContext key.
assert_advisory() {
    local name="$1" input="$2" should_warn="$3"
    TOTAL=$((TOTAL + 1))
    local out
    out=$(printf '%s' "$input" | bash "$HOOKS_DIR/plan-validation-check.sh" 2>/dev/null || true)
    local has_warn="no"
    echo "$out" | grep -q "Plan handoff checklist" && echo "$out" | grep -q '"additionalContext"' && has_warn="yes"
    if [ "$has_warn" = "$should_warn" ]; then
        PASS=$((PASS + 1)); echo "PASS: $name"
    else
        FAIL=$((FAIL + 1)); echo "FAIL: $name (expected warn=$should_warn, got $has_warn)"
    fi
}

assert_advisory "plan-validation: warns on missing handoff fields" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\"}]}"}}' \
    "yes"

# transient-dual-value sunset FIRED v3.11.0: `in_progress` is no longer ACTIVE for the handoff
# checklist (no nag about fields /verify never runs), and the miss is LOUD via the enum GUIDE.
assert_advisory "plan-validation: in_progress no longer counts as active (sunset FIRED v3.11.0)" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in_progress\"}]}"}}' \
    "no"

assert_advisory "plan-validation: stays silent when fields present" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"done\",\"acceptance\":\"ok\",\"context_files\":[\"a\"],\"failing_tests\":[\"t\"]}]}"}}' \
    "no"

# --- v3.9.0: schema GUIDE + completion nudge (plan-validation-check) ---

assert_output() {
    # Generic stderr-content assertion (exit code must be 0 — GUIDE semantics)
    local name="$1" hook="$2" input="$3" pattern="$4" should_match="$5" cwd="${6:-}"
    TOTAL=$((TOTAL + 1))
    local out rc=0
    if [ -n "$cwd" ]; then
        out=$(cd "$cwd" && printf '%s' "$input" | bash "$HOOKS_DIR/$hook" 2>&1) || rc=$?
    else
        out=$(printf '%s' "$input" | bash "$HOOKS_DIR/$hook" 2>&1) || rc=$?
    fi
    local matched="no"
    echo "$out" | grep -q "$pattern" && matched="yes"
    if [ "$rc" = "0" ] && [ "$matched" = "$should_match" ]; then
        PASS=$((PASS + 1)); echo "PASS: $name"
    else
        FAIL=$((FAIL + 1)); echo "FAIL: $name (exit=$rc, match=$matched, want=$should_match)"
    fi
}

assert_output "plan-validation: schema GUIDE on unknown top-level key" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"unknown_field\":1,\"tasks\":[{\"id\":\"t-1\",\"status\":\"pending\"}]}"}}' \
    "Plan schema GUIDE" "yes"

assert_output "plan-validation: schema GUIDE on prose acceptance" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"pending\",\"acceptance\":\"the user should be able to log in without any errors at all\"}]}"}}' \
    "acceptance reads as prose" "yes"

assert_output "plan-validation: completion nudge fires when all tasks done + plan active" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"plan-x\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"done\",\"acceptance\":\"run-tests\",\"context_files\":[\"a\"],\"failing_tests\":[\"t\"]}]}"}}' \
    "next: /verify --plan plan-x" "yes"

# Suppression: a FRESH GREEN verify signal at HEAD suppresses the nudge; stale commit does NOT
NUDGE_TMP=$(mktemp -d)
(cd "$NUDGE_TMP" && git init -q . && GIT_Q commit -q --allow-empty -m init)
NUDGE_SHA=$(git -C "$NUDGE_TMP" rev-parse HEAD)
mkdir -p "$NUDGE_TMP/docs/exec-plans/active" "$NUDGE_TMP/.claude/signals"
printf '%s' '{"id":"plan-x","status":"active","tasks":[{"id":"t-1","status":"done","acceptance":"run-tests","context_files":["a"],"failing_tests":["t"]}]}' \
    > "$NUDGE_TMP/docs/exec-plans/active/p.json"
sleep 0.01 2>/dev/null || sleep 1
printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$NUDGE_SHA" > "$NUDGE_TMP/.claude/signals/verify-latest.json"
assert_output "plan-validation: completion nudge suppressed by fresh GREEN at HEAD" \
    "plan-validation-check.sh" \
    "{\"cwd\":\"$NUDGE_TMP\",\"tool_input\":{\"file_path\":\"$NUDGE_TMP/docs/exec-plans/active/p.json\",\"content\":\"{\\\"id\\\":\\\"plan-x\\\",\\\"status\\\":\\\"active\\\",\\\"tasks\\\":[{\\\"id\\\":\\\"t-1\\\",\\\"status\\\":\\\"done\\\",\\\"acceptance\\\":\\\"run-tests\\\",\\\"context_files\\\":[\\\"a\\\"],\\\"failing_tests\\\":[\\\"t\\\"]}]}\"}}" \
    "next: /verify" "no"
printf '{"schema_version":1,"decision":"GREEN","commit":"stale-commit-sha"}' > "$NUDGE_TMP/.claude/signals/verify-latest.json"
assert_output "plan-validation: stale-commit GREEN does NOT suppress completion nudge" \
    "plan-validation-check.sh" \
    "{\"cwd\":\"$NUDGE_TMP\",\"tool_input\":{\"file_path\":\"$NUDGE_TMP/docs/exec-plans/active/p.json\",\"content\":\"{\\\"id\\\":\\\"plan-x\\\",\\\"status\\\":\\\"active\\\",\\\"tasks\\\":[{\\\"id\\\":\\\"t-1\\\",\\\"status\\\":\\\"done\\\",\\\"acceptance\\\":\\\"run-tests\\\",\\\"context_files\\\":[\\\"a\\\"],\\\"failing_tests\\\":[\\\"t\\\"]}]}\"}}" \
    "next: /verify --plan plan-x" "yes"
assert_output "plan-validation: kind=bugfix skips missing failing_tests nudge" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"kind\":\"bugfix\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\",\"layer\":\"service\",\"acceptance\":\"pytest tests/\",\"context_files\":[\"src/a.py\"]}]}"}}' \
    "missing failing_tests" "no"
rm -rf "$NUDGE_TMP"

# --- v3.9.0: gate-state nudge (doc-drift-check, Stop hook) ---

echo "--- doc-drift-check.sh gate-state nudge ---"

if command -v jq >/dev/null 2>&1; then
    GATE_TMP=$(mktemp -d)
    (cd "$GATE_TMP" && git init -q . && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init)
    mkdir -p "$GATE_TMP/.claude/signals"
    HEAD_SHA=$(git -C "$GATE_TMP" rev-parse HEAD)

    printf '{"schema_version":1,"decision":"APPROVE","commit":"%s"}' "$HEAD_SHA" \
        > "$GATE_TMP/.claude/signals/review-latest.json"
    # v3.11.0+: APPROVE alone never names the irreversible step — the rung IS the pre-ship check
    assert_output "doc-drift: APPROVE without a GREEN verify at HEAD names /verify, not /gstack-ship" \
        "doc-drift-check.sh" \
        "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" \
        "verify is not GREEN at HEAD" "yes"
    assert_output "doc-drift: APPROVE without a GREEN verify never says /gstack-ship or /ship" \
        "doc-drift-check.sh" \
        "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" \
        "/gstack-ship|/ship" "no"
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$HEAD_SHA" \
        > "$GATE_TMP/.claude/signals/verify-latest.json"
    assert_output "doc-drift: GREEN + APPROVE at HEAD on a clean tree ⇒ SHIP GATE: pass" \
        "doc-drift-check.sh" \
        "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" \
        "SHIP GATE: pass" "yes"
    # stop_hook_active: a re-entry episode gets ZERO bytes from this hook
    STOP_ACTIVE_OUT=$(printf '%s' "{\"hook_event_name\":\"Stop\",\"stop_hook_active\":true,\"cwd\":\"$GATE_TMP\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true)
    assert_true "doc-drift Stop: stop_hook_active=true emits zero bytes" test -z "$STOP_ACTIVE_OUT"
    STOP_OUT=$(printf '%s' "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true)
    assert_true "doc-drift Stop: envelope is systemMessage-only (never continues the turn)" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"systemMessage\"].startswith(\"SHIP GATE\") and \"hookSpecificOutput\" not in d'" _ "$STOP_OUT"

    printf '{"schema_version":1,"decision":"APPROVE","commit":"stale-sha"}' \
        > "$GATE_TMP/.claude/signals/review-latest.json"
    printf '{"schema_version":1,"decision":"GREEN","commit":"stale-sha"}' \
        > "$GATE_TMP/.claude/signals/verify-latest.json"
    assert_output "doc-drift: stale commit yields WARN, never a nudge" \
        "doc-drift-check.sh" \
        "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" \
        "is stale (stale:commit)" "yes"

    rm -f "$GATE_TMP/.claude/signals/review-latest.json"
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$HEAD_SHA" \
        > "$GATE_TMP/.claude/signals/verify-latest.json"
    assert_output "doc-drift: fresh GREEN with no review nudges /harness-review" \
        "doc-drift-check.sh" \
        "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GATE_TMP\"}" \
        "next: /harness-review" "yes"
    rm -rf "$GATE_TMP"
else
    echo "SKIP: doc-drift gate-state tests (jq not installed; hook degrades silently)"
fi

# =============================================
# Project-root addressing (issue #22)
#
# The bug: hooks took the hook input's .cwd as the project root. Claude Code's Bash tool
# keeps cwd across calls, so one `cd backend && pytest` left every later hook believing the
# root was backend/. Two consequences, both silent: the metrics ledger forked per directory,
# and doc-drift compared repo-root-relative git output against cwd-relative paths, so its
# checks could never match while still exiting 0.
# =============================================

echo "--- project-root addressing ---"

# One monorepo fixture, shaped like the report: root .git, backend/pyproject.toml.
MONO=$(mktemp -d)
git init -q "$MONO"
mkdir -p "$MONO/backend/src/api" "$MONO/frontend/lib" "$MONO/.claude/metrics"
printf '[project]\nname = "be"\n' > "$MONO/backend/pyproject.toml"
printf '{}\n' > "$MONO/frontend/package.json"
printf '# backend\n' > "$MONO/backend/CLAUDE.md"
printf 'x = 1\n' > "$MONO/backend/src/api/handler.py"
for i in 1 2 3 4 5; do printf 'export const a%s = %s\n' "$i" "$i" > "$MONO/frontend/lib/m$i.js"; done
GIT_Q -C "$MONO" add -A >/dev/null 2>&1
GIT_Q -C "$MONO" commit -q -m init >/dev/null 2>&1

# --- session-metrics: one ledger, at the repo root, even when cwd is a package dir ---
printf '%s' "{\"tool_name\":\"Edit\",\"cwd\":\"$MONO/backend\",\"tool_input\":{\"file_path\":\"$MONO/backend/src/api/handler.py\"}}" \
    | bash "$HOOKS_DIR/session-metrics.sh" >/dev/null 2>&1 || true

assert_true "session-metrics: records land in the ROOT ledger (cwd was backend/)" \
    bash -c "ls '$MONO/.claude/metrics/'session-*.jsonl >/dev/null 2>&1"
assert_true "session-metrics: no forked ledger created under backend/" \
    bash -c "[ ! -d '$MONO/backend/.claude' ]"

# --- session-metrics: the ledger line is exactly {ts,tool,file,layer} (v3.11.0: the
# hook_results parse was deleted — the field is not part of the PostToolUse input) ---
assert_true "session-metrics: emitted line has exactly the keys ts,tool,file,layer" \
    bash -c "tail -1 '$MONO/.claude/metrics/'session-*.jsonl | python3 -c 'import json,sys; assert sorted(json.load(sys.stdin).keys())==[\"file\",\"layer\",\"tool\",\"ts\"]'"

# --- session-metrics: a DERIVED root may not invent a .claude/ home ---
LOOSE=$(mktemp -d)
mkdir -p "$LOOSE/pkg"
printf '{}\n' > "$LOOSE/pkg/package.json"
printf 'const x = 1\n' > "$LOOSE/pkg/a.js"
printf '%s' "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$LOOSE/pkg/a.js\"}}" \
    | bash "$HOOKS_DIR/session-metrics.sh" >/dev/null 2>&1 || true
assert_true "session-metrics: derived root (build manifest only) creates no .claude/" \
    bash -c "[ ! -d '$LOOSE/pkg/.claude' ]"
rm -rf "$LOOSE"

# --- \$CLAUDE_PROJECT_DIR outranks a git toplevel (tier 1) ---
ENVROOT=$(mktemp -d)
mkdir -p "$ENVROOT/.claude"
CLAUDE_PROJECT_DIR="$ENVROOT" bash -c "printf '%s' '{\"tool_name\":\"Edit\",\"cwd\":\"$MONO/backend\",\"tool_input\":{\"file_path\":\"$MONO/backend/src/api/handler.py\"}}' | bash '$HOOKS_DIR/session-metrics.sh'" >/dev/null 2>&1 || true
assert_true "get_project_dir: \$CLAUDE_PROJECT_DIR wins over the git toplevel" \
    bash -c "ls '$ENVROOT/.claude/metrics/'session-*.jsonl >/dev/null 2>&1"
rm -rf "$ENVROOT"

# --- doc-drift: the checks that used to be silently unreachable from a subdirectory ---
printf 'x = 2\n' > "$MONO/backend/src/api/handler.py"      # modified, tracked
mkdir -p "$MONO/newmod"
for i in 1 2 3 4 5; do printf 'v = %s\n' "$i" > "$MONO/newmod/f$i.py"; done
GIT_Q -C "$MONO" add -A >/dev/null 2>&1

assert_output "doc-drift: check 4 fires for a nested CLAUDE.md when cwd is a subdir" \
    "doc-drift-check.sh" \
    "{\"hook_event_name\":\"Stop\",\"cwd\":\"$MONO/backend\"}" \
    "Source files changed under 'backend/'" "yes"

assert_output "doc-drift: check 6 counts files under the REPO root, not cwd" \
    "doc-drift-check.sh" \
    "{\"hook_event_name\":\"Stop\",\"cwd\":\"$MONO/backend\"}" \
    "Directory 'newmod/' has 5 files but no CLAUDE.md" "yes"

# --- doc-drift: an unresolvable root is stated, not passed off as a clean run ---
assert_output "doc-drift: says so when the project root is unresolved" \
    "doc-drift-check.sh" \
    '{"hook_event_name":"Stop"}' \
    "project root unresolved" "yes"

# --- doc-drift: forked ledgers left by earlier versions are named, not left invisible ---
mkdir -p "$MONO/backend/.claude/metrics"
printf '{"ts":"2026-08-23T00:00:00Z","tool":"Edit"}\n' > "$MONO/backend/.claude/metrics/session-2026-08-23.jsonl"
assert_output "doc-drift: names a forked metrics ledger" \
    "doc-drift-check.sh" \
    "{\"hook_event_name\":\"Stop\",\"cwd\":\"$MONO/backend\"}" \
    "metrics ledger is forked" "yes"

rm -rf "$MONO"

# --- the fork detector must not cry wolf: two ways the root reads as "not itself" ---

# (a) A root reached through a symlink must still compare equal to the git toplevel,
#     or the hook reports the project's OWN ledger and tells you to delete it.
SYM=$(mktemp -d)
mkdir -p "$SYM/real"
git init -q "$SYM/real"
mkdir -p "$SYM/real/.claude/metrics"
printf 'a\n' > "$SYM/real/f.txt"
GIT_Q -C "$SYM/real" add -A >/dev/null 2>&1
GIT_Q -C "$SYM/real" commit -q -m init >/dev/null 2>&1
ln -s "$SYM/real" "$SYM/link"
TOTAL=$((TOTAL + 1))
SYM_OUT=$(CLAUDE_PROJECT_DIR="$SYM/link" bash -c "printf '%s' '{\"hook_event_name\":\"Stop\"}' | bash '$HOOKS_DIR/doc-drift-check.sh'" 2>&1 || true)
if echo "$SYM_OUT" | grep -q "ledger is forked"; then
    FAIL=$((FAIL + 1)); echo "FAIL: doc-drift: symlinked root reported as its own fork"
else
    PASS=$((PASS + 1)); echo "PASS: doc-drift: a symlinked root is not reported as its own fork"
fi
rm -rf "$SYM"

# (b) A sibling git work tree owns its own ledger — worktree-aware, never cross-fire.
WT=$(mktemp -d)
git init -q "$WT"
mkdir -p "$WT/.claude/metrics"
printf 'a\n' > "$WT/f.txt"
GIT_Q -C "$WT" add -A >/dev/null 2>&1
GIT_Q -C "$WT" commit -q -m init >/dev/null 2>&1
GIT_Q -C "$WT" worktree add -q "$WT/.gstack-worktrees/feat-x" -b feat-x >/dev/null 2>&1 || true
mkdir -p "$WT/.gstack-worktrees/feat-x/.claude/metrics"
assert_output "doc-drift: a sibling work tree's ledger is not a fork" \
    "doc-drift-check.sh" \
    "{\"hook_event_name\":\"Stop\",\"cwd\":\"$WT\"}" \
    "ledger is forked" "no"

# ...but a copy inside THIS work tree still is — on a turn that changed files (v3.11.0: the
# repo walk is skipped on idle Stops, so the gate hand-off can never be lost to a timeout).
mkdir -p "$WT/sub/.claude/metrics"
printf 'b\n' >> "$WT/f.txt"
assert_output "doc-drift: a same-work-tree copy is still reported" \
    "doc-drift-check.sh" \
    "{\"hook_event_name\":\"Stop\",\"cwd\":\"$WT\"}" \
    "sub/.claude/metrics" "yes"
rm -rf "$WT"

# --- find_project_root / find_build_root: the two roots are not the same question ---
ROOTS=$(mktemp -d)
git init -q "$ROOTS"
mkdir -p "$ROOTS/backend/src"
printf '[project]\n' > "$ROOTS/backend/pyproject.toml"
printf 'x = 1\n' > "$ROOTS/backend/src/a.py"
# shellcheck disable=SC1090
( set +u; source "$HOOKS_DIR/lib/common.sh"
  [ "$(find_project_root "$ROOTS/backend/src/a.py")" = "$ROOTS" ] ) \
    && ROOT_OK=0 || ROOT_OK=1
assert_true "find_project_root: repo root beats a package build manifest" \
    bash -c "[ '$ROOT_OK' = '0' ]"
( set +u; source "$HOOKS_DIR/lib/common.sh"
  [ "$(find_build_root "$ROOTS/backend/src/a.py")" = "$ROOTS/backend" ] ) \
    && BUILD_OK=0 || BUILD_OK=1
assert_true "find_build_root: nearest build manifest, i.e. the package dir" \
    bash -c "[ '$BUILD_OK' = '0' ]"
rm -rf "$ROOTS"

# --- no hook may fall back to \$(pwd), and \$CLAUDE_PROJECT_DIR must be honoured somewhere ---
assert_true "hooks: no PROJECT_DIR=\$(pwd) guess remains" \
    bash -c "! grep -rn 'PROJECT_DIR=\"\\\$(pwd)\"' '$HOOKS_DIR'"
assert_true "hooks: \$CLAUDE_PROJECT_DIR is consulted" \
    bash -c "grep -rq 'CLAUDE_PROJECT_DIR' '$HOOKS_DIR/lib/common.sh'"

# =============================================
# Summary
# =============================================

# =============================================
# v3.10.0 — advisory channel, SessionStart, termination sensor, dirty tree, enum GUIDE,
# hook latency budget (docs/TEAM-DISCUSSION-2026-09-04.md)
# =============================================

echo ""
echo "--- v3.10.0: emit_advisory channel ---"

COMMON_SH="$HOOKS_DIR/lib/common.sh"

# Advisory hooks emit ONE JSON envelope on stdout (the channel that reaches the model),
# never permissionDecision, and ZERO bytes when there is nothing to say.
ADV_OUT=$(printf '%s' '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\"}]}"}}' \
    | bash "$HOOKS_DIR/plan-validation-check.sh" 2>/dev/null || true)
assert_true "advisory: plan-validation stdout is a JSON envelope with additionalContext" \
    bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"hookSpecificOutput\"][\"additionalContext\"]; assert \"permissionDecision\" not in d[\"hookSpecificOutput\"]'" _ "$ADV_OUT"
assert_true "advisory: plan-validation names the remediation (plan handoff checklist)" \
    bash -c "printf '%s' \"\$1\" | grep -q 'Plan handoff checklist'" _ "$ADV_OUT"

CLEAN_OUT=$(printf '%s' '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"pending\"}]}"}}' \
    | bash "$HOOKS_DIR/plan-validation-check.sh" 2>/dev/null || true)
assert_true "advisory: success silence — clean plan emits zero bytes" test -z "$CLEAN_OUT"

assert_true "advisory: 400-char cap on the injected text keeps the remediation pointer" \
    bash -c "source '$COMMON_SH'; emit_advisory PreToolUse \"\$(head -c 2000 /dev/zero | tr '\\0' 'x')\" | python3 -c 'import json,sys; c=json.load(sys.stdin)[\"hookSpecificOutput\"][\"additionalContext\"]; assert len(c) <= 420 and \"entropy-sweep\" in c'"
# v3.11.0: at Stop, additionalContext CONTINUES the turn (hooks reference, Stop decision
# control) — a hook that NAMES the next skill emits systemMessage ONLY there.
assert_true "advisory: Stop envelope is systemMessage-only (no additionalContext continuation)" \
    bash -c "source '$COMMON_SH'; emit_advisory Stop x | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"systemMessage\"]==\"x\" and \"hookSpecificOutput\" not in d'"
assert_true "advisory: SessionStart envelope carries additionalContext (the model channel)" \
    bash -c "source '$COMMON_SH'; emit_advisory SessionStart x | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d[\"hookSpecificOutput\"][\"additionalContext\"]==\"x\"'"
assert_true "advisory: spawned gstack subagent (GSTACK_SESSION_KIND=spawned) emits nothing" \
    bash -c "source '$COMMON_SH'; [ -z \"\$(GSTACK_SESSION_KIND=spawned emit_advisory Stop 'x')\" ]"
assert_true "advisory: blank text emits nothing" \
    bash -c "source '$COMMON_SH'; [ -z \"\$(emit_advisory Stop '   ')\" ]"
assert_true "advisory: no advisory hook emits permissionDecision" \
    bash -c "! grep -l 'permissionDecision' '$HOOKS_DIR'/plan-validation-check.sh '$HOOKS_DIR'/doc-drift-check.sh >/dev/null 2>&1"
assert_true "advisory: no hook emits a continue key (a Stop hook must never continue the turn)" \
    bash -c "! grep -q '\"continue\"' '$HOOKS_DIR'/*.sh '$HOOKS_DIR'/lib/common.sh"

# --- status-enum GUIDE (plan-validation, template enum is the SSOT for spelling) ---
assert_output "plan-validation: enum GUIDE flags in_progress (did you mean in-progress)" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in_progress\",\"acceptance\":\"ok\",\"context_files\":[\"a\"],\"failing_tests\":[\"t\"]}]}"}}' \
    "did you mean 'in-progress'" "yes"
assert_output "plan-validation: enum GUIDE silent on template spelling" \
    "plan-validation-check.sh" \
    '{"tool_input":{"file_path":"docs/exec-plans/active/p.json","content":"{\"id\":\"p\",\"status\":\"active\",\"tasks\":[{\"id\":\"t-1\",\"status\":\"in-progress\",\"acceptance\":\"ok\",\"context_files\":[\"a\"],\"failing_tests\":[\"t\"]}]}"}}' \
    "not in template enum" "no"

echo "--- v3.10.0: doc-drift SessionStart / termination / dirty tree ---"

if command -v jq >/dev/null 2>&1; then
    DD_TMP=$(mktemp -d)
    (cd "$DD_TMP" && git init -q . && GIT_Q commit -q --allow-empty -m init)
    mkdir -p "$DD_TMP/.claude/signals" "$DD_TMP/.claude/metrics" "$DD_TMP/docs/exec-plans/active"
    DD_SHA=$(git -C "$DD_TMP" rev-parse HEAD)
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$DD_SHA" > "$DD_TMP/.claude/signals/verify-latest.json"
    printf '{"id":"plan-s","status":"active","tasks":[]}' > "$DD_TMP/docs/exec-plans/active/plan-s.json"

    SS_OUT=$(printf '%s' "{\"hook_event_name\":\"SessionStart\",\"cwd\":\"$DD_TMP\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true)
    assert_true "doc-drift SessionStart: JSON envelope with gate state + active plan in additionalContext" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; d=json.load(sys.stdin); c=d[\"hookSpecificOutput\"][\"additionalContext\"]; assert \"next: /harness-review\" in c and \"plan-s\" in c and d[\"hookSpecificOutput\"][\"hookEventName\"]==\"SessionStart\"'" _ "$SS_OUT"

    rm -f "$DD_TMP/.claude/signals/verify-latest.json" "$DD_TMP/docs/exec-plans/active/plan-s.json"
    SS_CLEAN=$(printf '%s' "{\"hook_event_name\":\"SessionStart\",\"cwd\":\"$DD_TMP\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true)
    assert_true "doc-drift SessionStart: zero bytes when no signal and no plan" test -z "$SS_CLEAN"

    # termination sensor: 3 consecutive RED with identical reason ⇒ escalation, not another /verify
    printf '%s\n' '{"decision":"RED","reason":"3 tests failed"}' '{"decision":"RED","reason":"3 tests failed"}' '{"decision":"RED","reason":"3 tests failed"}' > "$DD_TMP/.claude/metrics/verify.jsonl"
    assert_output "doc-drift Stop: 3 RED same reason trips the termination sensor" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" \
        "not converging" "yes"
    printf '%s\n' '{"decision":"RED","reason":"a"}' '{"decision":"RED","reason":"b"}' '{"decision":"RED","reason":"a"}' > "$DD_TMP/.claude/metrics/verify.jsonl"
    assert_output "doc-drift Stop: 3 RED different reasons does NOT trip" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" \
        "not converging" "no"
    run_test "doc-drift Stop: termination sensor never blocks (exit 0)" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" 0
    rm -f "$DD_TMP/.claude/metrics/verify.jsonl"

    # dirty tree at the APPROVE advance point (our own .claude/ state never counts as dirt)
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$DD_SHA" > "$DD_TMP/.claude/signals/verify-latest.json"
    printf '{"schema_version":1,"decision":"APPROVE","commit":"%s"}' "$DD_SHA" > "$DD_TMP/.claude/signals/review-latest.json"
    assert_output "doc-drift Stop: GREEN + APPROVE on a clean tree (only .claude/ untracked) nudges /gstack-ship" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" \
        "next: gstack /gstack-ship" "yes"
    printf 'x=1\n' > "$DD_TMP/new-source.py"
    assert_output "doc-drift Stop: APPROVE with an untracked source file WARNs instead" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" \
        "uncommitted changes since the verdict" "yes"
    assert_true "worktree_dirty: ignores .claude/ and .gstack/, sees source" \
        bash -c "source '$COMMON_SH'; rm -f '$DD_TMP/new-source.py'; ! worktree_dirty '$DD_TMP' && printf 'y\n' > '$DD_TMP/z.txt' && worktree_dirty '$DD_TMP'"

    # the v3.9 handoff writer is gone: a Stop with changed files writes nothing
    (cd "$DD_TMP" && git add z.txt && GIT_Q commit -q -m two && printf 'z\n' >> z.txt)
    printf '%s' "{\"hook_event_name\":\"Stop\",\"cwd\":\"$DD_TMP\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" >/dev/null 2>&1 || true
    assert_true "doc-drift: writes no handoff-<branch>.json (deleted v3.10.0)" \
        bash -c "! ls '$DD_TMP'/.claude/metrics/handoff-* >/dev/null 2>&1"
    rm -rf "$DD_TMP"
else
    echo "SKIP: v3.10.0 doc-drift tests (jq not installed; hook degrades silently)"
fi

echo "--- v3.11.0 / v3.12.0: hook latency budget (rule hook-latency-budget) — SECONDS ---"
# Dynamically read ceilings from .claude/integration.json policies.hook_latency_budget (no hardcoded drift)
assert_true "hooks.json: every timeout within its .claude/integration.json ceiling, in seconds (≤60 tripwire)" python3 -c '
import json
integ = json.load(open("'"$HOOKS_DIR"'/../.claude/integration.json"))
budget = integ["policies"]["hook_latency_budget"]
cap = {k[:-2]: v for k, v in budget.items() if k.endswith("_s")}
h=json.load(open("'"$HOOKS_DIR"'/../.claude-plugin/hooks.json"))["hooks"]
bad=[(ev,x["command"],x["timeout"],cap.get(ev,0)) for ev,es in h.items() for e in es for x in e["hooks"] if x.get("timeout",0)>cap.get(ev,0) or x.get("timeout",0)>60]
assert not bad, bad
ah=json.load(open("'"$HOOKS_DIR"'/../hooks.json"))["oh-my-agents"]
abad=[(ev,x["command"],x["timeout"],cap.get(ev,0)) for ev,es in ah.items() for e in es for x in (e["hooks"] if isinstance(e,dict) and "hooks" in e else [e]) if x.get("timeout",0)>cap.get(ev,0) or x.get("timeout",0)>60]
assert not abad, abad'
# The three BLOCKING PreToolUse gates fail OPEN at their ceiling (a timed-out command hook
# lets the tool call continue), so they must finish far inside it: no git/find, and < 2 s on
# a 100 KB tool_input (the read_input cap). Timed with python3 (portable; date +%s%N is GNU-only).
assert_true "blocking gates: arch/safety/bash-safety contain no git or find call" \
    bash -c "! grep -qE '\\bgit |\\bfind ' '$HOOKS_DIR'/arch-check.sh '$HOOKS_DIR'/safety-check.sh '$HOOKS_DIR'/bash-safety-check.sh"
BIG_TMP=$(mktemp -d)
python3 -c 'import json; print(json.dumps({"tool_name":"Edit","tool_input":{"file_path":"/project/src/service/big.ts","new_string":"x = 1\n"*20000,"command":"echo "+"y"*100000}}))' > "$BIG_TMP/big.json"
for gate in arch-check safety-check bash-safety-check; do
    assert_true "blocking gates: $gate finishes a 100 KB input in < 2 s" \
        python3 -c 'import subprocess,sys,time; s=time.monotonic(); subprocess.run(["bash",sys.argv[1]],input=open(sys.argv[2],"rb").read(),capture_output=True); d=time.monotonic()-s; assert d<2, d' "$HOOKS_DIR/$gate.sh" "$BIG_TMP/big.json"
done
rm -rf "$BIG_TMP"
assert_true "hooks.json: exactly 6 hook scripts (self-verify-check.sh retired v3.11.0, rule ablate-per-model)" \
    bash -c "[ \$(ls '$HOOKS_DIR'/*.sh | wc -l | tr -d ' ') -eq 6 ] && [ ! -f '$HOOKS_DIR/self-verify-check.sh' ] && ! grep -q 'self-verify-check' '$HOOKS_DIR/../hooks.json' '$HOOKS_DIR/../.claude-plugin/hooks.json'"
assert_true "hooks.json: session-metrics.sh has no Bash-matcher registration (v3.11.0)" \
    bash -c "python3 -c 'import json; h=json.load(open(\"$HOOKS_DIR/../.claude-plugin/hooks.json\"))[\"hooks\"]; ah=json.load(open(\"$HOOKS_DIR/../hooks.json\"))[\"oh-my-agents\"]; assert not any(x[\"command\"].endswith(\"session-metrics.sh\") for e in h[\"PostToolUse\"] if e.get(\"matcher\")==\"Bash\" for x in e[\"hooks\"]); assert not any(x[\"command\"].endswith(\"session-metrics.sh\") for e in ah[\"PostToolUse\"] if e.get(\"matcher\")==\"run_command\" for x in e[\"hooks\"])'"
assert_true "hooks: no hook parses the undocumented hook_results field" \
    bash -c "! grep -hvE '^[[:space:]]*#' '$HOOKS_DIR'/*.sh | grep -qE 'hook_results|hook_durations|blocked_by'"
assert_true "hooks.json: doc-drift-check bound to SessionStart" \
    bash -c "python3 -c 'import json; h=json.load(open(\"$HOOKS_DIR/../.claude-plugin/hooks.json\"))[\"hooks\"]; ah=json.load(open(\"$HOOKS_DIR/../hooks.json\"))[\"oh-my-agents\"]; assert any(\"doc-drift-check.sh\" in x[\"command\"] for e in h[\"SessionStart\"] for x in e[\"hooks\"]); assert any(\"doc-drift-check.sh\" in x[\"command\"] for x in ah[\"SessionStart\"])'"


# =============================================
# v3.11.0 — gate ladder (one mapping, two renderings), signal_fresh, idle-Stop walk skip
# (docs/TEAM-DISCUSSION-2026-09-11.md)
# =============================================

echo ""
echo "--- v3.11.0: signal_fresh (the ONE freshness predicate) ---"

SF_TMP=$(mktemp -d)
(cd "$SF_TMP" && git init -q . && GIT_Q commit -q --allow-empty -m init)
mkdir -p "$SF_TMP/.claude/signals" "$SF_TMP/gs/bin"
printf '.claude/signals/\n.claude/metrics/\n' > "$SF_TMP/.gitignore"
(cd "$SF_TMP" && git add .gitignore && GIT_Q commit -q -m ignore)
SF_SHA=$(git -C "$SF_TMP" rev-parse HEAD)
sf() { bash -c "set -u; source '$COMMON_SH'; GSTACK_PATH='$SF_TMP/gs'; signal_fresh \"\$@\"" _ "$@"; }
export COMMON_SH SF_TMP; export -f sf   # assert_true runs its condition in a child bash
assert_true "signal_fresh: absent ⇒ token 'absent', rc 1" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json)\" = absent ]" 
printf '{"schema_version":2,"decision":"GREEN","commit":"%s"}' "$SF_SHA" > "$SF_TMP/.claude/signals/verify-latest.json"
assert_true "signal_fresh: unknown schema_version ⇒ 'schema' (default-deny)" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json)\" = schema ]"
printf '{"schema_version":1,"decision":"RED","commit":"%s"}' "$SF_SHA" > "$SF_TMP/.claude/signals/verify-latest.json"
assert_true "signal_fresh: decision mismatch ⇒ 'decision:RED'" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json GREEN)\" = decision:RED ]"
assert_true "signal_fresh: fresh RED at HEAD ⇒ rc 0, no token" \
    bash -c "[ -z \"\$(sf '$SF_TMP' verify-latest.json)\" ]"
printf 'x\n' > "$SF_TMP/src.py"
assert_true "signal_fresh: --advance on a dirty tree ⇒ 'stale:dirty'" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json RED --advance)\" = stale:dirty ]"
assert_true "signal_fresh: without --advance mid-session dirt is not staleness" \
    bash -c "[ -z \"\$(sf '$SF_TMP' verify-latest.json)\" ]"
rm -f "$SF_TMP/src.py"
printf '{"schema_version":1,"decision":"GREEN","commit":"old-sha"}' > "$SF_TMP/.claude/signals/verify-latest.json"
assert_true "signal_fresh: commit != HEAD and no wtree ⇒ 'stale:commit' (the permanent gstack-absent path)" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json)\" = stale:commit ]"
# wtree: a fake gstack-wtree under GSTACK_PATH (signal_fresh calls $GSTACK_PATH/bin/gstack-wtree, never PATH)
printf '#!/bin/sh\necho H1\n' > "$SF_TMP/gs/bin/gstack-wtree"; chmod +x "$SF_TMP/gs/bin/gstack-wtree"
printf '{"schema_version":1,"decision":"GREEN","commit":"old-sha","wtree":"H1"}' > "$SF_TMP/.claude/signals/verify-latest.json"
assert_true "signal_fresh: commit != HEAD but wtree matches the live fingerprint ⇒ fresh" \
    bash -c "[ -z \"\$(sf '$SF_TMP' verify-latest.json GREEN --advance)\" ]"
printf '#!/bin/sh\necho H2\n' > "$SF_TMP/gs/bin/gstack-wtree"
assert_true "signal_fresh: wtree differs ⇒ 'stale:wtree'" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json)\" = stale:wtree ]"
rm -f "$SF_TMP/gs/bin/gstack-wtree"
assert_true "signal_fresh: gstack binary absent ⇒ commit path decides ('stale:commit')" \
    bash -c "[ \"\$(sf '$SF_TMP' verify-latest.json)\" = stale:commit ]"
assert_true "producers may stamp wtree only when the ledger dirs are gitignored (check-ignore succeeds on a not-yet-existing path)" \
    bash -c "cd '$SF_TMP' && git check-ignore -q .claude/signals/review-latest.json && git check-ignore -q .claude/metrics/verify.jsonl"
rm -rf "$SF_TMP"

echo "--- v3.11.0 / v3.12.0: gate ladder rungs (SessionStart = model, Stop = human) ---"

if command -v jq >/dev/null 2>&1; then
    GL=$(mktemp -d)
    (cd "$GL" && git init -q . && GIT_Q commit -q --allow-empty -m init)
    mkdir -p "$GL/.claude/signals" "$GL/.claude/metrics" "$GL/docs/exec-plans/active"
    GL_SHA=$(git -C "$GL" rev-parse HEAD)
    gl_ss() { printf '%s' "{\"hook_event_name\":\"SessionStart\",\"cwd\":\"$GL\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true; }
    gl_stop() { printf '%s' "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GL\"}" | bash "$HOOKS_DIR/doc-drift-check.sh" 2>/dev/null || true; }

    # RED verify + NEWER fresh APPROVE review: fresh RED wins immediately, never names /gstack-ship or /ship
    printf '{"schema_version":1,"decision":"RED","commit":"%s","reason":"3 tests failed"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    printf '%s\n' '{"decision":"RED","reason":"3 tests failed","failures":[{"check":"test","id":"test_auth_login","task_id":"task-2","message":"3 tests failed"}]}' > "$GL/.claude/metrics/verify.jsonl"
    sleep 0.01 2>/dev/null || sleep 1
    printf '{"schema_version":1,"decision":"APPROVE","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/review-latest.json"
    OUT=$(gl_stop)
    assert_true "ladder: fresh RED + newer fresh APPROVE ⇒ names verify RED & never /gstack-ship or /ship" \
        bash -c "printf '%s' \"\$1\" | grep -qE 'verify RED|verify is not GREEN at HEAD' && ! printf '%s' \"\$1\" | grep -qE '/gstack-ship|/ship'" _ "$OUT"
    assert_true "ladder: that rung carries failures[0].id from verify.jsonl" \
        bash -c "printf '%s' \"\$1\" | grep -q 'test_auth_login'" _ "$OUT"

    # v3.12.0 precedence: fresh RED + STALE review ⇒ names verify RED + failures[0].id (NOT stale review WARN!)
    printf '{"schema_version":1,"decision":"APPROVE","commit":"old-sha"}' > "$GL/.claude/signals/review-latest.json"
    OUT=$(gl_stop)
    assert_true "v3.12.0 ladder precedence: fresh RED + stale review ⇒ names verify RED (not stale review WARN)" \
        bash -c "printf '%s' \"\$1\" | grep -q 'verify RED' && printf '%s' \"\$1\" | grep -q 'test_auth_login' && ! printf '%s' \"\$1\" | grep -q 'is stale'" _ "$OUT"

    # v3.12.0 precedence: fresh GREEN + STALE review ⇒ names /harness-review (supersedes stale review!)
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    OUT=$(gl_stop)
    assert_true "v3.12.0 ladder precedence: fresh GREEN + stale review ⇒ next: /harness-review" \
        bash -c "printf '%s' \"\$1\" | grep -q 'next: /harness-review' && ! printf '%s' \"\$1\" | grep -q 'is stale'" _ "$OUT"

    # RED alone (no newer review) at SessionStart: additionalContext starts with Gate state + failures[0].id
    rm -f "$GL/.claude/signals/review-latest.json"
    printf '{"schema_version":1,"decision":"RED","commit":"%s","reason":"3 tests failed"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    OUT=$(gl_ss)
    assert_true "ladder: fresh RED ⇒ SessionStart additionalContext starts with 'Gate state:' and names failures[0].id" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; c=json.load(sys.stdin)[\"hookSpecificOutput\"][\"additionalContext\"]; assert c.startswith(\"Gate state: verify RED\") and \"test_auth_login\" in c'" _ "$OUT"

    # stale RED (commit != HEAD): a WARN, and the failure id never rides a stale signal
    printf '{"schema_version":1,"decision":"RED","commit":"stale-sha","reason":"3 tests failed"}' > "$GL/.claude/signals/verify-latest.json"
    OUT=$(gl_stop)
    assert_true "ladder: stale RED ⇒ 'is stale' and no failure id" \
        bash -c "printf '%s' \"\$1\" | grep -q 'is stale' && ! printf '%s' \"\$1\" | grep -q 'test_auth_login'" _ "$OUT"

    # REQUEST_CHANGES with typed findings[]: first fingerprint (fix) pairs reach model at SessionStart & human at Stop
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    sleep 0.01 2>/dev/null || sleep 1
    printf '{"schema_version":1,"decision":"REQUEST_CHANGES","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/review-latest.json"
    printf '%s\n' '{"decision":"REQUEST_CHANGES","findings":[{"fingerprint":"src/a.ts:42:slop","severity":"P0","tag":"[HARNESS]","fix":"dedupe"}]}' > "$GL/.claude/metrics/reviews.jsonl"
    OUT=$(gl_ss)
    assert_true "ladder: REQUEST_CHANGES ⇒ SessionStart names findings[0].fingerprint and fix" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; c=json.load(sys.stdin)[\"hookSpecificOutput\"][\"additionalContext\"]; assert c.startswith(\"Gate state: review REQUEST_CHANGES\") and \"src/a.ts:42:slop (dedupe)\" in c'" _ "$OUT"
    OUT=$(gl_stop)
    assert_true "ladder: REQUEST_CHANGES at Stop ⇒ systemMessage present with fix, no hookSpecificOutput" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert \"src/a.ts:42:slop (dedupe)\" in d[\"systemMessage\"] and \"hookSpecificOutput\" not in d'" _ "$OUT"

    # hard NEEDS_HUMAN: no automated step named
    printf '{"schema_version":1,"decision":"NEEDS_HUMAN","needs_human_kind":"arch-ambiguity","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/review-latest.json"
    OUT=$(gl_stop)
    assert_true "ladder: NEEDS_HUMAN (arch-ambiguity) ⇒ 'human decision required', no /harness-review or /gstack-ship" \
        bash -c "printf '%s' \"\$1\" | grep -q 'human decision required' && ! printf '%s' \"\$1\" | grep -qE '/harness-review|/gstack-ship|/ship'" _ "$OUT"

    # YELLOW
    rm -f "$GL/.claude/signals/review-latest.json"
    printf '{"schema_version":1,"decision":"YELLOW","commit":"%s","reason":"acceptance unconfirmed: task-3"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    assert_output "ladder: fresh YELLOW ⇒ confirm or fix, then /verify" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"Stop\",\"cwd\":\"$GL\"}" "verify YELLOW (acceptance unconfirmed: task-3)" "yes"

    # v3.12.0: typed 3-RED non-convergence sensor on BOTH SessionStart and Stop (matches failures[0].id even if reason varies)
    printf '{"schema_version":1,"decision":"RED","commit":"%s","reason":"attempt 3"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    printf '%s\n' \
        '{"decision":"RED","reason":"attempt 1","failures":[{"check":"test","id":"test_stuck_case","message":"attempt 1"}]}' \
        '{"decision":"RED","reason":"attempt 2","failures":[{"check":"test","id":"test_stuck_case","message":"attempt 2"}]}' \
        '{"decision":"RED","reason":"attempt 3","failures":[{"check":"test","id":"test_stuck_case","message":"attempt 3"}]}' \
        > "$GL/.claude/metrics/verify.jsonl"
    OUT_SS=$(gl_ss)
    OUT_ST=$(gl_stop)
    assert_true "v3.12.0 3-RED sensor: fires on SessionStart by typed failures[0].id, <=220 chars, no /investigate" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; c=json.load(sys.stdin)[\"hookSpecificOutput\"][\"additionalContext\"]; assert \"not converging\" in c and \"test_stuck_case\" in c and \"/encode-mistake\" in c and \"/investigate\" not in c and len(c) <= 220, c'" _ "$OUT_SS"
    assert_true "v3.12.0 3-RED sensor: fires on Stop by typed failures[0].id, no /investigate" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; m=json.load(sys.stdin)[\"systemMessage\"]; assert \"not converging\" in m and \"test_stuck_case\" in m and \"/investigate\" not in m, m'" _ "$OUT_ST"

    # plan rung: active plan with in-progress work and no verify at HEAD ⇒ /verify --plan <id>
    rm -f "$GL/.claude/signals/"* "$GL/.claude/metrics/"*
    printf '{"id":"plan-x","status":"active","tasks":[{"id":"t-1","status":"in-progress"}]}' > "$GL/docs/exec-plans/active/plan-x.json"
    OUT=$(gl_ss)
    assert_true "ladder: active plan with in-progress tasks and no verify ⇒ 'next: /verify --plan plan-x' (execute→verify push)" \
        bash -c "printf '%s' \"\$1\" | python3 -c 'import json,sys; c=json.load(sys.stdin)[\"hookSpecificOutput\"][\"additionalContext\"]; assert \"next: /verify --plan plan-x\" in c and \"continue it or run /lifecycle next\" not in c'" _ "$OUT"
    sleep 0.01 2>/dev/null || sleep 1
    printf '{"schema_version":1,"decision":"GREEN","commit":"%s"}' "$GL_SHA" > "$GL/.claude/signals/verify-latest.json"
    assert_output "ladder: a verify newer than the plan silences the plan rung" \
        "doc-drift-check.sh" "{\"hook_event_name\":\"SessionStart\",\"cwd\":\"$GL\"}" "/verify --plan" "no"
    rm -rf "$GL"
else
    echo "SKIP: v3.11.0/v3.12.0 ladder tests (jq not installed; hook degrades silently)"
fi

echo "--- v3.12.0: cross-host detect_gstack(), gstack_has_skill(), gstack_wtree_stamp() ---"
GH_TMP=$(mktemp -d)
mkdir -p "$GH_TMP/src-gstack/bin" "$GH_TMP/src-gstack/review" "$GH_TMP/src-gstack/gstack-ship"
printf '1.111.0.0\n' > "$GH_TMP/src-gstack/VERSION"
printf '# review\n' > "$GH_TMP/src-gstack/review/SKILL.md"
printf '# gstack-ship\n' > "$GH_TMP/src-gstack/gstack-ship/SKILL.md"
printf '#!/bin/sh\necho WT123\n' > "$GH_TMP/src-gstack/bin/gstack-wtree"
chmod +x "$GH_TMP/src-gstack/bin/gstack-wtree"
# --host agy symlink with sibling gstack-ship dir (verifies _is_gstack_root disambiguation)
mkdir -p "$GH_TMP/home-agy/.gemini/antigravity-cli/skills/gstack-ship"
ln -s "$GH_TMP/src-gstack" "$GH_TMP/home-agy/.gemini/antigravity-cli/skills/gstack"
assert_true "detect_gstack: resolves --host agy symlink & ignores sibling gstack-ship dir" \
    bash -c "HOME='$GH_TMP/home-agy' bash -c 'source \"$COMMON_SH\"; detect_gstack && [ \"\$GSTACK_PATH\" = \"$GH_TMP/home-agy/.gemini/antigravity-cli/skills/gstack\" ]'"
# --host gemini
mkdir -p "$GH_TMP/home-gem/.gemini/skills"
ln -s "$GH_TMP/src-gstack" "$GH_TMP/home-gem/.gemini/skills/gstack"
assert_true "detect_gstack: resolves --host gemini symlink" \
    bash -c "HOME='$GH_TMP/home-gem' bash -c 'source \"$COMMON_SH\"; detect_gstack && [ \"\$GSTACK_PATH\" = \"$GH_TMP/home-gem/.gemini/skills/gstack\" ]'"
# workspace .agents/skills/gstack
mkdir -p "$GH_TMP/ws/.agents/skills"
(cd "$GH_TMP/ws" && git init -q . && GIT_Q commit -q --allow-empty -m init)
ln -s "$GH_TMP/src-gstack" "$GH_TMP/ws/.agents/skills/gstack"
assert_true "detect_gstack: resolves workspace .agents/skills/gstack" \
    bash -c "cd '$GH_TMP/ws' && HOME='$GH_TMP/empty-home' bash -c 'source \"$COMMON_SH\"; detect_gstack && [ \"\$GSTACK_PATH\" = \"$GH_TMP/ws/.agents/skills/gstack\" ]'"
# gstack_has_skill: present Core-10 vs absent opt-in pack
assert_true "gstack_has_skill: detects installed Core-10 skill and rejects uninstalled opt-in pack" \
    bash -c "source '$COMMON_SH'; GSTACK_PATH='$GH_TMP/src-gstack'; gstack_has_skill review && gstack_has_skill /gstack-ship && ! gstack_has_skill codex"
# gstack_wtree_stamp: requires git check-ignore on ledger dirs
mkdir -p "$GH_TMP/repo"
(cd "$GH_TMP/repo" && git init -q . && GIT_Q commit -q --allow-empty -m init)
assert_true "gstack_wtree_stamp: refuses stamp when .claude/signals & .claude/metrics are NOT gitignored" \
    bash -c "source '$COMMON_SH'; GSTACK_PATH='$GH_TMP/src-gstack'; [ -z \"\$(gstack_wtree_stamp '$GH_TMP/repo')\" ]"
printf '.claude/signals/\n.claude/metrics/\n' > "$GH_TMP/repo/.gitignore"
assert_true "gstack_wtree_stamp: returns live wtree when ledger dirs ARE gitignored" \
    bash -c "source '$COMMON_SH'; GSTACK_PATH='$GH_TMP/src-gstack'; [ \"\$(gstack_wtree_stamp '$GH_TMP/repo')\" = 'WT123' ]"
rm -rf "$GH_TMP"

echo "--- v3.11.0: idle Stop skips the repo walk (observable find shim) ---"
IW=$(mktemp -d)
(cd "$IW" && git init -q . && printf 'a\n' > f.txt && git add f.txt && GIT_Q commit -q -m init)
SHIM=$(mktemp -d); MARK="$SHIM/ran"
printf '#!/bin/sh\ntouch "%s"; exit 0\n' "$MARK" > "$SHIM/find"; chmod +x "$SHIM/find"
printf '%s' "{\"hook_event_name\":\"Stop\",\"cwd\":\"$IW\"}" | PATH="$SHIM:$PATH" bash "$HOOKS_DIR/doc-drift-check.sh" >/dev/null 2>&1 || true
assert_true "doc-drift Stop: no changed files ⇒ the find walk never runs" test ! -e "$MARK"
printf 'b\n' >> "$IW/f.txt"
printf '%s' "{\"hook_event_name\":\"Stop\",\"cwd\":\"$IW\"}" | PATH="$SHIM:$PATH" bash "$HOOKS_DIR/doc-drift-check.sh" >/dev/null 2>&1 || true
assert_true "doc-drift Stop: a changed file ⇒ the walk runs" test -e "$MARK"
rm -rf "$IW" "$SHIM"

echo ""
echo "--- Claude plugin hooks quoting & structured validator (validate-claude-plugin.py) ---"

CLAUDE_HOOKS_JSON="${SCRIPT_DIR}/../.claude-plugin/hooks.json"
CLAUDE_VALIDATOR="${SCRIPT_DIR}/validate-claude-plugin.py"

assert_true ".claude-plugin/hooks.json: all 7 hook commands quote \${CLAUDE_PLUGIN_ROOT}" python3 -c '
import json, sys
h = json.load(open(sys.argv[1]))["hooks"]
cmds = [x["command"] for es in h.values() for e in es for x in e["hooks"]]
assert len(cmds) == 7, f"expected 7 hook commands, got {len(cmds)}"
for c in cmds:
    assert c.startswith("\"${CLAUDE_PLUGIN_ROOT}\"/hooks/"), f"unquoted command: {c!r}"
' "$CLAUDE_HOOKS_JSON"

SPACE_TMP=$(mktemp -d)
SPACE_PLUGIN="$SPACE_TMP/claude plugin root with spaces"
SPACE_PROJ="$SPACE_TMP/project with spaces"
mkdir -p "$SPACE_PLUGIN" "$SPACE_PROJ/src/types" "$SPACE_PROJ/.claude/metrics"
cp -r "$HOOKS_DIR" "${SCRIPT_DIR}/../templates" "$SPACE_PLUGIN/"
(cd "$SPACE_PROJ" && git init -q . && GIT_Q commit -q --allow-empty -m init)

assert_true ".claude-plugin/hooks.json: all 7 hook commands execute via shell when CLAUDE_PLUGIN_ROOT contains spaces" python3 -c '
import json, os, subprocess, sys
hooks_json, plugin_root, proj_dir = sys.argv[1], sys.argv[2], sys.argv[3]
h = json.load(open(hooks_json))["hooks"]
env = os.environ.copy()
env["CLAUDE_PLUGIN_ROOT"] = plugin_root
benign_inputs = {
    "PreToolUse": json.dumps({"tool_name": "Edit", "cwd": proj_dir, "tool_input": {"file_path": proj_dir + "/src/types/a.ts", "new_string": "export type A = string;", "command": "echo ok"}}),
    "PostToolUse": json.dumps({"tool_name": "Edit", "cwd": proj_dir, "tool_input": {"file_path": proj_dir + "/src/types/a.ts"}}),
    "Stop": json.dumps({"hook_event_name": "Stop", "cwd": proj_dir}),
    "SessionStart": json.dumps({"hook_event_name": "SessionStart", "cwd": proj_dir}),
}
count = 0
for event, groups in h.items():
    for group in groups:
        for hook in group["hooks"]:
            cmd = hook["command"]
            res = subprocess.run(["bash", "-c", cmd], input=benign_inputs[event], text=True, capture_output=True, env=env)
            assert res.returncode == 0, f"{event} ({cmd}) failed with rc={res.returncode}: {res.stderr}"
            count += 1
assert count == 7
# Also verify blocking gate still exits 2 on layer violation under spaced CLAUDE_PLUGIN_ROOT
arch_cmd = h["PreToolUse"][0]["hooks"][0]["command"]
bad_input = json.dumps({"tool_name": "Edit", "cwd": proj_dir, "tool_input": {"file_path": proj_dir + "/src/types/a.ts", "new_string": "import { Btn } from \"../ui/btn\";"}})
bad_res = subprocess.run(["bash", "-c", arch_cmd], input=bad_input, text=True, capture_output=True, env=env)
assert bad_res.returncode == 2 and "Layer violation" in bad_res.stderr, f"expected rc=2 Layer violation, got rc={bad_res.returncode}: {bad_res.stderr}"
' "$CLAUDE_HOOKS_JSON" "$SPACE_PLUGIN" "$SPACE_PROJ"
rm -rf "$SPACE_TMP"

assert_true "validate-claude-plugin.py: positive & negative structured fixtures" python3 -c '
import copy, json, subprocess, sys

validator = sys.argv[1]
root_warn_msg = (
    "CLAUDE.md at the plugin root is not loaded as project context. "
    "To ship context with your plugin, use a skill (skills/<name>/SKILL.md) instead."
)

def run_val(rc, payload):
    raw = payload if isinstance(payload, str) else json.dumps(payload)
    p = subprocess.run(
        [sys.executable, validator, "--exit-code", str(rc), "--json-file", "-"],
        input=raw,
        text=True,
        capture_output=True,
    )
    return p.returncode, p.stdout + p.stderr

base_known_warn = {
    "success": False,
    "strict": True,
    "target": "/repo/.claude-plugin/plugin.json",
    "manifest": {
        "file": "/repo/.claude-plugin/plugin.json",
        "type": "plugin",
        "errors": [],
        "warnings": [],
        "notes": [],
        "gatingHooks": [],
    },
    "contents": [
        {
            "file": "/repo/CLAUDE.md",
            "type": "plugin",
            "errors": [],
            "warnings": [{"path": "root", "message": root_warn_msg, "code": None}],
            "notes": [],
            "gatingHooks": [],
        }
    ],
    "advice": [],
    "directory": {
        "profile": None,
        "findings": [
            {
                "code": "ICON_MISSING",
                "title": "No icon",
                "severity": "warning",
                "blocking": False,
                "hold": False,
                "file": ".claude-plugin/plugin.json",
                "field": "icon",
                "message": "No icon found in the plugin.",
            }
        ],
        "undecided": [],
        "incomplete": False,
        "failure": None,
        "notes": [],
    },
}

# Positive 1: exact documented root-CLAUDE.md warning + nonblocking ICON_MISSING
rc, out = run_val(1, base_known_warn)
assert rc == 0, f"expected allow on exact root-CLAUDE.md warning, got rc={rc}: {out}"

# Positive 2: clean strict pass (exit 0, success true, 0 warnings)
clean = copy.deepcopy(base_known_warn)
clean["success"] = True
clean["contents"] = []
rc, out = run_val(0, clean)
assert rc == 0, f"expected allow on clean success, got rc={rc}: {out}"

# Negative 1: root-CLAUDE.md warning PLUS unquoted hook warning
with_hook_warn = copy.deepcopy(base_known_warn)
with_hook_warn["contents"].append({
    "file": "/repo/.claude-plugin/hooks.json",
    "type": "hooks",
    "errors": [],
    "warnings": [{"path": "hooks.PreToolUse", "message": "Shell command uses ${CLAUDE_PLUGIN_ROOT} without quotes", "code": None}],
})
rc, _ = run_val(1, with_hook_warn)
assert rc != 0, "must deny when hook warning is also present"

# Negative 2: single hook warning only
only_hook_warn = copy.deepcopy(base_known_warn)
only_hook_warn["contents"] = [with_hook_warn["contents"][1]]
rc, _ = run_val(1, only_hook_warn)
assert rc != 0, "must deny single hook warning"

# Negative 3: wrong warning path or wrong warning file
wrong_path = copy.deepcopy(base_known_warn)
wrong_path["contents"][0]["warnings"][0]["path"] = "hooks.PreToolUse"
assert run_val(1, wrong_path)[0] != 0, "must deny wrong warning path"

wrong_file = copy.deepcopy(base_known_warn)
wrong_file["contents"][0]["file"] = "/repo/docs/CLAUDE.md"
assert run_val(1, wrong_file)[0] != 0, "must deny non-root CLAUDE.md file"

missing_code = copy.deepcopy(base_known_warn)
del missing_code["contents"][0]["warnings"][0]["code"]
assert run_val(1, missing_code)[0] != 0, "must deny warning object missing explicit code key"

# Negative 4: real error in manifest or contents
with_manifest_err = copy.deepcopy(base_known_warn)
with_manifest_err["manifest"]["errors"] = [{"path": "hooks", "message": "invalid"}]
assert run_val(1, with_manifest_err)[0] != 0, "must deny manifest error"

with_content_err = copy.deepcopy(base_known_warn)
with_content_err["contents"][0]["errors"] = [{"path": "root", "message": "broken"}]
assert run_val(1, with_content_err)[0] != 0, "must deny content error"

# Negative 5: known root warning PLUS directory blocking=true / failure / incomplete / undecided
dir_blocking = copy.deepcopy(base_known_warn)
dir_blocking["directory"]["findings"][0]["blocking"] = True
assert run_val(1, dir_blocking)[0] != 0, "must deny blocking directory finding"

dir_failure = copy.deepcopy(base_known_warn)
dir_failure["directory"]["failure"] = "scanner failed"
assert run_val(1, dir_failure)[0] != 0, "must deny directory.failure"

dir_incomplete = copy.deepcopy(base_known_warn)
dir_incomplete["directory"]["incomplete"] = True
assert run_val(1, dir_incomplete)[0] != 0, "must deny directory.incomplete"

dir_undecided = copy.deepcopy(base_known_warn)
dir_undecided["directory"]["undecided"] = ["pending"]
assert run_val(1, dir_undecided)[0] != 0, "must deny directory.undecided"

# Negative 6: invalid/empty JSON, missing fields, unknown schema, strict=false
assert run_val(0, "")[0] != 0, "must deny empty payload"
assert run_val(0, "{not valid json")[0] != 0, "must deny invalid JSON"
assert run_val(0, {"unknown": 1})[0] != 0, "must deny unknown schema"
non_strict = copy.deepcopy(clean)
non_strict["strict"] = False
assert run_val(0, non_strict)[0] != 0, "must deny strict=false"

# Negative 7: abnormal CLI exit codes and incoherent exit/status combinations
assert run_val(2, base_known_warn)[0] != 0, "must deny exit code 2"
assert run_val(127, clean)[0] != 0, "must deny exit code 127"
assert run_val(1, clean)[0] != 0, "must deny nonzero exit without known warning"
assert run_val(0, base_known_warn)[0] != 0, "must deny exit 0 with success=false / warnings"
' "$CLAUDE_VALIDATOR"


echo ""
echo "=== Results ==="
echo "Total: $TOTAL | Pass: $PASS | Fail: $FAIL"

if [ "$FAIL" -gt 0 ]; then
    echo "FAILED"
    exit 1
else
    echo "ALL PASSED"
    exit 0
fi
