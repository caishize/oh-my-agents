#!/usr/bin/env bash
#
# Advisory hook bound to TWO events (one script, hooks.json registers it twice):
#   SessionStart — the GATE LADDER (which signal is fresh, the first typed items it hands
#                  back, the next gate skill, the active plan) injected into the MODEL's
#                  context at session open — and again on resume / compact / fork, since
#                  SessionStart fires for those too. Returns before any repo walk.
#   Stop         — the same ladder rendered for the HUMAN (systemMessage only — at Stop an
#                  additionalContext key would CONTINUE the turn), plus doc drift and the
#                  verify-loop termination sensor.
# (1) Gate ladder: ONE mapping, two renderings — never two mappings. Every rung rides a
#     FRESH signal (signal_fresh, docs/SIGNALS.md); a stale signal is a WARN, never a step.
#     The APPROVE rung IS the pre-ship check: verify GREEN AND review APPROVE, both at HEAD,
#     clean tree. It NAMES the next skill; it never invokes one (rule no-orchestration).
# (2) Doc drift (Stop only): recently modified source files vs the docs that describe them.
# (3) Termination sensor (Stop only): three consecutive RED verify records with the SAME
#     reason ⇒ the loop is not converging; name /investigate or encode-mistake instead of
#     another /verify. A sensor, never a controller — it never exits 2.
#
# Codex passes hook input as JSON on stdin:
#   { "hook_event_name": "Stop"|"SessionStart", "session_id": "...", "cwd": "...",
#     "stop_hook_active": true|false (Stop) }
#
# Exit codes:
#   0 - always (advisory only, never blocks)
# Output: one JSON envelope on stdout via emit_advisory — additionalContext (model) at
# SessionStart; systemMessage (human) at Stop. Nothing when there is nothing to say.
# This hook WRITES NOTHING.

set -euo pipefail

# --- Load shared utilities ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"

read_input
EVENT=$(json_get '.hook_event_name // ""' "import sys,json; print(json.load(sys.stdin).get('hook_event_name',''))")
[ -z "$EVENT" ] && EVENT="Stop"

# --- Re-entry guard (before any git/find call) ---
# When Codex is already continuing because of a Stop hook, this hook contributes
# ZERO bytes: re-entry episodes belong to gstack's opt-in verify-gate, which reads the same
# flag and bounds itself; a persistent gate state must never re-fire on each continuation.
STOP_ACTIVE=$(json_get '.stop_hook_active // false' "import sys,json; print(str(json.load(sys.stdin).get('stop_hook_active', False)).lower())")
[ "$STOP_ACTIVE" = "true" ] && exit 0

# --- Addressing: two roots, named once, never mixed ---
# PROJECT_DIR — the harness root; `.codex/signals` and `.codex/metrics` live here.
# REPO_ROOT   — the git toplevel; EVERY path comparison below is repo-root-relative,
#               because that is the path system `git diff --name-only` natively emits.
if ! get_project_dir; then
    # Say it. A check that established nothing must not look like a check that passed.
    emit_advisory "$EVENT" "Doc-drift check skipped: project root unresolved. Set HARNESS_PROJECT_DIR, or run the session inside a git work tree."
    exit 0
fi

git -C "$PROJECT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
REPO_ROOT=$(git -C "$PROJECT_DIR" rev-parse --show-toplevel 2>/dev/null || echo "")
[ -z "$REPO_ROOT" ] && exit 0
REPO_ROOT=$(_canonical_dir "$REPO_ROOT")   # same physical path as PROJECT_DIR, so they compare


# Lifecycle consumes the same read-only decision when hooks are unavailable.
GATE_NUDGE=$(python3 -IB "$SCRIPT_DIR/../scripts/next.py" "$PROJECT_DIR" --advisory 2>/dev/null \
    || echo "Harness evidence unavailable. Check lifecycle before proceeding.")
if [ "$EVENT" = "SessionStart" ]; then
    emit_advisory SessionStart "$GATE_NUDGE"
    exit 0
fi

# Get files modified in the last commit or staged
CHANGED_FILES=$(git -C "$REPO_ROOT" diff --name-only HEAD 2>/dev/null || git -C "$REPO_ROOT" diff --name-only --staged 2>/dev/null || echo "")

if [ -z "$CHANGED_FILES" ]; then
    # Idle turn: the gate line only. No repo walk — a timed-out hook loses its WHOLE output,
    # and the gate hand-off is the part worth keeping.
    emit_advisory Stop "$GATE_NUDGE"
    exit 0
fi

# --- Ledger integrity (only on turns that changed files) ---
# Forks created by earlier versions of this hook survive the addressing fix, and they stay
# invisible: `.codex/` is gitignored, so every git-based check is green on all of them, and
# /harness-dashboard reads the root ledger only. Name them. Merging them back is the user's
# call; deleting them is never the answer to "where did the records go".
LEDGER_WARN=""
FORKED_LEDGERS=""
FORK_COUNT=0
while IFS= read -r cand; do
    [ -z "$cand" ] && continue
    [ "$cand" = "$PROJECT_DIR/.codex/metrics" ] && continue
    # A sibling git work tree (.gstack-worktrees/, ~/conductor/workspaces/, a submodule)
    # owns its OWN ledger — honouring that is the worktree-aware rule, not a fork. Only a
    # copy inside THIS work tree is one.
    CAND_TOP=$(git -C "$cand" rev-parse --show-toplevel 2>/dev/null || echo "")
    [ "$(_canonical_dir "$CAND_TOP")" = "$REPO_ROOT" ] || continue
    FORKED_LEDGERS="${FORKED_LEDGERS}${cand}
"
    FORK_COUNT=$((FORK_COUNT + 1))
    [ "$FORK_COUNT" -ge 5 ] && break
done < <(find "$REPO_ROOT" -maxdepth 4 \
    \( -name node_modules -o -name .git -o -name vendor -o -name dist -o -name .next \) -prune -o \
    -type d -path "*/.codex/metrics" -print 2>/dev/null || true)
if [ -n "$FORKED_LEDGERS" ]; then
    LEDGER_WARN="WARN: metrics ledger is forked — /harness-dashboard reads only ${PROJECT_DIR}/.codex/metrics:"
    while IFS= read -r fork_dir; do
        [ -z "$fork_dir" ] && continue
        LEDGER_WARN="${LEDGER_WARN}
  ${fork_dir#$REPO_ROOT/}"
    done <<< "$FORKED_LEDGERS"
    LEDGER_WARN="${LEDGER_WARN}
  Merge their session-*.jsonl lines into the root ledger before removing the directories."
fi

WARNINGS=""

# Check if architecture-significant files changed but docs weren't updated
HAS_DOC_CHANGES=false

while IFS= read -r file; do
    [ -z "$file" ] && continue
    case "$file" in
        docs/*|*.md|AGENTS.md) HAS_DOC_CHANGES=true ;;
    esac
done <<< "$CHANGED_FILES"

# Check for specific drift signals
# 1. New files added to directories documented in ARCHITECTURE.md
ADDED_FILES=$(git -C "$REPO_ROOT" diff --name-only --diff-filter=A HEAD 2>/dev/null || true)
if [ -f "$REPO_ROOT/docs/ARCHITECTURE.md" ]; then
    while IFS= read -r file; do
        [ -z "$file" ] && continue
        DIR=$(dirname -- "$file")
        if grep -qF -- "$DIR" "$REPO_ROOT/docs/ARCHITECTURE.md" 2>/dev/null; then
            WARNINGS="${WARNINGS}New file '${file}' added to documented directory '${DIR}'.\n"
            WARNINGS="${WARNINGS}   Consider updating docs/ARCHITECTURE.md if this changes the module structure.\n\n"
        fi
    done <<< "$ADDED_FILES"
fi

# 2. Check if API files changed but docs weren't updated
API_CHANGED=false
while IFS= read -r file; do
    case "$file" in
        */api/*|*/routes/*|*/endpoints/*|*/handlers/*) API_CHANGED=true ;;
    esac
done <<< "$CHANGED_FILES"

if [ "$API_CHANGED" = true ] && [ "$HAS_DOC_CHANGES" = false ]; then
    WARNINGS="${WARNINGS}API files were modified but documentation was not updated.\n"
    WARNINGS="${WARNINGS}   Review if API documentation needs updating.\n\n"
fi

# 3. Check if config files changed but docs weren't updated
CONFIG_CHANGED=false
while IFS= read -r file; do
    case "$file" in
        *.config.*|.eslintrc*|.prettierrc*|tsconfig*|pyproject.toml|Makefile)
            CONFIG_CHANGED=true
            ;;
    esac
done <<< "$CHANGED_FILES"

if [ "$CONFIG_CHANGED" = true ] && [ "$HAS_DOC_CHANGES" = false ]; then
    WARNINGS="${WARNINGS}Configuration files changed but documentation was not updated.\n"
    WARNINGS="${WARNINGS}   Check if AGENTS.md or docs/CONVENTIONS.md needs updating.\n\n"
fi

# 4. Check nested AGENTS.md files for drift
# Find all AGENTS.md files in the project (not just root)
if [ -d "$REPO_ROOT" ]; then
    while IFS= read -r agents_md; do
        [ -z "$agents_md" ] && continue
        # Get the directory this AGENTS.md covers, as a REPO_ROOT-relative path — the same
        # path system CHANGED_FILES is in, so the comparison below can actually match.
        AGENTS_DIR=$(dirname "$agents_md")
        # Check 4 is about NESTED AGENTS.md files; the root one covers the whole tree and
        # would fire on every source change.
        if [ "$AGENTS_DIR" = "$REPO_ROOT" ]; then
            continue
        fi
        REL_AGENTS_DIR="${AGENTS_DIR#$REPO_ROOT/}"

        # Check if any changed files are under this AGENTS.md's directory
        SRC_CHANGED_IN_DIR=false
        while IFS= read -r file; do
            [ -z "$file" ] && continue
            case "$file" in
                *.ts|*.js|*.py|*.go|*.rs|*.java|*.rb)
                    if [[ "$file" == "$REL_AGENTS_DIR"/* ]]; then
                        SRC_CHANGED_IN_DIR=true
                        break
                    fi
                    ;;
            esac
        done <<< "$CHANGED_FILES"

        # Check if this AGENTS.md was also modified
        AGENTS_MD_REL="${agents_md#$REPO_ROOT/}"
        AGENTS_MD_CHANGED=false
        if echo "$CHANGED_FILES" | grep -qF "$AGENTS_MD_REL"; then
            AGENTS_MD_CHANGED=true
        fi

        if [ "$SRC_CHANGED_IN_DIR" = true ] && [ "$AGENTS_MD_CHANGED" = false ]; then
            WARNINGS="${WARNINGS}Source files changed under '${REL_AGENTS_DIR}/' but its AGENTS.md was not updated.\n"
            WARNINGS="${WARNINGS}   Review: ${AGENTS_MD_REL}\n\n"
        fi
    done < <(find "$REPO_ROOT" -maxdepth 5 -name "AGENTS.md" -not -path "*/.git/*" -not -path "*/node_modules/*" -not -path "*/vendor/*" -not -path "*/.next/*" -not -path "*/dist/*" -not -path "*/.claude/gstack-rendered/*" 2>/dev/null || true)
fi

# 5. Check if active execution plans reference modified files
if [ -d "$REPO_ROOT/docs/exec-plans/active" ]; then
    while IFS= read -r plan_file; do
        [ -z "$plan_file" ] && continue
        PLAN_NAME=$(basename "$plan_file")
        while IFS= read -r file; do
            [ -z "$file" ] && continue
            if grep -qF "$file" "$plan_file" 2>/dev/null; then
                WARNINGS="${WARNINGS}Modified file '${file}' is referenced in active plan '${PLAN_NAME}'.\n"
                WARNINGS="${WARNINGS}   Review plan status: docs/exec-plans/active/${PLAN_NAME}\n\n"
                break
            fi
        done <<< "$CHANGED_FILES"
    done < <(find "$REPO_ROOT/docs/exec-plans/active" -type f -name "*.json" -o -name "*.md" 2>/dev/null || true)
fi

# 6. Warn if a new directory with 5+ files was created without a AGENTS.md
NEW_DIRS=$(printf '%s\n' "$ADDED_FILES" | sed -n 's|/[^/]*$||p' | sort -u)
while IFS= read -r dir; do
    [ -z "$dir" ] && continue
    # Skip root, docs, and hidden directories
    case "$dir" in
        .|docs|docs/*|.git|.git/*|.codex|.codex/*|node_modules|node_modules/*) continue ;;
    esac
    # Count files in this directory (including newly added)
    # $dir is repo-root-relative (git's native output) — resolve it against REPO_ROOT.
    FILE_COUNT=$(find "$REPO_ROOT/$dir" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')
    if [ "$FILE_COUNT" -ge 5 ]; then
        if [ ! -f "$REPO_ROOT/$dir/AGENTS.md" ]; then
            WARNINGS="${WARNINGS}Directory '${dir}/' has ${FILE_COUNT} files but no AGENTS.md.\n"
            WARNINGS="${WARNINGS}   Consider adding a AGENTS.md for agent context. Threshold: 5 files.\n\n"
        fi
    fi
done <<< "$NEW_DIRS"

# Output — one envelope through emit_advisory (zero bytes when clean). The gate line is
# assembled FIRST so the 400-char cap trims drift text, never the hand-off.
OUT="$GATE_NUDGE"
[ -n "$LEDGER_WARN" ] && OUT="${OUT:+$OUT
}$LEDGER_WARN"
if [ -n "$WARNINGS" ]; then
    OUT="${OUT:+$OUT
}$(printf 'Documentation Drift Check\n%b\nRun entropy-sweep for the full analysis.' "$WARNINGS")"
fi
emit_advisory Stop "$OUT"

exit 0
