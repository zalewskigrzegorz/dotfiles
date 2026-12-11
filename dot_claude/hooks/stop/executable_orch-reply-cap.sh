#!/usr/bin/env bash
# Stop: length meter for an orchestrator's last reply to Greg (agent-skills/g-orch, "Where Greg is").
# Log only, never blocks (2026-12-10 retro: 70 of 135 ORCH replies had more than 4 lines). Panes outside
# every crew and Greg at the Mac pass untouched. A reply that quotes a draft (a line starting with '>') is
# logged but never counted as over the cap.
# Log: ${ORCH_STATE:-~/.local/state/g-orch}/reply-cap.log, tab separated: ts, state, lines, cap, over, pane.
set -u
[ -n "${TUIOS_PANE_ID:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
in=$(cat)
tp=$(jq -r '.transcript_path // empty' <<<"$in" 2>/dev/null)
[ -n "$tp" ] && [ -r "$tp" ] || exit 0
[ -n "$(orch-group --pane "$TUIOS_PANE_ID" 2>/dev/null)" ] || exit 0
state=$(greg-where 2>/dev/null | jq -r '.state // empty' 2>/dev/null)
case "$state" in
  home-away-from-mac|out) cap=6 ;;
  bebok|office) cap=9 ;;
  *) exit 0 ;;
esac
# One assistant message arrives as several transcript lines sharing message.id: join its text blocks.
text=$(tail -n 60 "$tp" | jq -rs '[.[] | select(.type=="assistant")] | (last | .message.id) as $id
  | if $id == null then "" else [.[] | select(.message.id==$id) | .message.content[]? | select(.type=="text") | .text] | join("\n") end' 2>/dev/null)
[ -n "$text" ] || exit 0
lines=$(printf '%s\n' "$text" | grep -c '[^[:space:]]')
quoted=$(printf '%s\n' "$text" | grep -c '^>')
over=0; [ "$lines" -gt "$cap" ] && [ "$quoted" -eq 0 ] && over=1
st="${ORCH_STATE:-$HOME/.local/state/g-orch}"
mkdir -p "$st" && printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%FT%T%z)" "$state" "$lines" "$cap" "$over" "$TUIOS_PANE_ID" >> "$st/reply-cap.log"
exit 0
