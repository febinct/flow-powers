#!/usr/bin/env bash
# flow-lib.sh — shared pure-bash helpers for flow-powers hooks.
# Sourced by hooks/session-start and hooks/pre-compact.
# Zero external dependencies (no jq, python, or git binary required).

# Read Claude Code / harness hook stdin JSON once (non-blocking if stdin is a TTY).
# Populates: HOOK_RAW_STDIN, HOOK_SESSION_ID, HOOK_SOURCE, HOOK_TRIGGER.
fp_read_hook_stdin() {
  HOOK_RAW_STDIN=""
  HOOK_SESSION_ID=""
  HOOK_SOURCE="${FLOW_POWERS_HOOK_SOURCE:-}"
  HOOK_TRIGGER="${FLOW_POWERS_HOOK_TRIGGER:-}"

  if [ ! -t 0 ]; then
    HOOK_RAW_STDIN="$(cat 2>/dev/null || true)"
  fi

  if [ -n "$HOOK_RAW_STDIN" ]; then
    local val
    val="$(fp_json_str "session_id" "$HOOK_RAW_STDIN")"
    [ -n "$val" ] && HOOK_SESSION_ID="$val"
    val="$(fp_json_str "source" "$HOOK_RAW_STDIN")"
    [ -n "$val" ] && HOOK_SOURCE="$val"
    val="$(fp_json_str "trigger" "$HOOK_RAW_STDIN")"
    [ -n "$val" ] && HOOK_TRIGGER="$val"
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
#   TASK_BOUND (0|1), TASK_SLUG, TASK_STATUS, TASK_BRIEF, TASK_UPDATES_DIR,
#   TASK_UPDATES_LATEST, TASK_CHECKPOINT_LATEST.
fp_load_task() {
  local ref="${1:-}"
  TASK_BOUND=0
  TASK_SLUG=""
  TASK_STATUS=""
  TASK_BRIEF=""
  TASK_UPDATES_DIR=""
  TASK_UPDATES_LATEST=""
  TASK_CHECKPOINT_LATEST=""

  command -v flow >/dev/null 2>&1 || return 0

  local out=""
  out="$(fp_run_flow_show_task "$ref")" || return 0
  [ -n "$out" ] || return 0

  local in_updates=0 line val updates_list=""
  while IFS= read -r line; do
    if [ "$in_updates" -eq 1 ]; then
      case "$line" in
        "  - "*)
          val="${line#  - }"
          updates_list+="$val"$'\n'
          continue
          ;;
        *)
          in_updates=0
          ;;
      esac
    fi

    case "$line" in
      slug:*)
        val="${line#slug:}"
        val="$(fp_trim "$val")"
        val="${val%%  (archived)}"
        TASK_SLUG="$val"
        ;;
      status:*)
        val="${line#status:}"
        TASK_STATUS="$(fp_trim "$val")"
        ;;
      brief:*)
        val="${line#brief:}"
        TASK_BRIEF="$(fp_trim "$val")"
        if [ -n "$TASK_BRIEF" ]; then
          TASK_UPDATES_DIR="$(dirname "$TASK_BRIEF")/updates"
        fi
        ;;
      "updates:"*)
        val="${line#updates:}"
        val="$(fp_trim "$val")"
        if [ -z "$val" ]; then
          in_updates=1
        fi
        ;;
    esac
  done <<< "$out"

  [ -n "$TASK_SLUG" ] || return 0
  TASK_BOUND=1

  # Locate latest checkpoint and latest update note.
  # Prefer real files in TASK_UPDATES_DIR (sorted newest-first by mtime).
  if [ -n "$TASK_UPDATES_DIR" ] && [ -d "$TASK_UPDATES_DIR" ]; then
    local f listing
    listing="$(ls -1dt "$TASK_UPDATES_DIR"/*checkpoint*.md 2>/dev/null || true)"
    while IFS= read -r f; do
      [ -n "$f" ] && [ -f "$f" ] && { TASK_CHECKPOINT_LATEST="$f"; break; }
    done <<< "$listing"
    listing="$(ls -1dt "$TASK_UPDATES_DIR"/*.md 2>/dev/null || true)"
    while IFS= read -r f; do
      [ -n "$f" ] && [ -f "$f" ] && { TASK_UPDATES_LATEST="$f"; break; }
    done <<< "$listing"
  fi

  # Fallback to the updates list emitted by `flow show task`
  if [ -z "$TASK_UPDATES_LATEST" ] && [ -n "$updates_list" ]; then
    local u last_u="" last_ckpt=""
    while IFS= read -r u; do
      [ -n "$u" ] || continue
      last_u="$u"
      case "$u" in
        *checkpoint*.md) last_ckpt="$u" ;;
      esac
    done <<< "$updates_list"
    [ -n "$last_u" ] && TASK_UPDATES_LATEST="$last_u"
    [ -z "$TASK_CHECKPOINT_LATEST" ] && [ -n "$last_ckpt" ] && TASK_CHECKPOINT_LATEST="$last_ckpt"
  fi
}

# Trim leading and trailing horizontal whitespace.
fp_trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# Check whether installed `flow` supports `flow checkpoint` (Facets-cloud/flow#72 / PR #73).
# Captures output before grepping to avoid SIGPIPE under pipefail.
fp_flow_supports_checkpoint() {
  command -v flow >/dev/null 2>&1 || return 1
  local usage
  usage="$(flow 2>&1 || true)"
  grep -qE '(^|[[:space:]])flow checkpoint([[:space:]]|$)' <<< "$usage"
}

# Run `flow` preferring HOOK_SESSION_ID over inherited harness env vars.
fp_run_flow_with_session() {
  if [ -n "${HOOK_SESSION_ID:-}" ]; then
    CLAUDE_CODE_SESSION_ID="$HOOK_SESSION_ID" flow "$@"
    return $?
  fi
  flow "$@"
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
# Usage: fp_emit_context <SessionStart|PreCompact> <message>
fp_emit_context() {
  local event="$1" msg="$2"
  local esc
  esc="$(fp_json_escape "$msg")"

  if [ -n "${CURSOR_PLUGIN_ROOT:-}" ]; then
    printf '{\n  "additional_context": "%s"\n}\n' "$esc"
  elif [ -n "${CLAUDECODE:-}" ] && [ -z "${COPILOT_CLI:-}" ]; then
    if [ "$event" = "PreCompact" ]; then
      # Claude Code's PreCompact schema rejects hookSpecificOutput; top-level
      # continue + systemMessage is the valid PreCompact response shape.
      printf '{\n  "continue": true,\n  "systemMessage": "%s"\n}\n' "$esc"
    else
      printf '{\n  "hookSpecificOutput": {\n    "hookEventName": "%s",\n    "additionalContext": "%s"\n  }\n}\n' "$event" "$esc"
    fi
  else
    printf '{\n  "additionalContext": "%s"\n}\n' "$esc"
  fi
}
