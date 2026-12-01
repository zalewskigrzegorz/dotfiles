#!/usr/bin/env bash
# os-title never renames the registered orchestrator window (or a preset-started ORCH_GROUP process)
# unless --mark asks (ORCH_MARK=1): /clear and Haiku titles leave "ORCH <name>" alone.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../os-title"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
export LOG="$TMP/calls" XDG_STATE_HOME="$TMP/xdg" ORCH_STATE="$TMP/state" WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
unset CLAUDE_CODE_SESSION_ID ORCH_MARK ORCH_GROUP
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  get-window) printf '{"display_name":"%s","workspace":1}' "$WINNAME" ;;
  get-agent-state) printf '{"meta":{}}' ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
"$HERE/../orch-group" --register home p
run() { : > "$LOG"; PATH="$TMP/bin:$PATH" TUIOS_ENV=1 TUIOS_PANE_ID="$PANE" "$SCRIPT" "$@" >/dev/null 2>&1; }

PANE=p WINNAME="ORCH home" run --clear
grep -q "set-window" "$LOG" && fail "#1 /clear renamed the orchestrator: $(cat "$LOG")"
PANE=p WINNAME="ORCH home" run "Fix: something"
grep -q "set-window" "$LOG" && fail "#2 Haiku title renamed the orchestrator"
PANE=p WINNAME="Zamówienie" ORCH_MARK=1 run "home"
grep -q "set-window -w p --name ORCH home" "$LOG" || fail "#3 --mark must rename: $(cat "$LOG")"
PANE=q WINNAME="old title" run "new title"
grep -q "set-window -w q --name new title" "$LOG" || fail "#4 plain pane: $(cat "$LOG")"
PANE=r WINNAME="x" ORCH_GROUP=home run "Fix: food"
grep -q "set-window" "$LOG" && fail "#5 an ORCH_GROUP process keeps its name"
echo PASS
