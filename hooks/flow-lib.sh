#!/usr/bin/env bash
# flow-lib.sh — shared pure-bash helpers for flow-powers hooks.
# Sourced by hooks/session-start.
# Zero external dependencies (no jq, python, or git binary required).

# Read Claude Code / harness hook stdin JSON once (non-blocking if stdin is a TTY).
# Populates: HOOK_RAW_STDIN, HOOK_SESSION_ID, HOOK_SOURCE.
fp_read_hook_stdin() {
  HOOK_RAW_STDIN=""
  HOOK_SESSION_ID=""
  HOOK_SOURCE="${FLOW_POWERS_HOOK_SOURCE:-}"

  if [ ! -t 0 ]; then
    HOOK_RAW_STDIN="$(cat 2>/dev/null || true)"
  fi

  if [ -n "$HOOK_RAW_STDIN" ]; then
    local val
    val="$(fp_json_str "session_id" "$HOOK_RAW_STDIN")"
    [ -n "$val" ] && HOOK_SESSION_ID="$val"
    val="$(fp_json_str "source" "$HOOK_RAW_STDIN")"
    [ -n "$val" ] && HOOK_SOURCE="$val"
  fi
}

# Extract a simple top-level JSON string value by key using POSIX awk.
# Usage: fp_json_str <key> <json-string>
fp_json_str() {
  local key="$1" raw="$2"
  { printf '%s' "$raw" | tr '\r\n' '  '; printf '\n'; } | awk -v k="$key" '
    {
      pat = "\"" k "\"[[:space:]]*:[[:space:]]*\"([^\"]*)\""
      if (match($0, pat)) {
        s = substr($0, RSTART, RLENGTH)
        sub("^\"[^\"]*\"[[:space:]]*:[[:space:]]*\"", "", s)
        sub("\"$", "", s)
        print s
        exit
      }
    }
  ' 2>/dev/null || true
}

# Run `flow show task [<ref>]`, preferring the hook stdin session_id over any
# inherited environment variable (mirrors flow's own hook.go precedence).
fp_run_flow_show_task() {
  local ref="${1:-}"
  if [ -n "$ref" ]; then
    flow show task "$ref" 2>/dev/null
    return $?
  fi
  if [ -n "${HOOK_SESSION_ID:-}" ]; then
    CLAUDE_CODE_SESSION_ID="$HOOK_SESSION_ID" flow show task 2>/dev/null
    return $?
  fi
  flow show task 2>/dev/null
}

# Parse `flow show task [<ref>]` output into TASK_* globals.
# Populates:
#   TASK_BOUND (0|1), TASK_SLUG, TASK_WORK_DIR, TASK_TAGS, TASK_BRIEF, TASK_UPDATES_DIR.
fp_load_task() {
  local ref="${1:-}"
  TASK_BOUND=0
  TASK_SLUG=""
  TASK_WORK_DIR=""
  TASK_TAGS=""
  TASK_BRIEF=""
  TASK_UPDATES_DIR=""

  command -v flow >/dev/null 2>&1 || return 0

  local out=""
  out="$(fp_run_flow_show_task "$ref")" || return 0
  [ -n "$out" ] || return 0

  local line val
  while IFS= read -r line; do
    case "$line" in
      slug:*)
        val="${line#slug:}"
        val="$(fp_trim "$val")"
        val="${val%%  (archived)}"
        TASK_SLUG="$val"
        ;;
      work_dir:*)
        val="${line#work_dir:}"
        val="$(fp_trim "$val")"
        # Strip optional workdir registry annotation: "  [known: ..., origin: ...]"
        val="${val%%  \[*}"
        TASK_WORK_DIR="$val"
        ;;
      tags:*)
        val="${line#tags:}"
        val="$(fp_trim "$val")"
        # Strip leading '#' from each tag token
        TASK_TAGS="$(printf '%s' "$val" | sed -E 's/(^|[[:space:]])#/\1/g')"
        ;;
      brief:*)
        val="${line#brief:}"
        TASK_BRIEF="$(fp_trim "$val")"
        if [ -n "$TASK_BRIEF" ]; then
          TASK_UPDATES_DIR="$(dirname "$TASK_BRIEF")/updates"
        fi
        ;;
    esac
  done <<< "$out"

  [ -n "$TASK_SLUG" ] || return 0
  TASK_BOUND=1
}

# Trim leading and trailing horizontal whitespace.
fp_trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# Return 0 if TASK_TAGS contains the given tag (case-insensitive, glob-safe).
fp_has_tag() {
  local want lower_tags
  want="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  lower_tags="$(printf '%s' "${TASK_TAGS:-}" | tr '[:upper:]' '[:lower:]')"
  case " $lower_tags " in
    *" $want "*) return 0 ;;
  esac
  return 1
}

# Return 0 if <dir> is inside a git repository (checks .git dir or worktree file
# walking up parent directories — no `git` binary needed).
fp_is_git_repo() {
  local d="$1"
  [ -n "$d" ] && [ -d "$d" ] || return 1
  d="$(cd "$d" 2>/dev/null && pwd)" || return 1
  while :; do
    if [ -e "$d/.git" ]; then
      return 0
    fi
    [ "$d" = "/" ] && return 1
    d="$(dirname "$d")"
  done
}

# Detect task mode: sets TASK_MODE (build|research|ask|unbound) and TASK_MODE_REASON.
# Precedence:
#   1. Explicit task tag: mode:research / mode:ops -> research; mode:build -> build
#   2. Task work_dir: git repo -> build; existing non-git dir -> research
#   3. Missing/non-existent work_dir and no mode tag -> ask
fp_detect_mode() {
  TASK_MODE="unbound"
  TASK_MODE_REASON="unbound"
  [ "${TASK_BOUND:-0}" -eq 1 ] || return 0

  if fp_has_tag "mode:research" || fp_has_tag "mode:ops"; then
    TASK_MODE="research"
    TASK_MODE_REASON="tag"
    return 0
  fi
  if fp_has_tag "mode:build"; then
    TASK_MODE="build"
    TASK_MODE_REASON="tag"
    return 0
  fi

  if [ -n "${TASK_WORK_DIR:-}" ] && [ -d "$TASK_WORK_DIR" ]; then
    if fp_is_git_repo "$TASK_WORK_DIR"; then
      TASK_MODE="build"
      TASK_MODE_REASON="git-repo"
    else
      TASK_MODE="research"
      TASK_MODE_REASON="non-git-workdir"
    fi
    return 0
  fi

  TASK_MODE="ask"
  TASK_MODE_REASON="ambiguous-workdir"
}

# JSON-escape backslash, double-quote, newline, carriage-return, tab.
fp_json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\n'/\\n}"
  printf '%s' "$s"
}

# Emit JSON in the shape the host platform actually consumes.
fp_emit_context() {
  local event="$1" msg="$2"
  local esc
  esc="$(fp_json_escape "$msg")"

  if [ -n "${CURSOR_PLUGIN_ROOT:-}" ]; then
    printf '{\n  "additional_context": "%s"\n}\n' "$esc"
  elif [ -n "${CLAUDECODE:-}" ] && [ -z "${COPILOT_CLI:-}" ]; then
    printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "%s",\n    "additionalContext": "%s"\n  }\n}\n' "$event" "$esc"
  else
    printf '{\n  "additionalContext": "%s"\n}\n' "$esc"
  fi
}
