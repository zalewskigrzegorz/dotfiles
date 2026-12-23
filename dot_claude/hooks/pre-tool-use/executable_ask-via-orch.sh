#!/usr/bin/env bash
# PreToolUse AskUserQuestion: when Greg is not at the Mac (bin/greg-where), an orchestrator's
# worker asks its ORCH by mail instead of a popup in its own window, and the ORCH asks in text
# fit for the phone. ORCH voice never gets a popup, wherever Greg is: nobody watches its window. So does a review window that bin/review-watch wakes, in the crew or not. Other panes pass untouched.
set -u
[ -n "${TUIOS_PANE_ID:-}" ] || exit 0
cat >/dev/null
st="${ORCH_STATE:-$HOME/.local/state/g-orch}"
me="$TUIOS_PANE_ID"
deny() { jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'; exit 0; }

g=$(orch-group --pane "$me" 2>/dev/null)
role=orch
if [ -z "$g" ]; then
  role=worker
  f=$(grep -l "^$me"$'\t' "$st"/*/crew.tsv 2>/dev/null | head -1)
  if [ -n "$f" ]; then g=$(basename "$(dirname "$f")")
  else g=$(jq -r --arg w "$me" 'first(.prs[]? | select(.window == $w) | .group) // empty' "${REVIEW_WATCH_DIR:-$HOME/.local/state/review-watch}/state.json" 2>/dev/null); fi
  [ -n "$g" ] || exit 0
fi
[ "$g:$role" != voice:orch ] || deny "ORCH voice never opens a popup: pytanie na listę. For a case: voice-inbox reply <n> --type pytanie --say '…'. Outside a case: voice-inbox add --type pytanie --project <g> --title '…' --say '…'. Then end the turn, the answer wakes you."
where=$(greg-where 2>/dev/null) || exit 0
state=$(jq -r '.state // empty' <<<"$where" 2>/dev/null)
[ -n "$state" ] && [ "$state" != mac-active ] || exit 0
why=$(jq -r '.why // ""' <<<"$where")

if [ "$role" = orch ]; then
  case "$state" in
    bebok|office) fmt="Greg reads on a big screen: at most 9 lines, one topic per message: context (a path is fine), '❓ (N) <question>', options on one line each as '1 <option> (poleca)', '2 …', answered with a digit. No decisions log, no status of other workers in that message." ;;
    *) fmt="Greg is on the phone (Collie): at most 6 lines, one topic per message. One line of context (which worker, what), '❓ (N) <question>', options '1 <≤5 words> (poleca)', '2 …', '3 …', then 'odpisz cyfrą'. Nothing else in that message: no decisions log, no status of other workers. No paths, code, tables. Several questions = several messages, one at a time." ;;
  esac
  deny "Greg is not at the Mac ($state: $why), a popup does not reach him. Ask in plain text in your reply and end the turn. $fmt"
fi

ow=$(orch-group --window "$g"); os=$(orch-group --home "$g" | cut -f1)
[ -n "$ow" ] && [ -n "$os" ] || exit 0
slug=$(tuios get-window "$me" --json 2>/dev/null | jq -r '.display_name // empty'); slug="${slug:-worker}"
pre=""; [ "${TUIOS_SESSION:-}" = "$os" ] || pre="env -u TUIOS_PANE_ID "
deny "Greg is not at the Mac ($state), a popup in this window does not reach him. Ask your orchestrator by mail instead:
1. ${pre}tuios send-agent-message -s $os -w $ow --subject '$slug: ask' '<question in one sentence> | 1 <option> (recommended) | 2 <option> | 3 <option> | context: <one line>'
2. tuios wait-for agent-message -w $me --timeout 540000   (repeat until the answer comes; it is mail from your lead)
Meanwhile do what does not depend on the answer."
