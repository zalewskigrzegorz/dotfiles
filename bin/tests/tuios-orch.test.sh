#!/usr/bin/env bash
# Tests for bin/tuios-orch: the orchestrator list (from the registry) and --mark.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../tuios-orch"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin" "$TMP/Org/mono" "$TMP/gz" "$TMP/dot"
export WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme ORCH_STATE="$TMP/state"
export ORCH_GROUP_ROOTS="gzyms=$TMP/gz;home=$TMP/dot"
export LOG="$TMP/calls" AGENTS="$TMP/agents.json"
unset ORCH_GROUP
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  list-agents) [ -n "${SRV:-}" ] && [ "${XDG_RUNTIME_DIR:-}" = "$SRV" ] && { cat "$SRV/agents.json"; exit 0; }
    case "$*" in *all-sessions*) [ -n "${NOALL:-}" ] && echo '{}' || cat "$AGENTS" ;; *) cat "$AGENTS" ;; esac ;;
  ls) printf '%s' "[{\"name\":\"mono-feat\",\"worktree\":{\"repo_root\":\"$WORK_MONOREPO_DIR\"}},{\"name\":\"bazgroly\"}]" ;;
  get-window) printf '{"display_name":"%s"}' "$WINNAME" ;;
  read-agent-messages) cat "$MSGS" ;;
  start-agent) echo 11111111-2222-3333-4444-555555555555 ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
printf '#!/bin/sh\necho "${UNAME:-Darwin}"\n' > "$TMP/bin/uname"; chmod +x "$TMP/bin/uname" # the Mac, unless a test says so
for c in os-title claude-yolo; do printf '#!/bin/sh\necho "%s $*" >> "$LOG"\n' "$c" > "$TMP/bin/$c"; chmod +x "$TMP/bin/$c"; done
export PATH="$TMP/bin:$PATH"
og="$HERE/../orch-group"

# (a) the registered work window is running, whatever it calls itself; the rest are off
"$og" --register work w1
cat > "$AGENTS" <<'J'
{"agents":[{"session":"mono","window_id":"w1","name":"Food order","state":"done"},
           {"session":"dotfiles","window_id":"x9","name":"ORCH home","state":"idle"}]}
J
out=$(TUIOS_SESSION=mono-feat "$SCRIPT" --list)
[ "$(printf '%s\n' "$out" | sed -n 1p)" = "work	done	w1" ] || fail "#a first row: $out"
printf '%s\n' "$out" | grep -qx "home	off	" || fail "#a a window merely named ORCH home is no orchestrator: $out"
printf '%s\n' "$out" | grep -qx "gzyms	off	" || fail "#a gzyms off: $out"

# (b) session in no group: plain order
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list | cut -f1 | tr '\n' ' ')
[ "$out" = "work gzyms home voice " ] || fail "#b order: $out"

# (c) a registered window that is gone reads off
echo '{"agents":[]}' > "$AGENTS"
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list | sed -n 1p)
[ "$out" = "work	off	" ] || fail "#c gone window: $out"

# (d) --mark in the registered pane: meta, sticky canonical name
"$og" --register home p1
: > "$LOG"
TUIOS_PANE_ID=p1 TUIOS_SESSION=dotfiles WINNAME="Zamówienie" "$SCRIPT" --mark || fail "#d exit"
grep -q "set-agent-meta -w p1 --source greg role=orch orch=home" "$LOG" || fail "#d meta: $(cat "$LOG")"
grep -q "os-title home" "$LOG" || fail "#d canonical name back: $(cat "$LOG")"

# (e) --mark with ORCH_GROUP (preset env) and no registry entry yet registers the pane
: > "$LOG"
TUIOS_PANE_ID=p2 TUIOS_SESSION=gz ORCH_GROUP=gzyms WINNAME="x" "$SCRIPT" --mark || fail "#e exit"
[ "$("$og" --window gzyms)" = p2 ] || fail "#e not registered"

# (f) --mark in a pane that is no orchestrator refuses, even when named ORCH
TUIOS_PANE_ID=p3 TUIOS_SESSION=x WINNAME="ORCH home" "$SCRIPT" --mark 2>/dev/null && fail "#f must refuse"


# (g) orch-mail: resolves the group's window at send time; queues while it is off; --mark delivers
om="$HERE/../orch-mail"
"$og" --register home old1
cat > "$AGENTS" <<'J'
{"agents":[{"session":"dotfiles","window_id":"old1","name":"x","state":"idle"}]}
J
: > "$LOG"
unset TUIOS_SESSION TUIOS_PANE_ID
"$om" home --subject 'hi' 'body one' >/dev/null || fail "#g send"
grep -q "send-agent-message -s dotfiles -w old1 --subject hi body one" "$LOG" || fail "#g routed to live window: $(cat "$LOG")"
echo '{"agents":[]}' > "$AGENTS"   # the orchestrator was restarted: old1 is gone
: > "$LOG"
"$om" home --subject 'late' 'body two' | grep -q queued || fail "#g not queued"
grep -q send-agent-message "$LOG" && fail "#g must not send to a dead window"
"$om" nope x 2>/dev/null && fail "#g unknown group must refuse"
# a pane without admin sees no other session: its own session's list still finds the window
cat > "$AGENTS" <<'J'
{"agents":[{"session":"dotfiles","window_id":"old1","name":"x","state":"idle"}]}
J
: > "$LOG"
NOALL=1 TUIOS_SESSION=dotfiles TUIOS_PANE_ID=me "$om" home 'own session' | grep -q "sent to" || fail "#g own-session fallback"
grep -q "send-agent-message -s dotfiles -w old1 --from me own session" "$LOG" || fail "#g own-session send: $(cat "$LOG")"
echo '{"agents":[]}' > "$AGENTS"
: > "$LOG"
: > "$LOG"
TUIOS_PANE_ID=new2 TUIOS_SESSION=dotfiles WINNAME="x" "$SCRIPT" --mark >/dev/null 2>&1   # new pane, still not registered: refuses
"$og" --register home new2
TUIOS_PANE_ID=new2 TUIOS_SESSION=dotfiles WINNAME="x" "$SCRIPT" --mark || fail "#g mark"
grep -q "send-agent-message -s dotfiles -w new2 --subject late" "$LOG" || fail "#g queued mail delivered by --mark: $(cat "$LOG")"
[ -z "$(ls "$ORCH_STATE/home/outbox" 2>/dev/null)" ] || fail "#g outbox not emptied"

# (h) --restart: refuses while it works; moves unread mail to the outbox, closes the window,
#     starts the preset with --no-wait and registers the new window
export MSGS="$TMP/msgs.json"
"$og" --register home old3
echo '{"agents":[{"session":"dotfiles","window_id":"old3","name":"ORCH home","state":"working","unread":0}]}' > "$AGENTS"
: > "$LOG"
"$SCRIPT" --restart home --yes 2>/dev/null && fail "#h must refuse while working"
grep -q close-window "$LOG" && fail "#h closed a working orchestrator"
echo '{"agents":[{"session":"dotfiles","window_id":"old3","name":"ORCH home","state":"idle","unread":2}]}' > "$AGENTS"
TUIOS_PANE_ID=old3 "$SCRIPT" --restart home --yes 2>/dev/null && fail "#h must refuse from inside itself"
"$SCRIPT" --restart home --dry-run | grep -q "dry-run" || fail "#h dry-run"
grep -q close-window "$LOG" && fail "#h dry-run closed something"
cat > "$MSGS" <<'J'
{"messages":[{"subject":"w1: done","from_label":"w1","sent_at":1796692144072885000,"text":"result one"},
             {"subject":"","from":"abc","sent_at":1796692164072885000,"text":"line a\nline b"}]}
J
: > "$LOG"
"$SCRIPT" --restart home --yes >/dev/null 2>&1 || fail "#h restart exit: $(cat "$LOG")"
grep -q "read-agent-messages -s dotfiles -w old3 --peek --unread" "$LOG" || fail "#h mail not peeked"
grep -q "close-window -s dotfiles old3" "$LOG" || fail "#h old window not closed"
grep -q "start-agent --preset orch-home .*--no-wait --print-id" "$LOG" || fail "#h preset start: $(cat "$LOG")"
[ "$("$og" --window home)" = 11111111-2222-3333-4444-555555555555 ] || fail "#h new window not registered"
[ "$(ls "$ORCH_STATE/home/outbox" | wc -l | tr -d ' ')" = 2 ] || fail "#h outbox count"
first=$(ls "$ORCH_STATE/home/outbox" | head -1)
[ "$(head -1 "$ORCH_STATE/home/outbox/$first")" = "w1: done" ] || fail "#h subject first, oldest first"
grep -qx "result one" "$ORCH_STATE/home/outbox/$first" || fail "#h body"
"$SCRIPT" --restart nope 2>/dev/null && fail "#h unknown group"
grep -q -- "--prompt" "$LOG" && fail "#h only ORCH voice starts with a prompt"

# (i) ORCH voice: ORCH_GROUP alone never makes a pane voice; the registered one gets YOLO and leaves the session order alone
: > "$LOG"
TUIOS_PANE_ID=v0 TUIOS_SESSION=voice ORCH_GROUP=voice "$SCRIPT" --mark 2>/dev/null && fail "#i the environment alone"
[ -z "$("$og" --window voice)" ] || fail "#i registered itself"
grep -q claude-yolo "$LOG" && fail "#i YOLO for a pane outside the registry"
"$og" --register voice v1
TUIOS_PANE_ID=v1 TUIOS_SESSION=voice ORCH_GROUP=voice "$SCRIPT" --mark || fail "#i mark"
grep -qx "claude-yolo voice" "$LOG" || fail "#i no YOLO: $(cat "$LOG")"
grep -q set-session-order "$LOG" && fail "#i a restart by the guard must not reorder Greg's sessions"
: > "$LOG"
TUIOS_PANE_ID=new2 TUIOS_SESSION=dotfiles "$SCRIPT" --mark; "$og" --register home new2; TUIOS_PANE_ID=new2 TUIOS_SESSION=dotfiles "$SCRIPT" --mark
grep -q claude-yolo "$LOG" && fail "#i YOLO for another group"

# (j) --unattended (the guard in voice-inbox tick): only voice, in any state, also when it is off, never moves Greg's focus
echo '{"agents":[{"session":"voice","window_id":"v1","state":"needs_input","unread":2}]}' > "$AGENTS"
"$SCRIPT" --restart voice --yes 2>/dev/null && fail "#j without the flag a blocked one stays"
"$SCRIPT" --restart home --unattended 2>/dev/null && fail "#j only voice"
grep -q close-window "$LOG" && fail "#j closed something"
: > "$LOG"
"$SCRIPT" --restart voice --unattended >/dev/null || fail "#j restart: $(cat "$LOG")"
grep -q "close-window -s voice v1" "$LOG" || fail "#j not closed"
grep -q "start-agent --preset orch-voice -s voice .*--prompt" "$LOG" || fail "#j started with its first prompt: $(cat "$LOG")"
[ "$(ls "$ORCH_STATE/voice/outbox" | wc -l | tr -d ' ')" = 2 ] || fail "#j unread mail kept"
echo '{"agents":[]}' > "$AGENTS"
"$SCRIPT" --restart voice --unattended >/dev/null || fail "#j start when off"
grep -qE "switch-session|focus-window" "$LOG" && fail "#j focus moved"

# (k) orch-mail voice: while it is off or on a prompt ORCH home takes the mail
"$og" --register voice v2
echo '{"agents":[{"session":"dotfiles","window_id":"new2","state":"idle"},{"session":"voice","window_id":"v2","state":"idle"}]}' > "$AGENTS"
: > "$LOG"; "$om" voice --subject s 'to voice' >/dev/null; grep -q "send-agent-message -s voice -w v2" "$LOG" || fail "#k to voice"
"$og" --register home new2
sed -i.bak 's/"v2","state":"idle"/"v2","state":"needs_input"/' "$AGENTS"
: > "$LOG"; "$om" voice --subject s 'to home' | grep -q "ORCH home" || fail "#k not redirected"
grep -q "send-agent-message -s dotfiles -w new2" "$LOG" || fail "#k blocked: $(cat "$LOG")"
"$og" --register voice gone
: > "$LOG"; "$om" voice --subject s 'to home' >/dev/null; grep -q "send-agent-message -s dotfiles -w new2" "$LOG" || fail "#k off: $(cat "$LOG")"

# (l) ORCH voice on the lab: shown as such, never started or restarted here
echo lab > "$ORCH_STATE/voice/host"
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list); printf '%s\n' "$out" | grep -qx "voice	na labie	" || fail "#l list: $out"
: > "$LOG"; "$SCRIPT" --restart voice --unattended 2>/dev/null && fail "#l a second voice"
grep -qE "start-agent|close-window" "$LOG" && fail "#l started: $(cat "$LOG")"
# and on the lab the groups of the Mac say so
echo mac > "$ORCH_STATE/gzyms/host"
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list); printf '%s\n' "$out" | grep -qx "gzyms	na Macu	" || fail "#l mac: $out"
rm "$ORCH_STATE/gzyms/host"

# (m) on the lab ORCH voice cannot mark itself or load a skill: the start hands it the queued mail and a first line of its own
rm "$ORCH_STATE/voice/host"
mkdir -p "$ORCH_STATE/voice/outbox"; printf 'waiting\nbody\n' > "$ORCH_STATE/voice/outbox/1"; echo '{"agents":[]}' > "$AGENTS"
: > "$LOG"; UNAME=Linux "$SCRIPT" --restart voice --unattended 2>/dev/null || fail "#m start"
grep -q "start-agent --preset orch-voice -s voice " "$LOG" || fail "#m preset: $(cat "$LOG")"
grep -q -- "--prompt.*g-orch" "$LOG" && fail "#m it has no skills there: $(cat "$LOG")"
grep -q -- "--prompt .*voice-inbox" "$LOG" || fail "#m first line: $(cat "$LOG")"
grep -q "send-agent-message -s voice -w 11111111-2222-3333-4444-555555555555 --subject waiting body" "$LOG" || fail "#m queued mail: $(cat "$LOG")"
[ -z "$(ls "$ORCH_STATE/voice/outbox")" ] || fail "#m outbox not emptied"
: > "$LOG"; "$SCRIPT" --restart voice --unattended 2>/dev/null; grep -q -- "--prompt Load the g-orch skill" "$LOG" || fail "#m the Mac starts it as before: $(cat "$LOG")"

# (n) a second tuios server: the group's orchestrator is alive on the first one, so here nothing marks, starts or closes
export SRV="$TMP/srv"; mkdir -p "$SRV/tuios"; : > "$SRV/tuios/tuios.sock"; unset XDG_RUNTIME_DIR
echo '{"agents":[{"session":"dotfiles","window_id":"s1","state":"idle"},{"session":"voice","window_id":"s2","state":"idle"}]}' > "$SRV/agents.json"
echo '{"agents":[]}' > "$AGENTS"
XDG_RUNTIME_DIR="$SRV" "$og" --register home s1; XDG_RUNTIME_DIR="$SRV" "$og" --register voice s2
echo mine > "$ORCH_STATE/home/session"
: > "$LOG"
TUIOS_PANE_ID=t1 TUIOS_SESSION=dotfiles ORCH_GROUP=home "$SCRIPT" --mark 2>/dev/null && fail "#n mark"
# both servers restore the same saved sessions, so a pane here can carry the recorded id
TUIOS_PANE_ID=s1 TUIOS_SESSION=dotfiles CLAUDE_CODE_SESSION_ID=twin "$SCRIPT" --mark 2>/dev/null && fail "#n mark of a twin"
"$SCRIPT" --restart voice --unattended 2>/dev/null && fail "#n start"
grep -qE "start-agent|close-window|set-agent-meta" "$LOG" && fail "#n acted: $(cat "$LOG")"
[ "$("$og" --window home) $("$og" --window voice)" = "s1 s2" ] && [ "$(cat "$ORCH_STATE/home/session")" = mine ] || fail "#n registry changed"
XDG_RUNTIME_DIR="$SRV" TUIOS_PANE_ID=s1 TUIOS_SESSION=dotfiles "$SCRIPT" --mark || fail "#n mark on its own server"
echo '{"agents":[]}' > "$SRV/agents.json"
TUIOS_PANE_ID=t1 TUIOS_SESSION=dotfiles ORCH_GROUP=home "$SCRIPT" --mark || fail "#n gone there: this pane is it"
[ "$("$og" --window home)" = t1 ] || fail "#n not registered"

echo PASS
