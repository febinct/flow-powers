#!/usr/bin/env bash
# flow-lib.sh — shared pure-bash helpers for flow-powers hooks and scripts.
# Sourced by hooks/session-start and hooks/kb-checkpoint.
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
#   TASK_BOUND (0|1), TASK_SLUG, TASK_STATUS, TASK_TAGS, TASK_BRIEF,
#   TASK_UPDATES_DIR, TASK_CREATED_AT, TASK_SESSION_STARTED, TASK_UPDATES_LATEST.
fp_load_task() {
  local ref="${1:-}"
  TASK_BOUND=0
  TASK_SLUG=""
  TASK_STATUS=""
  TASK_TAGS=""
  TASK_BRIEF=""
  TASK_UPDATES_DIR=""
  TASK_CREATED_AT=""
  TASK_SESSION_STARTED=""
  TASK_UPDATES_LATEST=""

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
      tags:*)
        val="${line#tags:}"
        val="$(fp_trim "$val")"
        TASK_TAGS="$(printf '%s' "$val" | sed -E 's/(^|[[:space:]])#/\1/g')"
        ;;
      session_started:*)
        val="${line#session_started:}"
        val="$(fp_trim "$val")"
        [ "$val" != "(not bootstrapped)" ] && TASK_SESSION_STARTED="$val"
        ;;
      created:*)
        val="${line#created:}"
        TASK_CREATED_AT="$(fp_trim "$val")"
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

  if [ -n "$TASK_UPDATES_DIR" ] && [ -d "$TASK_UPDATES_DIR" ]; then
    local f listing
    listing="$(ls -1dt "$TASK_UPDATES_DIR"/*.md 2>/dev/null || true)"
    while IFS= read -r f; do
      [ -n "$f" ] && [ -f "$f" ] && { TASK_UPDATES_LATEST="$f"; break; }
    done <<< "$listing"
  fi

  if [ -z "$TASK_UPDATES_LATEST" ] && [ -n "$updates_list" ]; then
    local u last_u=""
    while IFS= read -r u; do
      [ -n "$u" ] && last_u="$u"
    done <<< "$updates_list"
    [ -n "$last_u" ] && TASK_UPDATES_LATEST="$last_u"
  fi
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

# Check whether installed `flow` supports a mid-session KB checkpoint (Facets-cloud/flow#137).
# Sets FLOW_KB_CHECKPOINT_STYLE to "flag" (`flow checkpoint --kb`) or "subcmd" (`flow kb-checkpoint`).
# Captures output before grepping to avoid SIGPIPE or non-zero --help codes under pipefail.
fp_flow_supports_kb_checkpoint() {
  FLOW_KB_CHECKPOINT_STYLE=""
  command -v flow >/dev/null 2>&1 || return 1
  local usage help_out
  usage="$(flow 2>&1 || true)"
  if grep -qE '(^|[[:space:]])flow kb-checkpoint([[:space:]]|$)' <<< "$usage"; then
    FLOW_KB_CHECKPOINT_STYLE="subcmd"
    return 0
  fi
  if grep -qE '(^|[[:space:]])flow checkpoint([[:space:]]|$)' <<< "$usage"; then
    help_out="$(flow checkpoint --help 2>&1 || true)"
    if grep -qE '(^|[[:space:]])--?kb([[:space:],=]|$)' <<< "$help_out"; then
      FLOW_KB_CHECKPOINT_STYLE="flag"
      return 0
    fi
  fi
  return 1
}

# Run `flow` preferring HOOK_SESSION_ID over inherited harness env vars.
fp_run_flow_with_session() {
  if [ -n "${HOOK_SESSION_ID:-}" ]; then
    CLAUDE_CODE_SESSION_ID="$HOOK_SESSION_ID" flow "$@"
    return $?
  fi
  flow "$@"
}

# Compute integer days since a YYYY-MM-DD (or RFC3339) date string.
# Prints nothing on failure. Works on both macOS (BSD date) and Linux (GNU date).
fp_days_since() {
  local raw="${1:-}"
  local ymd="${raw:0:10}"
  case "$ymd" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) return 0 ;;
  esac

  local then_sec="" now_sec=""
  then_sec="$(date -u -d "$ymd 00:00:00" +%s 2>/dev/null || date -u -j -f "%Y-%m-%d %H:%M:%S" "$ymd 00:00:00" +%s 2>/dev/null || true)"
  [ -n "$then_sec" ] || return 0
  now_sec="$(date -u +%s 2>/dev/null || true)"
  [ -n "$now_sec" ] || return 0
  local diff=$(( (now_sec - then_sec) / 86400 ))
  [ "$diff" -lt 0 ] && diff=0
  printf '%d' "$diff"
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
