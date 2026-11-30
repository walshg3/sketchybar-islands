#!/bin/zsh -f
# Agent activity hook for the SketchyBar agents item (items/widgets/agents.lua).
#
#   agent_status.sh <claude|codex> [event-or-state]   < hook JSON on stdin
#   agent_status.sh --focus <bundle-id> [project]     (used by the bar on click)
#
# Called by Claude Code (~/.claude/settings.json) and Codex (~/.codex/hooks.json)
# hooks. Reads session_id / cwd / hook_event_name from the hook JSON, maps the
# event to working | waiting | done | end, detects the host app from
# $__CFBundleIdentifier and fires:
#
#   sketchybar --trigger agent_status AGENT= STATE= SESSION= HOST= PROJECT= SEQ=
#
# Hard rules (a broken hook breaks agent sessions): never write to stdout,
# always exit 0, return in milliseconds, do nothing when sketchybar is down.
# The trigger runs detached, so SEQ (sub-second epoch) lets the bar drop
# events that arrive out of order.

exec 1>/dev/null 2>/dev/null
trap 'exit 0' INT TERM HUP PIPE
zmodload zsh/datetime 2>/dev/null

SKETCHYBAR=/opt/homebrew/bin/sketchybar
AEROSPACE=/opt/homebrew/bin/aerospace

if [[ "$1" == "--focus" ]]; then
  # Focus a window of the host app, preferring one whose title mentions the
  # project; fall back to activating the app.
  bundle="$2" project="$3" target=""
  [[ -n "$bundle" ]] || exit 0
  if [[ -x "$AEROSPACE" ]]; then
    windows=$("$AEROSPACE" list-windows --all --format '%{window-id}|%{app-bundle-id}|%{window-title}' </dev/null)
    for line in ${(f)windows}; do
      id=${line%%|*} rest=${line#*|}
      [[ "${rest%%|*}" == "$bundle" ]] || continue
      [[ -z "$target" ]] && target=$id
      if [[ -n "$project" && "${rest#*|}" == *"$project"* ]]; then
        target=$id
        break
      fi
    done
  fi
  if [[ -n "$target" ]]; then
    "$AEROSPACE" focus --window-id "$target" </dev/null || /usr/bin/open -b "$bundle"
  else
    /usr/bin/open -b "$bundle"
  fi
  exit 0
fi

agent="${1:-agent}"
arg="$2"

# Always drain stdin so the caller never sees EPIPE.
input=$(/bin/cat)

[[ -x "$SKETCHYBAR" ]] || exit 0
/usr/bin/pgrep -qx sketchybar || exit 0

jq=/usr/bin/jq
[[ -x "$jq" ]] || jq=/opt/homebrew/bin/jq
[[ -x "$jq" ]] || exit 0

fields=$(print -r -- "$input" | "$jq" -r '[
  (.session_id // .thread_id // ""),
  (.cwd // ""),
  (.hook_event_name // ""),
  (.notification_type // ""),
  (.tool_name // "")
] | map(tostring | gsub("[\n\u001f]"; " ")) | join("\u001f")')
IFS=$'\x1f' read -r session cwd event ntype tool <<<"$fields"

[[ -n "$arg" ]] && event_or_state="$arg" || event_or_state="$event"

state=""
case "$event_or_state" in
  working|waiting|done|end) state="$event_or_state" ;;
  UserPromptSubmit|PostToolUse|PostToolUseFailure|ElicitationResult) state=working ;;
  PreToolUse)
    case "$tool" in
      AskUserQuestion|ExitPlanMode|request_user_input) state=waiting ;;
      *) state=working ;;
    esac
    ;;
  PermissionRequest|Elicitation) state=waiting ;;
  Notification)
    case "$ntype" in
      permission_prompt|elicitation_dialog) state=waiting ;;
      idle_prompt) state=done ;;
    esac
    ;;
  Stop|StopFailure|Interrupt) state=done ;;
  SessionEnd) state=end ;;
esac
[[ -n "$state" && -n "$session" ]] || exit 0

host="${__CFBundleIdentifier:-}"
if [[ -z "$host" ]]; then
  case "${TERM_PROGRAM:-}" in
    ghostty) host=com.mitchellh.ghostty ;;
    Apple_Terminal) host=com.apple.Terminal ;;
    iTerm.app) host=com.googlecode.iterm2 ;;
    vscode) host=com.microsoft.VSCode ;;
  esac
fi

"$SKETCHYBAR" --trigger agent_status \
  "AGENT=$agent" \
  "STATE=$state" \
  "SESSION=$session" \
  "HOST=$host" \
  "PROJECT=${cwd:t}" \
  "SEQ=${EPOCHREALTIME:-0}" </dev/null >/dev/null 2>&1 &!

exit 0
