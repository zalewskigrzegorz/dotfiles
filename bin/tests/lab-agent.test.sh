#!/usr/bin/env bash
# Tests for bin/lab-agent: an order is only a file, the tick starts one agent at a time, closes it, and carries its result to voice.
# Sham tuios and orch-mail, a home of its own; the slot is the real bin/claude-slot.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../lab-agent"
TMP=$(mktemp -d); trap 'kill $(cat "$TMP/pid" 2>/dev/null) 2>/dev/null; rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; cat "$HOME/.local/state/lab-agent/log" 2>/dev/null; exit 1; }
export HOME="$TMP/home" LOG="$TMP/calls" AGENTS="$TMP/agents.json" TMP
mkdir -p "$TMP/bin" "$HOME/.local/bin" "$HOME/Code/home-lab"
printf '#!/bin/sh\nexec sleep 60\n' > "$HOME/.local/bin/claude"; chmod +x "$HOME/.local/bin/claude"
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/bash
echo "$*" >> "$LOG"
case "$1" in
  list-agents) [ -z "$(cat "$TMP/down" 2>/dev/null)" ] || exit 1; cat "$AGENTS" ;;
  start-agent) [ -z "$(cat "$TMP/nostart" 2>/dev/null)" ] || exit 1
    ( cd "$HOME/Code/home-lab"; exec "$SLOT" agent x ) > /dev/null 2>&1 & echo $! > "$TMP/pid"
    for _ in $(seq 1 60); do "$SLOT" free agent || break; sleep 0.05; done
    state working 0; echo 11111111-2222-3333-4444-555555555555 ;;
  close-window) kill -9 "$(cat "$TMP/pid")"; echo '{"agents":[]}' > "$AGENTS" ;;
esac
EOF
cat > "$TMP/bin/orch-mail" <<'EOF'
#!/bin/bash
[ -z "$(cat "$TMP/nomail" 2>/dev/null)" ] || exit 1
printf '%s\n' "$*" >> "$TMP/mails"
EOF
export SLOT="$HERE/../claude-slot"
state() { local t=$(( ($(date +%s) - $2) ))000000000; printf '{"agents":[{"session":"voice","window_id":"v","state":"idle","agent_state_at":1,"last_heard_at":1},{"session":"lab-agent","window_id":"w1","state":"%s","agent_state_at":%s,"last_heard_at":%s}]}' "$1" "$t" "$t" > "$AGENTS"; }
export -f state
chmod +x "$TMP/bin/"*; export PATH="$TMP/bin:$PATH" LAB_AGENT_TOOLS="$TMP/bin"
echo '{"agents":[]}' > "$AGENTS"; : > "$LOG"; : > "$TMP/mails"
tick() { "$SCRIPT" tick || fail "tick"; }
age() { python3 -I -c 'import json, sys; p = sys.argv[1]; d = json.load(open(p)); d["started"] -= int(sys.argv[2]); json.dump(d, open(p, "w"))' "$HOME/.local/state/lab-agent/current.json" "$1"; }
starts() { grep -c '^start-agent' "$LOG"; }
dir="$HOME/.local/state/lab-agent"

# off until the timer runs: an order that nobody would take is refused
"$SCRIPT" order 5 x 2> /dev/null && fail "an order while the timer is off"
tick
"$SCRIPT" order 5 'sprawdź
usługi; $(id)' > /dev/null || fail order
[ "$(starts)" = 0 ] || fail "order started something itself"
"$SCRIPT" order 5 again 2> /dev/null && fail "the same case twice"
"$SCRIPT" order x y 2> /dev/null && fail "a case is a number"; "$SCRIPT" order 6 '' 2> /dev/null && fail "an empty order"
"$SCRIPT" order 6 drugie > /dev/null || fail "second order"

tick
[ "$(starts)" = 1 ] || fail "started $(starts) agents"
grep -A9 '^start-agent' "$LOG" | tr '\n' ' ' | grep -q -- 'claude-slot agent -s lab-agent .*--grants none .* -- .*sprawa 5.*usługi; $(id)' || fail "start: $(cat "$LOG")"
tick; tick; [ "$(starts)" = 1 ] || fail "a second agent next to the first"
"$SCRIPT" | grep -q "5" || fail "state: $("$SCRIPT")"

# its result goes to voice, then it is closed and the next one starts
"$SCRIPT" done 6 x 2> /dev/null && fail "a result for a case it does not have"
"$SCRIPT" done 5 'wszystko działa' > /dev/null || fail "done"
state done 1; echo 1 > "$TMP/nomail"; "$SCRIPT" tick 2> /dev/null; rm "$TMP/nomail"; grep -q '^close-window' "$LOG" && fail "closed before its result is delivered"
tick; [ "$(grep -c 'wszystko działa' "$TMP/mails")" = 1 ] || fail "result: $(cat "$TMP/mails")"
grep -q -- '^voice --subject \[głos\] 5: ' "$TMP/mails" || fail "subject: $(cat "$TMP/mails")"
grep -q '^close-window -s lab-agent w1' "$LOG" || fail "not closed after its result"
tick; [ "$(starts)" = 2 ] || fail "the next order did not start"
tick; [ "$(grep -c 'wszystko działa' "$TMP/mails")" = 1 ] || fail "result twice"

# 30 minutes of silence, whatever its state says
age 1500; state working 1500; tick; [ "$(grep -c '^close-window' "$LOG")" = 1 ] || fail "closed after 25 minutes"
echo 1 > "$TMP/down"; "$SCRIPT" tick 2> /dev/null; rm "$TMP/down"; [ -e "$dir/current.json" ] || fail "a silent tuios is not a gone agent"
age 360; state working 1860; tick; [ "$(grep -c '^close-window' "$LOG")" = 2 ] || fail "not closed after 30 minutes"
grep -q -- '^voice --subject \[głos\] 6: .*30 min' "$TMP/mails" || fail "nobody hears about it: $(cat "$TMP/mails")"
"$SLOT" free agent || fail "the slot is not free"

# one that died by itself
"$SCRIPT" order 7 x > /dev/null; tick; kill -9 "$(cat "$TMP/pid")"
tick; [ -e "$dir/current.json" ] || fail "given up while it may still be starting"
age 600
tick; grep -q -- '^voice --subject \[głos\] 7: ' "$TMP/mails" || fail "a dead agent goes unnoticed"

# somebody else in the second place: the order waits
( cd "$HOME/Code/home-lab"; exec "$SLOT" agent x ) > /dev/null 2>&1 & echo $! > "$TMP/pid"; for _ in $(seq 1 60); do "$SLOT" free agent || break; sleep 0.05; done
n=$(starts); "$SCRIPT" order 8 x > /dev/null; tick; [ "$(starts)" = "$n" ] || fail "started into a taken slot"
kill -9 "$(cat "$TMP/pid")"; wait "$(cat "$TMP/pid")" 2>/dev/null; echo '{"agents":[]}' > "$AGENTS"; tick; [ "$(starts)" = $((n + 1)) ] || fail "the order got lost"
echo PASS
