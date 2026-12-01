#!/usr/bin/env bash
# os-title never renames an orchestrator window ("ORCH <group>") unless --mark asks (ORCH_MARK=1):
# the name is the orchestrator's identity (bin/orch-group), and /clear or a Haiku title would drop it.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../os-title"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
export LOG="$TMP/calls" XDG_STATE_HOME="$TMP/state" WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
unset CLAUDE_CODE_SESSION_ID ORCH_MARK
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  get-window) printf '{"display_name":"%s","workspace":1}' "$WINNAME" ;;
  get-agent-state) printf '{"meta":{"role":"%s"}}' "$ROLE" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
run() { : > "$LOG"; PATH="$TMP/bin:$PATH" TUIOS_ENV=1 TUIOS_PANE_ID=p "$SCRIPT" "$@" >/dev/null 2>&1; }

WINNAME="ORCH home" ROLE=orch run --clear
grep -q "set-window" "$LOG" && fail "#1 /clear renamed the orchestrator: $(cat "$LOG")"
WINNAME="ORCH acme" ROLE=orch run "Fix: something"
grep -q "set-window" "$LOG" && fail "#2 Haiku title renamed the orchestrator"
WINNAME="something" ROLE="" ORCH_MARK=1 run "home"
grep -q "set-window -w p --name ORCH home" "$LOG" || fail "#3 --mark must rename: $(cat "$LOG")"
WINNAME="old title" ROLE="" run "new title"
grep -q "set-window -w p --name new title" "$LOG" || fail "#4 plain pane: $(cat "$LOG")"
WINNAME="Zamówienie" ROLE="" ORCH_GROUP=home run "Fix: food"
grep -q "set-window" "$LOG" && fail "#5 an orchestrator process (ORCH_GROUP) must keep its name"
echo PASS
