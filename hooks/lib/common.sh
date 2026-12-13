#!/usr/bin/env bash
#
# Shared utilities for oh-my-agents hooks.
# Source this file from hook scripts:
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   source "${SCRIPT_DIR}/lib/common.sh"
#
# Provides:
#   read_input          — reads stdin into $INPUT
#   json_get <jq> <py>  — extract value from $INPUT using jq or python3 fallback
#   get_file_path       — extract .tool_input.file_path from $INPUT
#   get_content         — extract content + new_string from $INPUT
#   get_command         — extract .tool_input.command from $INPUT (for Bash hooks)
#   find_harness_json <start-dir> — walk up to find .claude/harness.json
#   load_harness_config <harness-file> — load providers_path and layer_dirs
#   resolve_layer <path> — return layer name for a file path (uses harness.json + fallback)
#   resolve_layer_index <path> — return numeric layer index (0-5, or -1)
#   layer_name_to_index <name> — convert layer name to index
#   add_violation <msg>  — append to $VIOLATIONS (caller must declare VIOLATIONS="")
#   get_project_dir [hint] — SETS PROJECT_DIR + PROJECT_DIR_SOURCE (never addresses off cwd)
#   find_project_root <path> — walk up to a VCS/.claude/build marker
#   find_build_root <path> — walk up to the nearest build manifest (monorepo package dir)
#   resolve_metrics_dir <root> <source> — SETS METRICS_DIR; creates only under env|git roots
#   harness_root        — project root for SKILL.md snippets (no hook stdin); echoes "." last
#   gstack_detect       — ONE gstack + gbrain detection (GSTACK_PATH, SLUG, GSTACK_PROJECTS, GBRAIN_*)
#   emit_advisory <event> <text> — advisory hook output on the right channel per event
#   signal_fresh <root> <signal.json> [<decision>] [--advance] — the Gate API freshness predicate
#   append_history_record <dir> <file.jsonl> <json> — validated, locked append (verify/reviews history)

# --- Plugin root & Input ---
# Derive the physical plugin root from BASH_SOURCE[0] first so empty, "/" or stale
# CLAUDE_PLUGIN_ROOT / AGY_PLUGIN_ROOT values in the environment cannot misroute hooks.
_OH_MY_AGENTS_SELF_ROOT=""
if [ -n "${BASH_SOURCE[0]:-}" ]; then
    _OH_MY_AGENTS_SELF_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd -P || echo "")"
fi
if [ -n "$_OH_MY_AGENTS_SELF_ROOT" ] && [ -f "$_OH_MY_AGENTS_SELF_ROOT/hooks/lib/common.sh" ]; then
    OH_MY_AGENTS_ROOT="$_OH_MY_AGENTS_SELF_ROOT"
elif [ -n "${PLUGIN_ROOT:-}" ] && [ "${PLUGIN_ROOT}" != "/" ] && [ -f "${PLUGIN_ROOT%/}/hooks/lib/common.sh" ]; then
    OH_MY_AGENTS_ROOT="$(cd "${PLUGIN_ROOT}" 2>/dev/null && pwd -P)"
elif [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ "${CLAUDE_PLUGIN_ROOT}" != "/" ] && [ -f "${CLAUDE_PLUGIN_ROOT%/}/hooks/lib/common.sh" ]; then
    OH_MY_AGENTS_ROOT="$(cd "${CLAUDE_PLUGIN_ROOT}" 2>/dev/null && pwd -P)"
elif [ -n "${AGY_PLUGIN_ROOT:-}" ] && [ "${AGY_PLUGIN_ROOT}" != "/" ] && [ -f "${AGY_PLUGIN_ROOT%/}/hooks/lib/common.sh" ]; then
    OH_MY_AGENTS_ROOT="$(cd "${AGY_PLUGIN_ROOT}" 2>/dev/null && pwd -P)"
else
    OH_MY_AGENTS_ROOT=""
fi
if [ -n "$OH_MY_AGENTS_ROOT" ]; then
    export OH_MY_AGENTS_ROOT
    export PLUGIN_ROOT="$OH_MY_AGENTS_ROOT"
    export CLAUDE_PLUGIN_ROOT="$OH_MY_AGENTS_ROOT"
    export AGY_PLUGIN_ROOT="$OH_MY_AGENTS_ROOT"
fi

read_input() {
    # Match the adapter limit (8 MiB). A truncated JSON payload must never silently skip checks.
    INPUT=$(head -c 8388609)
    if [ "${#INPUT}" -gt 8388608 ]; then
        echo "Hook input exceeds 8 MiB; split the edit and retry." >&2
        exit 2
    fi
    # Ensure INPUT is never unset (set -u would kill downstream json_get calls)
    INPUT="${INPUT:-}"
}

# --- JSON parsing: prefer jq, fallback to python3 ---

json_get() {
    local jq_expr="$1"
    local py_expr="$2"
    if command -v jq >/dev/null 2>&1; then
        echo "$INPUT" | jq -r "$jq_expr" 2>/dev/null || echo ""
    elif command -v python3 >/dev/null 2>&1; then
        echo "$INPUT" | python3 -c "$py_expr" 2>/dev/null || echo ""
    else
        echo ""
    fi
}

# --- Common field extractors ---

get_file_path() {
    json_get \
        '.tool_input.file_path // ""' \
        "import sys,json; print(json.load(sys.stdin).get('tool_input',{}).get('file_path',''))"
}

get_content() {
    json_get \
        '(.tool_input.content // "") + (.tool_input.new_string // "")' \
        "import sys,json; d=json.load(sys.stdin).get('tool_input',{}); print((d.get('content','') or '')+(d.get('new_string','') or ''))"
}

get_command() {
    json_get \
        '.tool_input.command // ""' \
        "import sys,json; print(json.load(sys.stdin).get('tool_input',{}).get('command',''))"
}

get_tool_name() {
    json_get \
        '.tool_name // ""' \
        "import sys,json; print(json.load(sys.stdin).get('tool_name',''))"
}

get_cwd() {
    local result
    result=$(json_get \
        '.cwd // .workspacePaths[0] // ""' \
        "import sys,json; d=json.load(sys.stdin); ws=d.get('workspacePaths') or []; print(d.get('cwd') or (ws[0] if isinstance(ws,list) and ws and isinstance(ws[0],str) else '') or '')")
    # Return empty on bad input — callers must check and exit 0, not guess
    echo "$result"
}

# --- Project root resolution ---
#
# The hook input's `.cwd` is "wherever the last `cd` left the session" — Claude Code's Bash
# tool keeps cwd across calls by design, so one `cd backend && pytest` makes every later hook
# believe the project root is backend/. Addressing off it forks the metrics ledger and mixes
# path systems (repo-relative git output vs. cwd-relative paths) into comparisons that then
# never match. One fixed order instead, most authoritative first:
#
#   1. $CLAUDE_PROJECT_DIR       — the harness states the root; nothing beats it
#   2. git toplevel of `.cwd`    — a fact about the tree, not about where we stand
#   3. marker walk from a file   — VCS/.claude first, build manifests last
#   4. empty                     — callers exit 0 (see get_cwd's contract); never guess
#
# PROJECT_DIR_SOURCE records WHICH tier answered, because that decides what a caller may
# create. AUTHORITATIVE: `env` (tier 1) and `git` (tier 2, or a tier-3 walk that hit a real
# VCS root — the same fact, reached from the file instead of from cwd). DERIVED: `marker`
# (tier 3 landing on `.claude/` or a bare build manifest) — a build manifest marks a monorepo
# *package*, not a project. See resolve_metrics_dir: creating a ledger has to follow from
# KNOWING the root, never from where the process happens to stand.

PROJECT_DIR="${PROJECT_DIR:-}"
PROJECT_DIR_SOURCE="${PROJECT_DIR_SOURCE:-}"

# Resolve a directory to its physical path. Roots reached by different routes
# ($CLAUDE_PROJECT_DIR through a symlink vs. `git rev-parse` through the real path) must
# compare equal, or the same directory reads as two — which would make a hook report the
# project's own ledger as a stray copy. Always succeeds; echoes the input on failure.
_canonical_dir() {
    local d="${1:-}"
    if [ -z "$d" ]; then
        echo ""
        return 0
    fi
    if [ "$d" = "/" ]; then
        echo "/"
        return 0
    fi
    ( cd "$d" 2>/dev/null && pwd -P ) || echo "${d%/}"
}

# Return 0 if <dir> is an existing directory, not "/", not $HOME, and not a read-only
# or external plugin install directory.
_is_usable_project_root() {
    local d="${1:-}" ref="${2:-}"
    [ -n "$d" ] && [ -d "$d" ] || return 1
    local canon
    canon=$(_canonical_dir "$d")
    [ -n "$canon" ] && [ "$canon" != "/" ] || return 1
    if [ -n "${HOME:-}" ] && [ -d "${HOME}" ]; then
        local home_canon
        home_canon=$(_canonical_dir "$HOME")
        [ "$canon" = "$home_canon" ] && return 1
    fi
    if [ -n "${OH_MY_AGENTS_ROOT:-}" ] && [ "$canon" = "$OH_MY_AGENTS_ROOT" ]; then
        [ -w "$canon" ] || return 1
        if [ -n "$ref" ]; then
            local ref_dir="$ref"
            [ -d "$ref_dir" ] || ref_dir=$(dirname "$ref_dir")
            local ref_canon
            ref_canon=$(_canonical_dir "$ref_dir")
            case "$ref_canon/" in
                "$canon/"*) ;;
                *) return 1 ;;
            esac
        fi
    fi
    return 0
}

_is_valid_env_project_dir() {
    local cand="${1:-}" ref="${2:-}"
    _is_usable_project_root "$cand" "$ref" || return 1
    local canon
    canon=$(_canonical_dir "$cand")
    if [ -n "$ref" ]; then
        local ref_dir="$ref"
        [ -d "$ref_dir" ] || ref_dir=$(dirname "$ref_dir")
        if [ -d "$ref_dir" ]; then
            local ref_canon
            ref_canon=$(_canonical_dir "$ref_dir")
            case "$ref_canon/" in
                "$canon/"*) return 0 ;;
            esac
            if [ ! -d "$canon/.claude" ] && [ ! -e "$canon/.git" ]; then
                return 1
            fi
        fi
    fi
    return 0
}

_set_project_dir() {
    PROJECT_DIR=$(_canonical_dir "$1")
    PROJECT_DIR_SOURCE="$2"
}

# Walk up from <path> (file or directory) to the nearest project-root marker.
# VCS and harness markers outrank build manifests: in a monorepo `backend/pyproject.toml`
# marks a package, not the project. Echoes the directory, or empty when nothing matches.
find_project_root() {
    local dir="${1:-}"
    if [ -z "$dir" ]; then
        echo ""
        return 1
    fi
    local orig="$dir"
    [ -d "$dir" ] || dir=$(dirname "$dir")
    local home_canon=""
    [ -n "${HOME:-}" ] && [ -d "${HOME}" ] && home_canon=$(_canonical_dir "$HOME")
    local vcs="" harness="" build="" candidate=""
    while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "." ]; do
        local cur_canon
        cur_canon=$(_canonical_dir "$dir")
        [ -n "$home_canon" ] && [ "$cur_canon" = "$home_canon" ] && break
        if ! _is_usable_project_root "$dir" "$orig"; then
            dir=$(dirname "$dir")
            continue
        fi
        if [ -z "$vcs" ] && { [ -f "${dir}/.git/HEAD" ] || [ -f "${dir}/.git" ] || [ -d "${dir}/.hg" ] || [ -d "${dir}/.svn" ]; }; then
            vcs="$dir"
        fi
        if [ -z "$harness" ] && [ -d "${dir}/.claude" ]; then
            harness="$dir"
        fi
        if [ -z "$build" ] && { [ -f "${dir}/package.json" ] || [ -f "${dir}/pyproject.toml" ] || \
                                [ -f "${dir}/Cargo.toml" ] || [ -f "${dir}/go.mod" ] || \
                                [ -f "${dir}/tsconfig.json" ]; }; then
            build="$dir"
        fi
        dir=$(dirname "$dir")
    done
    for candidate in "$vcs" "$harness" "$build"; do
        if [ -n "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    echo ""
    return 1
}

# Nearest ancestor of <path> carrying a build manifest — the directory a type-check or a
# compile has to run in. Deliberately NOT the project root: for `backend/src/x.py` in a
# monorepo this is `backend/`, which is exactly right for `tsc`/`cargo` and exactly wrong
# for the ledger. Echoes the directory, or empty.
find_build_root() {
    local dir="${1:-}"
    if [ -z "$dir" ]; then
        echo ""
        return 1
    fi
    [ -d "$dir" ] || dir=$(dirname "$dir")
    while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "." ]; do
        if [ -f "${dir}/package.json" ] || [ -f "${dir}/tsconfig.json" ] || \
           [ -f "${dir}/pyproject.toml" ] || [ -f "${dir}/Cargo.toml" ]; then
            echo "$dir"
            return 0
        fi
        dir=$(dirname "$dir")
    done
    echo ""
    return 1
}

# Resolve the project root by the order documented above.
# SETS variables (like find_harness_json) rather than echoing, because the source matters
# as much as the path:
#   PROJECT_DIR         — the root, or "" when it cannot be established
#   PROJECT_DIR_SOURCE  — env | git | marker | "" (authoritative iff env or git)
# Optional $1: a file path to walk up from when tiers 1-2 miss (defaults to the input's
# .tool_input.file_path). Returns 0 when resolved, 1 when not — on 1 callers must exit 0
# and say so, not fall back to $(pwd).
get_project_dir() {
    PROJECT_DIR=""
    PROJECT_DIR_SOURCE=""

    local cwd hint ref_path
    cwd=$(get_cwd)
    hint="${1:-}"
    [ -z "$hint" ] && hint=$(get_file_path)
    ref_path="${hint:-$cwd}"

    if _is_valid_env_project_dir "${CLAUDE_PROJECT_DIR:-}" "$ref_path"; then
        _set_project_dir "$CLAUDE_PROJECT_DIR" "env"
        return 0
    fi
    if _is_valid_env_project_dir "${AGY_PROJECT_DIR:-}" "$ref_path"; then
        _set_project_dir "$AGY_PROJECT_DIR" "env"
        return 0
    fi

    local top
    if [ -n "$cwd" ] && [ -d "$cwd" ]; then
        top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null || echo "")
        if [ -n "$top" ] && _is_usable_project_root "$top" "$ref_path"; then
            _set_project_dir "$top" "git"
            return 0
        fi
    fi

    if [ -n "$hint" ]; then
        top=$(find_project_root "$hint" || echo "")
        if [ -n "$top" ] && _is_usable_project_root "$top" "$hint"; then
            # A VCS root found by the walk is the same fact `git rev-parse` reports, just
            # reached from the file instead of from cwd — authoritative. A bare build
            # manifest is not: in a monorepo it marks a package, so it stays DERIVED.
            if [ -f "${top}/.git/HEAD" ] || [ -f "${top}/.git" ] || [ -d "${top}/.hg" ] || [ -d "${top}/.svn" ]; then
                _set_project_dir "$top" "git"
            else
                _set_project_dir "$top" "marker"
            fi
            return 0
        fi
    fi

    local ws0
    ws0=$(json_get '.workspacePaths[0] // ""' "import sys,json; ws=json.load(sys.stdin).get('workspacePaths') or []; print(ws[0] if isinstance(ws,list) and ws and isinstance(ws[0],str) else '')")
    if [ -n "$ws0" ] && _is_usable_project_root "$ws0" "$ref_path"; then
        _set_project_dir "$ws0" "env"
        return 0
    fi

    return 1
}

# Resolve the metrics ledger directory under a project root.
# The ledger fork this guards against is self-reinforcing: once `backend/.claude/` exists,
# every later marker walk finds it first and routes that whole subtree into the copy. So:
#   - an existing ledger (or an existing `.claude/`) is always appended to
#   - a missing one is CREATED only under an authoritative root (env|git)
#   - a derived root with no `.claude/` gets nothing — no home is invented
# Sets: METRICS_DIR ("" when the ledger may not be created). Returns 0 on success.
resolve_metrics_dir() {
    local root="${1:-}"
    local source="${2:-}"
    METRICS_DIR=""
    _is_usable_project_root "$root" || return 1
    local canon
    canon=$(_canonical_dir "$root")
    local dir="${canon}/.claude/metrics"
    if [ -d "$dir" ]; then
        if [ ! -w "$dir" ]; then
            echo "session-metrics: metrics directory is not writable: $dir" >&2
            return 1
        fi
        METRICS_DIR="$dir"
        return 0
    fi
    case "$source" in
        env|git) : ;;
        *) [ -d "${canon}/.claude" ] || return 1 ;;
    esac
    if ! mkdir -p "$dir" 2>/dev/null || [ ! -w "$dir" ]; then
        echo "session-metrics: cannot create or write metrics directory: $dir" >&2
        return 1
    fi
    METRICS_DIR="$dir"
    return 0
}

# The project root for callers that have no hook stdin — SKILL.md snippets, and the
# repo-local probes below (`.claude/skills`, `.claude/integration.json`). Same order as
# get_project_dir minus the hook-input tier: an already-resolved $PROJECT_DIR, then
# $CLAUDE_PROJECT_DIR, then the git toplevel of the process cwd, then marker walk / cwd.
# Fails closed (return 1) rather than returning "" or "/" or $HOME or a read-only plugin root.
harness_root() {
    local pwd_real top
    pwd_real=$(pwd -P 2>/dev/null || echo "")
    top=$(git rev-parse --show-toplevel 2>/dev/null || echo "")

    if [ -n "${PROJECT_DIR:-}" ] && _is_valid_env_project_dir "${PROJECT_DIR}" "$pwd_real"; then
        echo "$(_canonical_dir "$PROJECT_DIR")"
        return 0
    fi
    if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && _is_valid_env_project_dir "${CLAUDE_PROJECT_DIR}" "$pwd_real"; then
        local c_canon
        c_canon=$(_canonical_dir "$CLAUDE_PROJECT_DIR")
        if [ -z "$top" ] || ! _is_usable_project_root "$top" "$pwd_real" || [ "$c_canon" = "$(_canonical_dir "$top")" ]; then
            echo "$c_canon"
            return 0
        fi
    fi
    if [ -n "${AGY_PROJECT_DIR:-}" ] && _is_valid_env_project_dir "${AGY_PROJECT_DIR}" "$pwd_real"; then
        local a_canon
        a_canon=$(_canonical_dir "$AGY_PROJECT_DIR")
        if [ -z "$top" ] || ! _is_usable_project_root "$top" "$pwd_real" || [ "$a_canon" = "$(_canonical_dir "$top")" ]; then
            echo "$a_canon"
            return 0
        fi
    fi
    if [ -n "$top" ] && _is_usable_project_root "$top" "$pwd_real"; then
        echo "$(_canonical_dir "$top")"
        return 0
    fi
    if [ -n "$pwd_real" ]; then
        local marker_root
        marker_root=$(find_project_root "$pwd_real" || echo "")
        if [ -n "$marker_root" ] && _is_usable_project_root "$marker_root" "$pwd_real"; then
            echo "$(_canonical_dir "$marker_root")"
            return 0
        fi
        if _is_usable_project_root "$pwd_real" "$pwd_real"; then
            echo "$(_canonical_dir "$pwd_real")"
            return 0
        fi
    fi
    echo "harness_root: cannot establish a safe project root from '${pwd_real:-<empty>}'" >&2
    return 1
}

# Validate <root> and create/verify writable state directory(ies) under <root>/.claude/<subpath>.
# Fails loudly (return 1) before any write if <root> is empty, "/", $HOME, read-only plugin root, or unwritable.
ensure_harness_dir() {
    local root="${1:-}"
    shift 2>/dev/null || true
    if ! _is_usable_project_root "$root"; then
        echo "ensure_harness_dir: invalid or unsafe project root '${root:-<empty>}'" >&2
        return 1
    fi
    local canon sub target
    canon=$(_canonical_dir "$root")
    if [ "$#" -eq 0 ]; then
        set -- ""
    fi
    for sub in "$@"; do
        if [ -n "$sub" ]; then
            target="${canon}/.claude/${sub#/}"
        else
            target="${canon}/.claude"
        fi
        if ! mkdir -p "$target" 2>/dev/null || [ ! -w "$target" ]; then
            echo "ensure_harness_dir: state directory is not writable: $target" >&2
            return 1
        fi
    done
    return 0
}

# --- Harness config loading ---

# Initialize harness config variables with defaults
HARNESS_FILE=""
HARNESS_ROOT=""
PROVIDERS_PATH=""
HARNESS_LAYER_DIRS=""
SIBLING_LAYERS=""

# Walk up from a directory to find .claude/harness.json
# Sets: HARNESS_FILE, HARNESS_ROOT
find_harness_json() {
    local search_dir="$1"
    local orig="$search_dir"
    HARNESS_FILE=""
    HARNESS_ROOT=""
    local home_canon=""
    [ -n "${HOME:-}" ] && [ -d "${HOME}" ] && home_canon=$(_canonical_dir "$HOME")
    while [ -n "$search_dir" ] && [ "$search_dir" != "/" ] && [ "$search_dir" != "." ]; do
        local cur_canon
        cur_canon=$(_canonical_dir "$search_dir")
        [ -n "$home_canon" ] && [ "$cur_canon" = "$home_canon" ] && break
        if _is_usable_project_root "$search_dir" "$orig" && [ -f "${search_dir}/.claude/harness.json" ]; then
            HARNESS_FILE="${search_dir}/.claude/harness.json"
            HARNESS_ROOT="$search_dir"
            return 0
        fi
        search_dir=$(dirname "$search_dir")
    done
    return 1
}

# Load config from harness.json
# Sets: PROVIDERS_PATH, HARNESS_LAYER_DIRS, SIBLING_LAYERS
load_harness_config() {
    local harness_file="$1"
    PROVIDERS_PATH=""
    HARNESS_LAYER_DIRS=""
    SIBLING_LAYERS=""
    if [ -z "$harness_file" ] || [ ! -f "$harness_file" ]; then
        return 1
    fi
    if command -v jq >/dev/null 2>&1; then
        PROVIDERS_PATH=$(jq -r '.providers_path // ""' "$harness_file" 2>/dev/null || echo "")
        HARNESS_LAYER_DIRS=$(jq -r '.layer_dirs // .target_layer_model.default_layer_dirs // empty' "$harness_file" 2>/dev/null || echo "")
        SIBLING_LAYERS=$(jq -r '(.sibling_layers // []) | .[]' "$harness_file" 2>/dev/null | tr '\n' ',' || echo "")
    elif command -v python3 >/dev/null 2>&1; then
        PROVIDERS_PATH=$(python3 -c "import json; print(json.load(open('${harness_file}')).get('providers_path',''))" 2>/dev/null || echo "")
        HARNESS_LAYER_DIRS=$(python3 -c "import json; c=json.load(open('${harness_file}')); d=c.get('layer_dirs') or c.get('target_layer_model',{}).get('default_layer_dirs',{}); print(json.dumps(d) if d else '')" 2>/dev/null || echo "")
        SIBLING_LAYERS=$(python3 -c "import json; print(','.join(json.load(open('${harness_file}')).get('sibling_layers',[])))" 2>/dev/null || echo "")
    fi
}

# Check if two layers are siblings (allowed to import from each other)
# sibling_layers format in harness.json: ["service:runtime", "ui:pages"]
# SIBLING_LAYERS is a comma-separated string: "service:runtime,ui:pages,"
are_sibling_layers() {
    local layer_a="$1"
    local layer_b="$2"
    if [ -z "${SIBLING_LAYERS:-}" ]; then
        return 1
    fi
    # Check both orderings: a:b and b:a
    if echo ",$SIBLING_LAYERS" | grep -qE ",${layer_a}:${layer_b},|,${layer_b}:${layer_a},"; then
        return 0
    fi
    return 1
}

# --- gstack integration utilities ---

# Validate a candidate gstack root directory (must be a directory or symlink to directory
# containing VERSION, bin/, or llms.txt — prevents prefixed skill dirs like gstack-ship/
# from shadowing the actual gstack installation root).
_is_gstack_root() {
    local p="${1:-}"
    [ -n "$p" ] && [ -d "$p" ] || return 1
    [ -f "$p/VERSION" ] || [ -d "$p/bin" ] || [ -f "$p/llms.txt" ]
}

# Detect gstack installation path (glob-based — gstack reorganizes; rule glob-over-exact-path).
# Probes Antigravity (--host agy), workspace .agents, Gemini (--host gemini), and Claude roots,
# honoring symlinks created by gstack ./setup and preferring exact <root>/gstack over gstack-*.
# Sets: GSTACK_PATH (empty if not found)
detect_gstack() {
    GSTACK_PATH=""
    local root p base
    base=$(harness_root 2>/dev/null || echo "")
    local roots=(
        "$HOME/.gemini/antigravity-cli/skills"
        "$HOME/.gemini/config/skills"
        "$HOME/.agents/skills"
        "$HOME/.gemini/skills"
        "$HOME/.claude/skills"
        "$HOME/.claude/plugins"
    )
    if [ -n "$base" ]; then
        roots=(
            "$HOME/.gemini/antigravity-cli/skills"
            "${base}/.gemini/antigravity-cli/skills"
            "${base}/.agents/skills"
            "$HOME/.agents/skills"
            "$HOME/.gemini/skills"
            "${base}/.gemini/skills"
            "$HOME/.gemini/config/skills"
            "$HOME/.claude/skills"
            "${base}/.claude/skills"
            "$HOME/.claude/plugins"
            "${base}/.claude/plugins"
        )
    fi
    # Pass 1: exact <root>/gstack (dir or symlink) validated as a real gstack root.
    for root in "${roots[@]}"; do
        [ -d "$root" ] || continue
        if _is_gstack_root "$root/gstack"; then
            GSTACK_PATH="$root/gstack"
            return 0
        fi
    done
    # Pass 2: maxdepth-2 glob (dirs and symlinks) validated as a real gstack root.
    for root in "${roots[@]}"; do
        [ -d "$root" ] || continue
        while IFS= read -r -d '' p; do
            if _is_gstack_root "$p"; then
                GSTACK_PATH="$p"
                return 0
            fi
        done < <(find "$root" -maxdepth 2 \( -type d -o -type l \) -name 'gstack*' -print0 2>/dev/null || true)
    done
    return 1
}

# Pure local-filesystem capability probe: is gstack skill <name> installed (Core-10 or opt-in pack)?
# Checks host skill root siblings (<name>/, gstack-<name>/), inside $GSTACK_PATH, and project enclave.
# Zero network, no hard-coded pack names (rule glob-over-exact-path).
gstack_has_skill() {
    local name="${1#/}"
    [ -n "$name" ] || return 1
    [ -n "${GSTACK_PATH:-}" ] || detect_gstack || return 1
    local host_root base
    host_root=$(dirname "$GSTACK_PATH")
    base=$(harness_root 2>/dev/null || echo "")
    local cand
    for cand in \
        "$host_root/$name/SKILL.md" \
        "$host_root/gstack-$name/SKILL.md" \
        "$GSTACK_PATH/$name/SKILL.md" \
        "$GSTACK_PATH/skills/$name/SKILL.md" \
        "${base:+$base/.claude/gstack-rendered/$name/SKILL.md}"; do
        [ -n "$cand" ] && [ -f "$cand" ] && return 0
    done
    return 1
}

# Unified optional wtree stamp for /verify and /harness-review (mirrors signal_fresh).
# Emits the live bin/gstack-wtree fingerprint ONLY when the binary is executable AND both
# ledger dirs are gitignored (an un-ignored ledger would mutate the fingerprint on write).
gstack_wtree_stamp() {
    local root="${1:-}"
    [ -n "$root" ] || root=$(harness_root 2>/dev/null || echo "")
    [ -n "$root" ] || return 1
    [ -n "${GSTACK_PATH:-}" ] || detect_gstack || return 1
    [ -x "$GSTACK_PATH/bin/gstack-wtree" ] || return 1
    git -C "$root" check-ignore -q .claude/signals/verify-latest.json 2>/dev/null || return 1
    git -C "$root" check-ignore -q .claude/metrics/verify.jsonl 2>/dev/null || return 1
    local fp=""
    if command -v timeout >/dev/null 2>&1; then
        fp=$(cd "$root" && timeout 2 "$GSTACK_PATH/bin/gstack-wtree" 2>/dev/null || echo "")
    else
        fp=$(cd "$root" && "$GSTACK_PATH/bin/gstack-wtree" 2>/dev/null || echo "")
    fi
    [ -n "$fp" ] || return 1
    printf '%s' "$fp"
}

# ONE-CALL gstack detection for skills and hooks (the single detection implementation —
# SKILL.md files source this via hooks/lib/common.sh and call it instead of restating probes).
# Sets: GSTACK_PATH, SLUG (and PROJECT_SLUG), GSTACK_PROJECTS, GSTACK_ANALYTICS, plus the
# gbrain_detect() set (GBRAIN_WT, GBRAIN_LEARNINGS, GBRAIN_CLI, GBRAIN_REMOTE, GSTACK_TIMELINE…).
# Returns 0 when gstack is present, 1 when absent (graceful degrade — never an error).
gstack_detect() {
    detect_gstack || true
    resolve_project_slug
    SLUG="$PROJECT_SLUG"
    resolve_gstack_paths
    gbrain_detect || true
    [ -n "$GSTACK_PATH" ]
}

# gstack state root — the same order gstack's own bin/gstack-paths uses (GSTACK_HOME first,
# then ~/.gstack). An install that sets GSTACK_HOME keeps every artifact there; probing
# ~/.gstack on such a machine is the unreachable-directory failure with a different cause.
gstack_home() {
    echo "${GSTACK_HOME:-$HOME/.gstack}"
}

# Resolve project slug for gstack artifact paths — gstack's slug is `owner-repo` from the
# origin remote, NOT the directory basename. Precedence mirrors bin/gstack-slug:
#   0. $GSTACK_PROJECT_SLUG (gstack's documented escape hatch)
#   1. bin/gstack-slug — it prints TWO lines, `SLUG=…` and `BRANCH=…` (its header documents
#      `eval "$(gstack-slug)"`); take the SLUG= line only. Never eval a foreign binary's
#      output, never capture raw stdout (that put a newline and `BRANCH=` into every path).
#   2. gstack's own slug cache (`<gstack_home>/slug-cache/`, one file per cwd, encoding
#      unverified — a miss costs nothing; never the primary)
#   3. `owner-repo` derived from the origin URL; bare basename only when there is no origin
# Sets: PROJECT_SLUG
resolve_project_slug() {
    PROJECT_SLUG="${GSTACK_PROJECT_SLUG:-}"
    if [ -z "$PROJECT_SLUG" ] && [ -n "${GSTACK_PATH:-}" ] && [ -x "$GSTACK_PATH/bin/gstack-slug" ]; then
        PROJECT_SLUG=$("$GSTACK_PATH/bin/gstack-slug" 2>/dev/null | sed -n 's/^SLUG=//p' | head -1)
    fi
    if [ -z "$PROJECT_SLUG" ]; then
        local cache_dir cache_file
        cache_dir="$(gstack_home)/slug-cache"
        cache_file="$cache_dir/$(pwd -P 2>/dev/null | tr '/' '_')"
        [ -f "$cache_file" ] && PROJECT_SLUG=$(head -c 200 "$cache_file" 2>/dev/null | tr -cd 'a-zA-Z0-9._-')
    fi
    if [ -z "$PROJECT_SLUG" ]; then
        local origin
        origin=$(git -C "$(harness_root)" remote get-url origin 2>/dev/null || echo "")
        if [ -n "$origin" ]; then
            # git@host:owner/repo.git | https://host/owner/repo.git → owner-repo
            PROJECT_SLUG=$(printf '%s' "$origin" | sed -E 's#\.git/?$##; s#^.*[:/]([^/]+)/([^/]+)$#\1-\2#' | tr -cd 'a-zA-Z0-9._-')
        fi
    fi
    if [ -z "$PROJECT_SLUG" ]; then
        PROJECT_SLUG=$(basename "$(git -C "$(harness_root)" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || echo "unknown")
    fi
    PROJECT_SLUG="${PROJECT_SLUG:-unknown}"
}

# Resolve gstack artifact paths, reading from integration.json if available, else defaults.
# integration.json bridges carry a `{SLUG}` placeholder and a `~/.gstack` prefix — both are
# substituted here (slug from resolve_project_slug, prefix from gstack_home) so one manifest
# serves every install. A baked literal slug is a bug (tests/test-skills.sh greps for it).
# Requires: PROJECT_SLUG to be set
# Sets: GSTACK_PROJECTS, GSTACK_ANALYTICS
resolve_gstack_paths() {
    local integration_json ghome
    integration_json="$(harness_root)/.claude/integration.json"
    ghome="$(gstack_home)"
    GSTACK_PROJECTS=""
    GSTACK_ANALYTICS=""

    # Try integration.json first
    if [ -f "$integration_json" ] && command -v jq >/dev/null 2>&1; then
        GSTACK_PROJECTS=$(jq -r '.bridges.design_docs // ""' "$integration_json" 2>/dev/null | sed "s|{SLUG}|${PROJECT_SLUG:-unknown}|g; s|^~/\.gstack|$ghome|; s|^~|$HOME|")
        # design_docs is a FILE glob — consumers need the project DIRECTORY
        case "$GSTACK_PROJECTS" in *\**) GSTACK_PROJECTS=$(dirname "$GSTACK_PROJECTS") ;; esac
        GSTACK_ANALYTICS=$(jq -r '.bridges.gstack_analytics // ""' "$integration_json" 2>/dev/null | sed "s|^~/\.gstack|$ghome|; s|^~|$HOME|")
    fi

    # Fall back to defaults
    [ -z "$GSTACK_PROJECTS" ] && GSTACK_PROJECTS="$ghome/projects/${PROJECT_SLUG:-unknown}"
    [ -z "$GSTACK_ANALYTICS" ] && GSTACK_ANALYTICS="$ghome/analytics"
}

# gbrain (gstack memory) detection — ONE implementation, called from gstack_detect().
# gstack's memory worktree is `~/.gstack-brain-worktree` (env GSTACK_BRAIN_WORKTREE); the
# `gstack-artifacts-worktree` name this plugin probed through v3.9 has ZERO hits in gstack
# v1.79 source — the v3.6.0 sunset dropped the surviving side. Learnings live in ONE file,
# `<projects>/<slug>/learnings.jsonl`; the hyphen-wrapped glob probed through v3.9 was ours, never
# gstack's. Presence = CLI, OR worktree, OR brain-remote (a remote DISTINCT from the
# artifacts remote — artifacts-only never implies "gbrain gone").
# Sets: GBRAIN_WT (dir or ""), GBRAIN_LEARNINGS (glob), GBRAIN_CLI (path or ""),
#       GBRAIN_REMOTE (present|""), GSTACK_ARTIFACTS_REMOTE (present|""), GSTACK_TIMELINE (file)
gbrain_detect() {
    GBRAIN_WT=""
    local wt="${GSTACK_BRAIN_WORKTREE:-$HOME/.gstack-brain-worktree}"
    [ -d "$wt" ] && GBRAIN_WT="$wt"
    GBRAIN_LEARNINGS="${GSTACK_PROJECTS:-$(gstack_home)/projects/${PROJECT_SLUG:-unknown}}/*learnings*.jsonl"
    GSTACK_TIMELINE="${GSTACK_PROJECTS:-$(gstack_home)/projects/${PROJECT_SLUG:-unknown}}/timeline.jsonl"
    GBRAIN_CLI=$(command -v gbrain 2>/dev/null || echo "")
    GBRAIN_REMOTE=""; [ -f "$HOME/.gstack-brain-remote.txt" ] && GBRAIN_REMOTE="present"
    GSTACK_ARTIFACTS_REMOTE=""; [ -f "$HOME/.gstack-artifacts-remote.txt" ] && GSTACK_ARTIFACTS_REMOTE="present"
    [ -n "$GBRAIN_WT" ] || [ -n "$GBRAIN_CLI" ] || [ -n "$GBRAIN_REMOTE" ]
}

# --- Dirty-tree predicate (docs/SIGNALS.md freshness, ADVANCE points only) ---
# A signal stamped at HEAD says nothing about edits made since. Returns 0 when the working
# tree has tracked changes or untracked SOURCE files. Our own state dirs (`.claude/`,
# `.gstack/`) are excluded: on a project that does not gitignore them they would read as
# permanent dirt, and they are never the code being shipped.
worktree_dirty() {
    local root="${1:-.}"
    git -C "$root" status --porcelain 2>/dev/null | grep -vE '^.. (\.claude/|\.gstack/)' | grep -q .
}

# --- Advisory output (hooks) ---
#
# Claude Code reads a hook's stdout as JSON on exit 0; bare text on stdout or stderr at
# exit 0 reaches neither the model nor a parsed envelope (stderr reaches the model ONLY on
# exit 2). Every advisory hook emits through here so the channel is right by construction.
# Static per-event key table (hooks reference, "Decision control" + "Stop decision control"):
#   PreToolUse | PostToolUse | SessionStart | UserPromptSubmit
#       → hookSpecificOutput.additionalContext (model) + systemMessage (user)
#   Stop | anything else
#       → systemMessage ONLY. At Stop, `additionalContext` is "non-error feedback that
#         CONTINUES the conversation" under the stop_hook_active / 8-continuation loop
#         protections — i.e. a forced extra model turn. A hook that NAMES the next skill
#         (rule no-orchestration) must never emit it there (v3.11.0; through v3.10 every Stop
#         nudge re-fired the turn up to the platform cap). The model channel is SessionStart,
#         which also fires on resume / compact / fork.
# Invariants: empty/whitespace text ⇒ ZERO bytes (success silence); text is capped at 400
# chars with the remediation pointer kept; inside a gstack-spawned subagent
# (GSTACK_SESSION_KIND=spawned, env inherited byte-for-byte) nothing is emitted — the
# systemMessage reaches no human and the context is pure token cost; no `continue` key
# (it is the default, and an explicit one invites a later flip to false); no
# permissionDecision ever. python3/jq do the escaping; when both are absent the bare text
# is printed so a minimal container degrades to "maybe unread", never to "absent".
emit_advisory() {
    local event="${1:-}" text="${2:-}"
    [ -n "$(printf '%s' "$text" | tr -d '[:space:]')" ] || return 0
    [ "${GSTACK_SESSION_KIND:-}" = "spawned" ] && return 0
    if [ "${#text}" -gt 400 ]; then
        text="$(printf '%s' "$text" | cut -c1-360)… (run /entropy-sweep for the full list)"
    fi
    local with_context=0
    case "$event" in PreToolUse|PostToolUse|SessionStart|UserPromptSubmit) with_context=1 ;; esac
    if command -v python3 >/dev/null 2>&1; then
        EMIT_TEXT="$text" EMIT_EVENT="$event" EMIT_CTX="$with_context" python3 -c '
import json, os
t, ev, ctx = os.environ["EMIT_TEXT"], os.environ["EMIT_EVENT"], os.environ["EMIT_CTX"] == "1"
out = {"systemMessage": t}
if ctx:
    out["hookSpecificOutput"] = {"hookEventName": ev, "additionalContext": t}
print(json.dumps(out))' 2>/dev/null && return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        if [ "$with_context" = 1 ]; then
            jq -cn --arg t "$text" --arg ev "$event" \
                '{systemMessage:$t, hookSpecificOutput:{hookEventName:$ev, additionalContext:$t}}' 2>/dev/null && return 0
        else
            jq -cn --arg t "$text" '{systemMessage:$t}' 2>/dev/null && return 0
        fi
    fi
    printf '%s\n' "$text"
    return 0
}

# --- Freshness predicate (docs/SIGNALS.md) — ONE implementation for every consumer ---
#
# signal_fresh <root> <verify-latest.json|review-latest.json> [<expected-decision>] [--advance]
# Returns 0 and prints nothing when the signal exists, parses, carries a known
# schema_version, has <expected-decision> when one is given, and is FRESH:
#   commit == HEAD  (and, with --advance — the pre-ship / projection / persist points —
#                    a clean working tree per worktree_dirty), or
#   commit != HEAD but the signal's optional `wtree` equals the live working-tree content
#   fingerprint from gstack's bin/gstack-wtree (a history rewrite, or committing exactly
#   what was verified). That probe runs LAZILY — only on this path, never per turn — under
#   `timeout 2`; absent gstack ⇒ the commit path is the permanent answer.
# Otherwise prints ONE reason token — absent | nojq | malformed | schema | decision:<x> |
# stale:commit | stale:dirty | stale:wtree — and returns 1 (default-deny for automated
# consumers; humans read the token as a WARN).
signal_fresh() {
    local root="${1:-.}" base="${2:-}" want="" advance=0 a
    shift 2 2>/dev/null || true
    for a in "$@"; do case "$a" in --advance) advance=1 ;; *) want="$a" ;; esac; done
    local f="${root%/}/.claude/signals/$base"
    [ -f "$f" ] || { echo absent; return 1; }
    command -v jq >/dev/null 2>&1 || { echo nojq; return 1; }
    local parsed
    parsed=$(jq -r '[(.schema_version|tostring), (.decision // ""), (.commit // ""), (.wtree // "")] | @tsv' "$f" 2>/dev/null) \
        || { echo malformed; return 1; }
    local sv dec commit wtree
    IFS=$'\t' read -r sv dec commit wtree <<< "$parsed"
    [ "$sv" = "1" ] || { echo schema; return 1; }
    if [ -n "$want" ] && [ "$dec" != "$want" ]; then echo "decision:${dec:-none}"; return 1; fi
    local head
    head=$(git -C "$root" rev-parse HEAD 2>/dev/null || echo "")
    if [ -n "$commit" ] && [ "$commit" = "$head" ]; then
        if [ "$advance" = 1 ] && worktree_dirty "$root"; then echo stale:dirty; return 1; fi
        return 0
    fi
    if [ -n "$wtree" ]; then
        [ -n "${GSTACK_PATH:-}" ] || detect_gstack || true
        if [ -n "${GSTACK_PATH:-}" ] && [ -x "$GSTACK_PATH/bin/gstack-wtree" ]; then
            local live
            if command -v timeout >/dev/null 2>&1; then
                live=$(cd "$root" && timeout 2 "$GSTACK_PATH/bin/gstack-wtree" 2>/dev/null || echo "")
            else
                live=$(cd "$root" && "$GSTACK_PATH/bin/gstack-wtree" 2>/dev/null || echo "")
            fi
            # A matching fingerprint covers untracked source too, so no dirty clause applies.
            [ -n "$live" ] && [ "$live" = "$wtree" ] && return 0
            echo stale:wtree; return 1
        fi
    fi
    echo stale:commit
    return 1
}

# --- History-log writer (skills) ---
#
# One tested append for `.claude/metrics/verify.jsonl` / `reviews.jsonl` (the Gate API's
# history logs), replacing the prose "append the record" instructions. Accountable-writer
# still holds: the deriving skill calls this from its OWN Bash with the record it derived.
# The argument must parse as JSON — a corrupt line silently truncates every downstream
# `tail`-based reader (the 3-RED termination trip, velocity, findings routing), so refusal
# is LOUD: non-zero exit and a message on stderr. Same flock discipline as session-metrics.
# Usage: append_history_record <metrics_dir> <basename.jsonl> <json-string>
append_history_record() {
    local dir="${1:-}" base="${2:-}" json="${3:-}"
    if [ -z "$dir" ] || [ -z "$base" ] || [ -z "$json" ]; then
        echo "append_history_record: dir, basename and json are all required" >&2
        return 1
    fi
    case "$dir" in
        "/"|"/.claude"|/.claude/*)
            echo "append_history_record: refusing to write to root path '$dir'" >&2
            return 1
            ;;
    esac
    if [ -n "${HOME:-}" ] && [ -d "${HOME}" ]; then
        local home_canon
        home_canon=$(_canonical_dir "$HOME")
        case "$dir" in
            "$home_canon/.claude"|"$home_canon/.claude/"*|"$HOME/.claude"|"$HOME/.claude/"*)
                echo "append_history_record: refusing to write to HOME config path '$dir'" >&2
                return 1
                ;;
        esac
    fi
    local ok=1
    if command -v python3 >/dev/null 2>&1; then
        printf '%s' "$json" | python3 -c 'import json,sys; json.loads(sys.stdin.read())' 2>/dev/null && ok=0
    elif command -v jq >/dev/null 2>&1; then
        printf '%s' "$json" | jq -e . >/dev/null 2>&1 && ok=0
    else
        echo "append_history_record: neither python3 nor jq available to validate JSON" >&2
        return 1
    fi
    if [ "$ok" -ne 0 ]; then
        echo "append_history_record: refusing to append — argument is not valid JSON" >&2
        return 1
    fi
    mkdir -p "$dir" 2>/dev/null || { echo "append_history_record: cannot create $dir" >&2; return 1; }
    [ -w "$dir" ] || { echo "append_history_record: directory is not writable: $dir" >&2; return 1; }
    local file="${dir%/}/$base" line
    if [ -e "$file" ] && [ ! -w "$file" ]; then
        echo "append_history_record: file is not writable: $file" >&2
        return 1
    fi
    line=$(printf '%s' "$json" | tr -d '\n')
    if command -v flock >/dev/null 2>&1; then
        ( flock -w 2 200 && printf '%s\n' "$line" >> "$file" ) 200>"$file.lock" 2>/dev/null \
            || printf '%s\n' "$line" >> "$file" 2>/dev/null || { echo "append_history_record: write to $file failed" >&2; return 1; }
    else
        printf '%s\n' "$line" >> "$file" 2>/dev/null || { echo "append_history_record: write to $file failed" >&2; return 1; }
    fi
    return 0
}

# --- Layer resolution ---

# Canonical layer order
LAYER_ORDER=(types config repo service runtime ui)

layer_name_to_index() {
    case "$1" in
        types)   echo 0 ;;
        config)  echo 1 ;;
        repo)    echo 2 ;;
        service) echo 3 ;;
        runtime) echo 4 ;;
        ui)      echo 5 ;;
        *)       echo -1 ;;
    esac
}

index_to_layer_name() {
    case "$1" in
        0) echo "types" ;;
        1) echo "config" ;;
        2) echo "repo" ;;
        3) echo "service" ;;
        4) echo "runtime" ;;
        5) echo "ui" ;;
        *) echo "unknown" ;;
    esac
}

# Resolve layer name from file path using harness.json layer_dirs
_resolve_layer_from_harness() {
    local path="$1"
    if [ -z "${HARNESS_LAYER_DIRS:-}" ]; then
        echo ""
        return
    fi
    if command -v jq >/dev/null 2>&1; then
        local layer_name
        for layer_name in types config repo service runtime ui; do
            local dirs
            dirs=$(echo "$HARNESS_LAYER_DIRS" | jq -r ".[\"$layer_name\"] // empty | if type == \"array\" then .[] else . end" 2>/dev/null || true)
            if [ -n "$dirs" ]; then
                while IFS= read -r pattern; do
                    local clean="${pattern//\*/}"
                    clean="${clean%/}"
                    clean="${clean#/}"
                    clean="${clean## }"
                    clean="${clean%% }"
                    if [ -n "$clean" ] && { [[ "$path" == *"/$clean/"* ]] || [[ "$path" == "$clean/"* ]]; }; then
                        echo "$layer_name"
                        return
                    fi
                done <<< "$dirs"
            fi
        done
        echo ""
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c "
import json, sys
layer_dirs = json.loads(sys.argv[1])
layer_order = ['types','config','repo','service','runtime','ui']
path = sys.argv[2]
for layer_name in layer_order:
    if layer_name in layer_dirs:
        dirs = layer_dirs[layer_name]
        if isinstance(dirs, str):
            dirs = [dirs]
        for pattern in dirs:
            clean = pattern.strip('*/ ')
            if clean and ('/' + clean + '/' in path or path.startswith(clean + '/')):
                print(layer_name)
                sys.exit(0)
print('')
" "$HARNESS_LAYER_DIRS" "$path" 2>/dev/null || echo ""
    else
        echo ""
    fi
}

# Fallback layer detection from path patterns
_resolve_layer_fallback() {
    local path="$1"
    case "$path" in
        */types/*|*/models/*|*/interfaces/*)       echo "types" ;;
        */config/*|*/configuration/*)              echo "config" ;;
        */repo/*|*/repository/*|*/dal/*)           echo "repo" ;;
        */service/*|*/services/*)                  echo "service" ;;
        */runtime/*|*/server/*|*/api/*)            echo "runtime" ;;
        */ui/*|*/components/*|*/pages/*|*/views/*)  echo "ui" ;;
        *)                                         echo "" ;;
    esac
}

# Resolve layer name for a file path (harness.json first, then fallback)
# Returns: layer name string or empty
resolve_layer() {
    local path="$1"
    local result
    result=$(_resolve_layer_from_harness "$path" || echo "")
    if [ -n "$result" ]; then
        echo "$result"
        return
    fi
    _resolve_layer_fallback "$path"
}

# Resolve layer index for a file path (0-5, or -1 if unknown)
resolve_layer_index() {
    local name
    name=$(resolve_layer "$1")
    if [ -n "$name" ]; then
        layer_name_to_index "$name"
    else
        echo "-1"
    fi
}
