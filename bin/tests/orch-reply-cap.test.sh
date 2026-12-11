#!/usr/bin/env bash
# Tests for the orch-reply-cap Stop hook: log-only length meter, ORCH panes away from the Mac only.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/../../dot_claude/hooks/stop/executable_orch-reply-cap.sh"
fail() { echo "FAIL $*"; exit 1; }
export ORCH_STATE=$(mktemp -d) WORK_MONOREPO_DIR=/x/Org/mono WORK_GITHUB_ORG_LOWER=acme
mkdir -p "$ORCH_STATE/bin" "$ORCH_STATE/home"
cp "$HERE/../orch-group" "$ORCH_STATE/bin/"
printf '#!/bin/sh\necho "{\\"state\\":\\"$GW\\",\\"why\\":\\"test\\"}"\n' > "$ORCH_STATE/bin/greg-where"
chmod +x "$ORCH_STATE/bin/"*
export PATH="$ORCH_STATE/bin:$PATH"
orch-group --register home orch-1
tr_json() { jq -nc --arg t "$1" '{type:"assistant",message:{id:"m1",content:[{type:"text",text:$t}]}}' > "$ORCH_STATE/t.jsonl"; }
run() { TUIOS_PANE_ID="$1" GW="$2" bash "$HOOK" <<<"{\"transcript_path\":\"$ORCH_STATE/t.jsonl\"}"; }
last() { tail -n 1 "$ORCH_STATE/reply-cap.log" 2>/dev/null | cut -f2-5; }
short=$'one\ntwo\nthree'; long=$'1\n2\n3\n4\n5\n6\n7\n8'
tr_json "$long"; run stranger out; [ -e "$ORCH_STATE/reply-cap.log" ] && fail "#1 pane outside every crew logged"
run orch-1 mac-active; [ -e "$ORCH_STATE/reply-cap.log" ] && fail "#2 Greg at the Mac logged"
tr_json "$short"; run orch-1 out; [ "$(last)" = $'out\t3\t6\t0' ] || fail "#3 short phone reply: $(last)"
tr_json "$long"; run orch-1 out; [ "$(last)" = $'out\t8\t6\t1' ] || fail "#4 long phone reply: $(last)"
run orch-1 bebok; [ "$(last)" = $'bebok\t8\t9\t0' ] || fail "#5 8 lines is fine on a big screen: $(last)"
tr_json "$long"$'\n> quoted draft'; run orch-1 out; [ "$(last)" = $'out\t9\t6\t0' ] || fail "#6 quoted draft is not over: $(last)"
[ "$(TUIOS_PANE_ID= bash "$HOOK" </dev/null; echo $?)" = 0 ] || fail "#7 outside tuios"
printf '#!/bin/sh\nexit 1\n' > "$ORCH_STATE/bin/greg-where"
n=$(wc -l < "$ORCH_STATE/reply-cap.log"); run orch-1 out; [ "$(wc -l < "$ORCH_STATE/reply-cap.log")" = "$n" ] || fail "#8 greg-where dead must not log"
echo PASS
