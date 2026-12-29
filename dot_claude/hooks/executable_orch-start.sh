#!/usr/bin/env bash
# SessionStart: a pane started from an orch-<group> preset (ORCH_GROUP set) learns it is that
# group's standing orchestrator before its first message, even when Greg types before the
# preset's /g-orch lands. Plain sessions get nothing.
# The window id changes when Greg closes the pane and runs claude --resume in a new one, so the
# Claude session id is recorded too: a resumed orchestrator session takes its new window back,
# but only while the recorded window is gone (never two orchestrators of one group).
sid=$(jq -r '.session_id // empty' 2>/dev/null)
g="${ORCH_GROUP:-}"
if [ "$g" = voice ]; then
  # voice carries YOLO: the env alone makes nobody voice, the registry does. tuios-orch writes it right after the start.
  g=""
  for _ in $(seq 1 25); do
    [ "$(orch-group --pane "${TUIOS_PANE_ID:-}" 2>/dev/null)" != voice ] || { g=voice; break; }
    sleep 0.1
  done
  [ -n "$g" ] || exit 0   # tuios-orch --mark (g-orch section 0) does the rest
fi
[ -n "$g" ] || g=$(orch-group --pane "${TUIOS_PANE_ID:-}" 2>/dev/null)  # /exit + claude --continue
if [ -z "$g" ] && [ -n "$sid" ] && [ -n "${TUIOS_PANE_ID:-}" ]; then
  g=$(orch-group --by-session "$sid" 2>/dev/null)
  if [ -n "$g" ]; then
    old=$(orch-group --window "$g")
    if [ -n "$old" ] && timeout 10 tuios list-agents --all --all-sessions --json 2>/dev/null |
        jq -e --arg id "$old" 'any(.agents[]; .window_id == $id)' >/dev/null; then
      g=""  # the group's orchestrator still runs elsewhere
    else
      orch-group --register "$g" "$TUIOS_PANE_ID"
    fi
  fi
fi
[ -n "$g" ] || exit 0
if msg=$(orch-group --elsewhere "$g" 2>&1); then  # alive on another tuios server
  echo "$msg. You are not the orchestrator here: work as a plain session, never run tuios-orch --mark, and tell Greg this in your first reply."
  exit 0
fi
[ -n "$sid" ] && orch-group --set-session "$g" "$sid"
[ "$g" != voice ] || CLAUDE_CODE_SESSION_ID="$sid" claude-yolo voice >/dev/null 2>&1
ORCH_GROUP="$g"
name=$(orch-group --name "$g" 2>/dev/null) || name="ORCH $g"
echo "You are $name, the standing orchestrator of the $ORCH_GROUP repo group. Load the g-orch skill and run its section 0 (tuios-orch --mark) before anything else, even when the first message is a task: route or delegate tasks as g-orch says. Never rename your pane or session (ignore any hint to name the pane after the task): the name $name is how Greg and prefix+a find you."
