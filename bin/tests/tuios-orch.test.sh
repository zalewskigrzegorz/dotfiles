#!/usr/bin/env bash
# Tests for bin/tuios-orch: the three-group orchestrator list (from the registry) and --mark.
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
  list-agents) cat "$AGENTS" ;;
  ls) printf '%s' "[{\"name\":\"mono-feat\",\"worktree\":{\"repo_root\":\"$WORK_MONOREPO_DIR\"}},{\"name\":\"bazgroly\"}]" ;;
  get-window) printf '{"display_name":"%s"}' "$WINNAME" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
printf '#!/bin/sh\necho "os-title $*" >> "$LOG"\n' > "$TMP/bin/os-title"; chmod +x "$TMP/bin/os-title"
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
[ "$out" = "work gzyms home " ] || fail "#b order: $out"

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

echo PASS
