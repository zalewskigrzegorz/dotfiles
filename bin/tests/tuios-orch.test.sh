#!/usr/bin/env bash
# Tests for bin/tuios-orch: the three-group orchestrator list and --mark.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../tuios-orch"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin" "$TMP/Org/mono" "$TMP/gz" "$TMP/dot"
export WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
export ORCH_GROUP_ROOTS="gzyms=$TMP/gz;home=$TMP/dot"
export LOG="$TMP/calls" AGENTS="$TMP/agents.json"
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  list-agents) cat "$AGENTS" ;;
  ls) printf '%s' "[{\"name\":\"mono-feat\",\"worktree\":{\"repo_root\":\"$WORK_MONOREPO_DIR\"}},{\"name\":\"bazgroly\"}]" ;;
  get-window) printf '{"display_name":"%s"}' "$WINNAME" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
printf '#!/bin/sh\necho "os-title $*" >> "$LOG"\n' > "$TMP/bin/os-title"; chmod +x "$TMP/bin/os-title"
export PATH="$TMP/bin:$PATH"

# (a) one live work orchestrator, focused session belongs to work
cat > "$AGENTS" <<'J'
{"agents":[{"session":"mono","window_id":"w1","name":"ORCH acme","state":"done"},
           {"session":"mono","window_id":"x9","name":"fix login","state":"idle"}]}
J
out=$(TUIOS_SESSION=mono-feat "$SCRIPT" --list)
[ "$(printf '%s\n' "$out" | sed -n 1p)" = "work	done	w1" ] || fail "#a first row: $out"
printf '%s\n' "$out" | grep -qx "gzyms	off	" || fail "#a gzyms off: $out"
printf '%s\n' "$out" | grep -qx "home	off	" || fail "#a home off: $out"

# (b) session in no group: plain order
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list | cut -f1 | tr '\n' ' ')
[ "$out" = "work gzyms home " ] || fail "#b order: $out"

# (c) two windows named ORCH acme, the first a dead leftover
cat > "$AGENTS" <<'J'
{"agents":[{"session":"mono","window_id":"old","name":"ORCH acme","state":"none"},
           {"session":"mono","window_id":"new","name":"ORCH acme","state":"working"}]}
J
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list | sed -n 1p)
[ "$out" = "work	working	new" ] || fail "#c live one wins: $out"

# (d) --mark derives the group from the window name
: > "$LOG"
TUIOS_PANE_ID=p1 TUIOS_SESSION=dotfiles WINNAME="ORCH home" "$SCRIPT" --mark || fail "#d exit"
grep -q "set-agent-meta -w p1 --source greg role=orch orch=home" "$LOG" || fail "#d meta: $(cat "$LOG")"
# os-title even when the name is right: its store makes the title sticky against the Haiku title hook.
grep -q "os-title home" "$LOG" || fail "#d sticky title: $(cat "$LOG")"

# (e) --mark without an ORCH name falls back to ORCH_GROUP and renames
: > "$LOG"
TUIOS_PANE_ID=p2 TUIOS_SESSION=gz ORCH_GROUP=gzyms WINNAME="something" "$SCRIPT" --mark || fail "#e exit"
grep -q "orch=gzyms" "$LOG" || fail "#e meta"
grep -q "os-title gzyms" "$LOG" || fail "#e rename: $(cat "$LOG")"

# (f) --mark in a pane that is no orchestrator refuses
TUIOS_PANE_ID=p3 TUIOS_SESSION=x WINNAME="fix login" "$SCRIPT" --mark 2>/dev/null && fail "#f must refuse"

# (g) a renamed orchestrator is still found by its meta orch=<group>
cat > "$AGENTS" <<'J'
{"agents":[{"session":"dotfiles","window_id":"h1","name":"Food order","state":"done","meta":{"role":"orch","orch":"home"}}]}
J
out=$(TUIOS_SESSION=bazgroly "$SCRIPT" --list | grep '^home')
[ "$out" = "home	done	h1" ] || fail "#g meta fallback: $out"
echo PASS
