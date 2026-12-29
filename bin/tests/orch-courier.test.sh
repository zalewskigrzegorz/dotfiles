#!/usr/bin/env bash
# Tests for bin/orch-courier and the queue side of bin/orch-mail: two machines as two state folders, a fake ssh that
# runs the command in the other one, a fake tuios with a real mailbox. No network, no tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); L=""; trap '[ -z "$L" ] || kill "$L" 2>/dev/null; rm -rf "$TMP"' EXIT
export TMP
fail() { echo "FAIL $*"; for s in mac lab; do echo "-- $s: $(cat "$TMP/$s/mail" 2>/dev/null)"; done; cat "$TMP/err" 2>/dev/null; exit 1; }
mkdir -p "$TMP/bin"
unset TUIOS_SESSION TUIOS_PANE_ID COURIER_REMOTE

# $FAULT: "<side> before|after" kills the courier around the delivery there, "<side> refuse" says no,
# "drop" kills it before the original is deleted, "nodrop" = the delete fails, "ssh" = no route to the lab, "home" = only the home address is dead.
cat > "$TMP/bin/tuios" <<'EOF'
#!/usr/bin/env bash
box="$TMP/$SIDE/mail"; fault=$(cat "$TMP/fault" 2>/dev/null)
die() { : > "$TMP/fault"; kill -9 "$(cat "$TMP/pid")"; }
case "$1" in
  list-agents) [ "$fault" != "$SIDE list" ] || { echo '{}'; exit 0; }; cat "$TMP/$SIDE/agents" ;;
  send-agent-message)
    while [ $# -gt 1 ]; do case "$1" in -w) w=$2; shift ;; --subject) s=$2; shift ;; esac; shift; done
    [ "$fault" != "$SIDE refuse" ] || { : > "$TMP/fault"; echo rate_limited >&2; exit 1; }
    [ "$fault" != "$SIDE before" ] || { die; exit 1; }
    [ "$fault" != "$SIDE slow" ] || { die; sleep 1; }
    jq -cn --arg w "$w" --arg s "${s:-}" --arg t "$1" '{to: $w, subject: $s, text: $t}' >> "$box"
    [ "$fault" != "$SIDE after" ] || die ;;
  read-agent-messages)
    while [ $# -gt 0 ]; do [ "$1" != -w ] || w=$2; shift; done
    touch "$box"; jq -s --arg w "$w" '{messages: map(select(.to == $w))}' "$box" ;;
esac
EOF
cat > "$TMP/bin/ssh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$TMP/ssh.log"; fault=$(cat "$TMP/fault" 2>/dev/null)
[ "$fault" != ssh ] || exit 255
[ "$fault" != home ] || case "$*" in *HostName=*) ;; *) exit 255 ;; esac
case "$fault $*" in "drop "*" drop "*) : > "$TMP/fault"; kill -9 "$(cat "$TMP/pid")"; exit 1 ;; esac
case "$fault $*" in "nodrop "*" drop "*) exit 1 ;; esac
[ ! -e "$TMP/slow" ] || sleep 1
SIDE=lab ORCH_STATE="$TMP/lab" bash -c "${!#}"
EOF
chmod +x "$TMP/bin/tuios" "$TMP/bin/ssh"
export PATH="$TMP/bin:$PATH" SIDE=mac ORCH_STATE="$TMP/mac" COURIER_REMOTE="$HERE/../orch-courier"

mail() { "$HERE/../orch-mail" "$@"; }
labmail() { SIDE=lab ORCH_STATE="$TMP/lab" "$HERE/../orch-mail" "$@"; }
courier() { (sh -c 'echo $$ > "$TMP/pid"; exec "$0"' "$HERE/../orch-courier" >> "$TMP/err" 2>&1; exit $?) 2>/dev/null; }
count() { cat "$TMP/$1/mail" 2>/dev/null | grep -c -F -- "$2" || true; } # how many times a text arrived on a side
# the listener: L = its pid. soon = the condition comes true within 8 s.
listen() { "$HERE/../orch-courier" listen 2>> "$TMP/err" & L=$!; }
soon() { for _ in $(seq 80); do eval "$1" && return 0; sleep 0.1; done; return 1; }
up() { [ "$(grep -c 'link up' "$TMP/mac/courier/listen.log" 2>/dev/null)" = "$1" ]; }
waits() { pgrep -f "^[^ ]*[Pp]ython.* $HERE/../orch-courier wait" | wc -l | tr -d ' '; } # processes left on the lab
hush() { kill "$L" 2>/dev/null; wait "$L" 2>/dev/null; soon '[ "$(waits)" = 0 ]' || fail "$1 a process stays on the lab"; }
left() { find "$TMP/$1/courier/out" -type f 2>/dev/null | wc -l | tr -d ' '; }
fresh() {
  rm -rf "$TMP/mac" "$TMP/lab" "$TMP/fault" "$TMP/ssh.log" "$TMP/err" "$TMP/slow"
  mkdir -p "$TMP"/mac/{work,gzyms,home,voice} "$TMP"/lab/{work,gzyms,home,voice}
  for g in work gzyms home; do echo "w-$g" > "$TMP/mac/$g/window"; echo mac > "$TMP/lab/$g/host"; done
  echo lab > "$TMP/mac/voice/host"; echo w-voice > "$TMP/lab/voice/window"
  echo '{"agents":[{"session":"a","window_id":"w-work","state":"idle"},{"session":"b","window_id":"w-gzyms","state":"idle"},{"session":"c","window_id":"w-home","state":"idle"}]}' > "$TMP/mac/agents"
  echo '{"agents":[{"session":"v","window_id":"w-voice","state":"none"}]}' > "$TMP/lab/agents"
}

# (a) both ways, once, the number in the text, nothing left behind
fresh
labmail home --subject 'q' $'first\nline two' | grep -q 'queued for Wintermute' || fail "#a queued on the lab"
[ "$(left lab)" = 1 ] || fail "#a not in the outgoing box"
courier || fail "#a exit"
[ "$(count mac 'first\nline two')" = 1 ] && [ "$(left lab)" = 0 ] || fail "#a lab to mac"
grep -qE '"to":"w-home","subject":"q","text":"\[list [0-9]+-[0-9]+ z laba' "$TMP/mac/mail" || fail "#a number, subject, window"
courier; [ "$(count mac first)" = 1 ] || fail "#a twice"
mail voice --subject 'a' 'answer' | grep -q 'sent to ORCH voice on the lab' || fail "#a the mail wakes the courier itself"
[ "$(count lab answer)" = 1 ] && [ "$(left mac)" = 0 ] || fail "#a mac to lab"
grep -q -- '-a -o BatchMode=yes -o IdentityAgent=none' "$TMP/ssh.log" || fail "#a ssh must not forward keys"
courier; [ -z "$(ls "$TMP/mac/courier/journal")" ] || fail "#a journal not cleaned"

# (b) order
fresh; for i in 1 2 3 4; do labmail work "m$i" >/dev/null; done; courier
[ "$(jq -r .text "$TMP/mac/mail" | grep -o '^m[0-9]' | tr -d '\n')" = m1m2m3m4 ] || fail "#b order"

# (c) the courier dies before the delivery, after it, and before the original is deleted; each way
for way in 'mac before' 'mac after' drop; do
  fresh; labmail home "one" >/dev/null; labmail gzyms "two" >/dev/null; echo "$way" > "$TMP/fault"
  courier && fail "#c $way: the courier was to die"
  [ "$(left lab)" = 2 ] || fail "#c $way: the original must stay"
  courier || fail "#c $way: second run"
  [ "$(count mac one) $(count mac two) $(left lab)" = "1 1 0" ] || fail "#c $way: lost or doubled"
done
for way in 'lab before' 'lab after'; do
  fresh; mkdir -p "$TMP/mac/courier/out"; printf 'voice\n\ns\nback' > "$TMP/mac/courier/out/1798000000000000-1"
  echo "$way" > "$TMP/fault"; courier && fail "#c $way: the courier was to die"
  courier || fail "#c $way: second run"
  [ "$(count lab back) $(left mac)" = "1 0" ] || fail "#c $way: lost or doubled"
done

# killed in the middle of a delivery that still goes on by itself: the next run stays out until it ends
for way in 'mac slow' 'lab slow'; do
  fresh; mkdir -p "$TMP/mac/courier/out"; printf 'voice\n\ns\ngoing' > "$TMP/mac/courier/out/1798000000000000-1"
  [ "$way" = 'lab slow' ] || { rm "$TMP"/mac/courier/out/*; labmail home going >/dev/null; }
  echo "$way" > "$TMP/fault"; courier; courier; sleep 2; courier || fail "#c $way: last run"
  [ "$(count ${way% *} going) $(left lab) $(left mac)" = "1 0 0" ] || fail "#c $way: doubled"
done

# (d) died after the delivery, then the orchestrator was restarted and its unread mail sits in the outbox: still once
fresh; labmail home "moved" >/dev/null; echo 'mac after' > "$TMP/fault"; courier
mkdir -p "$TMP/mac/home/outbox"; { echo s; jq -r .text "$TMP/mac/mail"; } > "$TMP/mac/home/outbox/1"; rm "$TMP/mac/mail"
courier || fail "#d exit"; [ "$(count mac moved) $(left lab)" = "0 0" ] || fail "#d doubled"

# (e) it is not known whether the mail arrived (tuios does not answer): wait, never guess
fresh; labmail home "unsure" >/dev/null; echo 'mac after' > "$TMP/fault"; courier
echo 'mac list' > "$TMP/fault"; courier && fail "#e must report"
[ "$(count mac unsure) $(left lab)" = "1 1" ] || fail "#e guessed"
: > "$TMP/fault"; courier; [ "$(count mac unsure) $(left lab)" = "1 0" ] || fail "#e later"

# (f) a refused mail waits, the later one for the same group behind it, the next run takes both in order
fresh; labmail home f1 >/dev/null; labmail home f2 >/dev/null; echo 'mac refuse' > "$TMP/fault"
courier && fail "#f must report"; [ "$(left lab)" = 2 ] || fail "#f lost"
courier; [ "$(jq -r .text "$TMP/mac/mail" | grep -o '^f[0-9]' | tr -d '\n')" = f1f2 ] || fail "#f order"

# (g) consent: refused without an end, delivered before it, after it only "expired" goes back, once, also after a crash
fresh
labmail home --subject '[głos] 5: consent' 'yes' 2>/dev/null && fail "#g a consent without an end"
labmail home --subject '[głos] 5: consent' --expires "$(($(date +%s) + 60))" 'fresh yes' >/dev/null || fail "#g queue"
labmail home --subject '[głos] 6: consent' --expires "$(($(date +%s) - 1))" 'old yes' >/dev/null
echo drop > "$TMP/fault"; courier; courier; courier
[ "$(count mac 'fresh yes') $(count mac 'old yes') $(count lab 'Zgoda wygasła')" = "1 0 1" ] || fail "#g expiry"
grep -qF '"subject":"[głos] 6: consent"' "$TMP/lab/mail" || fail "#g which case"
[ "$(left lab) $(left mac)" = "0 0" ] || fail "#g left"
# "expired" went out but the original could not be deleted
fresh; labmail home --subject '[głos] 8: consent' --expires 1 'old' >/dev/null; echo nodrop > "$TMP/fault"; courier; : > "$TMP/fault"; courier; courier
[ "$(count lab 'Zgoda') $(left lab)" = "1 0" ] || fail "#g expired twice"
# delivered in time, the courier died, looked again after the end: it was delivered, so no "expired"
fresh; labmail home --subject '[głos] 7: consent' --expires "$(($(date +%s) + 2))" 'in time' >/dev/null
echo 'mac after' > "$TMP/fault"; courier; sleep 3; courier
[ "$(count mac 'in time') $(count lab 'Zgoda')" = "1 0" ] || fail "#g false expiry"

# (h) two couriers at once: one works, the other leaves
fresh; for i in 1 2 3; do labmail home "h$i" >/dev/null; done; touch "$TMP/slow"
"$HERE/../orch-courier" >/dev/null 2>&1 & "$HERE/../orch-courier" >/dev/null 2>&1 & "$HERE/../orch-courier" >/dev/null 2>&1 & wait
[ "$(count mac h1) $(count mac h2) $(count mac h3)" = "1 1 1" ] || fail "#h doubled"
[ "$(grep -c ' out$' "$TMP/ssh.log")" = 1 ] || fail "#h more than one courier worked"

# (i) the lab does not answer: everything waits; the home address alone dead: the Tailscale one is used
fresh; echo ssh > "$TMP/fault"
mail voice 'later' | grep -q 'queued for the lab' || fail "#i says queued"
courier && fail "#i must report"; [ "$(left mac)" = 1 ] || fail "#i lost"
echo home > "$TMP/fault"; courier || fail "#i by Tailscale"; [ "$(count lab later) $(left mac)" = "1 0" ] || fail "#i Tailscale"

# (j) the target orchestrator is off: into its outbox once, also when the courier died right after
fresh; echo '{"agents":[]}' > "$TMP/mac/agents"; labmail home 'offline' >/dev/null
echo drop > "$TMP/fault"; courier; courier
[ "$(cat "$TMP"/mac/home/outbox/* | grep -c offline) $(left lab)" = "1 0" ] || fail "#j outbox"

# (k) the lab may write to work, gzyms and home only, and its names never reach a shell
fresh; mkdir -p "$TMP/lab/courier/out"
printf 'voice\n\ns\nloop' > "$TMP/lab/courier/out/1798000000000000-1"
printf 'home\n\ns\nevil' > "$TMP/lab/courier/out/1;touch pwned"
labmail home fine >/dev/null; courier
[ "$(count mac loop) $(count lab loop) $(count mac evil) $(count mac fine)" = "0 0 0 1" ] || fail "#k"
grep -q 'not a mail for this side' "$TMP/err" || fail "#k refused before anything ran"
labmail home --expires soon x 2>/dev/null && fail "#k an end that is no time would block the whole box"
labmail home "$(head -c 7500 /dev/zero | tr '\0' x)" 2>/dev/null && fail "#k a text tuios would never take must not queue"

# (l) ORCH voice is here (no host file): the old road, no courier, no ssh
fresh; rm "$TMP/mac/voice/host"; echo w-voice > "$TMP/mac/voice/window"
sed -i.bak 's/\]}/,{"session":"v","window_id":"w-voice","state":"idle"}]}/' "$TMP/mac/agents"
[ "$(mail voice local)" = "sent to ORCH voice (window w-voice)" ] || fail "#l"
mail home --subject '[głos] 5: consent' 'c' >/dev/null || fail "#l a consent here needs no end"
[ ! -e "$TMP/ssh.log" ] && [ ! -e "$TMP/mac/courier" ] || fail "#l touched the new road"

# (m) voice on the lab is off or on a prompt: its own outbox or window, never back to ORCH home on the Mac
fresh; echo '{"agents":[{"session":"v","window_id":"w-voice","state":"needs_input"}]}' > "$TMP/lab/agents"
mail voice p1 >/dev/null; [ "$(count lab p1)" = 1 ] || fail "#m prompt"
echo '{"agents":[]}' > "$TMP/lab/agents"; mail voice p2 >/dev/null
[ "$(cat "$TMP"/lab/voice/outbox/* | grep -c p2) $(left lab)" = "1 0" ] || fail "#m off"

# (n) a closed Mac waking for seconds: nothing goes out, nothing is lost
fresh; labmail home night >/dev/null
/usr/bin/python3 -B - "$HERE/../orch-courier" <<'PY' || fail "#n"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("oc", sys.argv[1])
oc = importlib.util.module_from_spec(importlib.util.spec_from_loader("oc", loader)); loader.exec_module(oc)
oc.dark = lambda: True
sys.exit(oc.run())
PY
[ "$(count mac night) $(left lab)" = "0 1" ] && [ ! -e "$TMP/ssh.log" ] || fail "#n carried in a dark wake"

# (o) push: a mail on the lab is delivered at once, without a run of ours; ten at once, each once, in order
fresh; listen; soon 'up 1' || fail "#o no link"
labmail home pushed >/dev/null; soon '[ "$(count mac pushed) $(left lab)" = "1 0" ]' || fail "#o not pushed"
for i in 0 1 2 3 4 5 6 7 8 9; do labmail gzyms "t$i" >/dev/null; done
soon '[ "$(left lab)" = 0 ]' || fail "#o ten"
sleep 1; [ "$(jq -r 'select(.to == "w-gzyms") | .text' "$TMP/mac/mail" | grep -o '^t[0-9]' | tr -d '\n')" = t0t1t2t3t4t5t6t7t8t9 ] || fail "#o ten: order or number"
[ "$(count mac pushed)" = 1 ] || fail "#o doubled"
[ "$(grep -c ' wait$' "$TMP/ssh.log")" = 1 ] || fail "#o more than one link"
"$HERE/../orch-courier" listen 2>/dev/null; [ $? = 1 ] || fail "#o a second listener"
hush "#o"

# (p) the signal comes while another courier works: carried right after it
fresh; listen; soon 'up 1 && ! pgrep -f "$HERE/../orch-courier next" >/dev/null' || fail "#p no link"
/usr/bin/python3 -c 'import fcntl, sys, time; f = open(sys.argv[1], "w"); fcntl.flock(f, fcntl.LOCK_EX); print(1, flush=True); time.sleep(2)' "$TMP/mac/courier/lock" > "$TMP/held" & H=$!
soon '[ -s "$TMP/held" ]'; labmail home busy >/dev/null; sleep 1; [ "$(count mac busy)" = 0 ] || fail "#p two at once"
wait "$H"; soon '[ "$(count mac busy) $(left lab)" = "1 0" ]' || fail "#p lost"
hush "#p"

# (q) the link is cut: nothing stays on the lab, few attempts, and once it is back the waiting mail comes, once
fresh; listen; soon 'up 1' || fail "#q no link"
echo ssh > "$TMP/fault"; pkill -9 -f "$HERE/../orch-courier wait"; soon 'grep -q "link down" "$TMP/mac/courier/listen.log"' || fail "#q not noticed"
labmail home cut >/dev/null; n=$(wc -l < "$TMP/ssh.log"); sleep 5; [ "$(left lab)" = 1 ] || fail "#q went without a link?"
[ $(($(wc -l < "$TMP/ssh.log") - n)) -le 6 ] || fail "#q busy loop"
echo home > "$TMP/fault"; soon '[ "$(count mac cut) $(left lab)" = "1 0" ]' || fail "#q not back (by Tailscale)"
[ "$(waits) $(grep -c 'link down' "$TMP/mac/courier/listen.log")" = "1 1" ] || fail "#q one link"
hush "#q"

# (r) the signal never comes: the plain run delivers, and a late signal does not double it
fresh; listen; soon 'up 1' || fail "#r no link"
pkill -STOP -f "$HERE/../orch-courier wait"; labmail home quiet >/dev/null; sleep 1; [ "$(count mac quiet)" = 0 ] || fail "#r it was to be silent"
courier || fail "#r courier"; [ "$(count mac quiet) $(left lab)" = "1 0" ] || fail "#r fallback"
pkill -CONT -f "$HERE/../orch-courier wait"; sleep 1; [ "$(count mac quiet)" = 1 ] || fail "#r doubled"
hush "#r"

# (s) voice is not on the lab: no listener; voice goes back while it listens: it ends by itself, on both sides
fresh; rm "$TMP/mac/voice/host"; "$HERE/../orch-courier" listen || fail "#s exit"; [ ! -e "$TMP/ssh.log" ] || fail "#s opened a link"
fresh; listen; soon 'up 1' || fail "#s no link"
echo mac > "$TMP/mac/voice/host"; for _ in $(seq 25); do kill -0 "$L" 2>/dev/null || break; sleep 1; done
kill -0 "$L" 2>/dev/null && fail "#s still listens"; wait "$L" || fail "#s must end well, or launchd starts it again"
soon '[ "$(waits)" = 0 ]' || fail "#s a process stays on the lab"

# (t) the Mac fell silent without closing the link (asleep, another network): the lab side ends by itself
fresh; sleep 8 | ORCH_STATE="$TMP/lab" /usr/bin/python3 -B -c '
import importlib.machinery, importlib.util, sys, time
loader = importlib.machinery.SourceFileLoader("oc", sys.argv[1])
oc = importlib.util.module_from_spec(importlib.util.spec_from_loader("oc", loader)); loader.exec_module(oc)
oc.SILENCE = 1; t = time.time(); oc.wait(); sys.exit(time.time() - t > 4)' "$HERE/../orch-courier" > "$TMP/said" || fail "#t"
[ "$(wc -c < "$TMP/said" | tr -d ' ')" = 1 ] || fail "#t one hello, no signal for an empty box"
echo PASS
