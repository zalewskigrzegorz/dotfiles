#!/usr/bin/env bash
# Tests for bin/orch-grant-respond: grants respond to the ORCH panes, only from outside tuios.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../orch-grant-respond"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
export LOG="$TMP/calls" WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  list-agents) echo '{"agents":[{"session":"mono","window_id":"w1","name":"ORCH acme"},{"session":"dotfiles","window_id":"w2","name":"ORCH home"},{"session":"x","window_id":"w3","name":"ORCH spike"},{"session":"x","window_id":"w4","name":"fix login"}]}' ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
export PATH="$TMP/bin:$HERE/..:$PATH"

TUIOS_PANE_ID=p "$SCRIPT" --yes >/dev/null 2>&1 && fail "#1 must refuse inside a pane"
grep -q set-pane-grants "$LOG" 2>/dev/null && fail "#1 granted from a pane"

: > "$LOG"
env -u TUIOS_PANE_ID "$SCRIPT" --yes >/dev/null || fail "#2 exit"
grep -q "set-pane-grants -s mono -w w1 --grants admin,respond" "$LOG" || fail "#2 work: $(cat "$LOG")"
grep -q "set-pane-grants -s dotfiles -w w2 --grants admin,respond" "$LOG" || fail "#2 home"
grep -q -- "-w w3" "$LOG" && fail "#3 unknown ORCH name must be skipped"
grep -q -- "-w w4" "$LOG" && fail "#3 plain pane must be skipped"

: > "$LOG"
echo n | env -u TUIOS_PANE_ID "$SCRIPT" >/dev/null
grep -q set-pane-grants "$LOG" && fail "#4 no without --yes must grant nothing"
echo PASS
