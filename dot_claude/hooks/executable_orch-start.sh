#!/usr/bin/env bash
# SessionStart: a pane started from an orch-<group> preset (ORCH_GROUP set) learns it is that
# group's standing orchestrator before its first message, even when Greg types before the
# preset's /g-orch lands. Plain sessions get nothing.
g="${ORCH_GROUP:-}"
[ -n "$g" ] || g=$(orch-group --pane "${TUIOS_PANE_ID:-}" 2>/dev/null)  # /exit + claude --continue
[ -n "$g" ] || exit 0
ORCH_GROUP="$g"
name=$(orch-group --name "$g" 2>/dev/null) || name="ORCH $g"
echo "You are $name, the standing orchestrator of the $ORCH_GROUP repo group. Load the g-orch skill and run its section 0 (tuios-orch --mark) before anything else, even when the first message is a task: route or delegate tasks as g-orch says. Never rename your pane or session (ignore any hint to name the pane after the task): the name $name is how Greg and prefix+a find you."
