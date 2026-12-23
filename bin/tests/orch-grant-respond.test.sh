#!/usr/bin/env bash
# Tests for bin/orch-grant-respond: respond for the registered orchestrator windows, only from outside tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../orch-grant-respond"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
export LOG="$TMP/calls" ORCH_STATE="$TMP/state" WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  list-agents) echo '{"agents":[{"session":"mono","window_id":"w1","name":"Food"},{"session":"dotfiles","window_id":"w2","name":"ORCH home"},{"session":"voice","window_id":"w5","name":"x"},{"session":"x","window_id":"w4","name":"ORCH gzyms"}]}' ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
export PATH="$TMP/bin:$PATH"
"$HERE/../orch-group" --register work w1
"$HERE/../orch-group" --register home w2
"$HERE/../orch-group" --register gzyms gone
"$HERE/../orch-group" --register voice w5

TUIOS_PANE_ID=p "$SCRIPT" --yes >/dev/null 2>&1 && fail "#1 must refuse inside a pane"
grep -q set-pane-grants "$LOG" 2>/dev/null && fail "#1 granted from a pane"

: > "$LOG"
env -u TUIOS_PANE_ID "$SCRIPT" --yes >/dev/null || fail "#2 exit"
grep -q "set-pane-grants -s mono -w w1 --grants admin,respond" "$LOG" || fail "#2 work by registry: $(cat "$LOG")"
grep -q "set-pane-grants -s dotfiles -w w2 --grants admin,respond" "$LOG" || fail "#2 home"
grep -q "set-pane-grants -s voice -w w5 --grants admin,respond" "$LOG" || fail "#2 voice"
grep -q -- "-w w4" "$LOG" && fail "#3 a window only named ORCH gets nothing"
grep -q -- "-w gone" "$LOG" && fail "#3 a gone window gets nothing"

: > "$LOG"
echo n | env -u TUIOS_PANE_ID "$SCRIPT" >/dev/null
grep -q set-pane-grants "$LOG" && fail "#4 no without --yes must grant nothing"
echo PASS
