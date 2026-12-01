#!/usr/bin/env bash
# tuios-peek <id>: a 4+ char pane id prefix finds that pane in any session.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../tuios-peek"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
export LOG="$TMP/calls"
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
echo "$*" >> "$LOG"
case "$1" in
  ls) echo '[{"name":"dotfiles","windows":[{"id":"2d5794a3-d6e8-4bfc-b167-ace767185890"}]},{"name":"gzyms","windows":[{"id":"00d6a69c-1563-45e6-ab31-3537396bbea9"},{"id":"77aa0000-0000"}]}]' ;;
  capture-pane) echo "scrollback" ;;
  list-windows) [ "$3" = gzyms ] || { echo '{"windows":[]}'; exit 1; }; echo '{"windows":[{"window_id":"00d6a69c-1563-45e6-ab31-3537396bbea9","agent_state":"idle"}]}' ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
export PATH="$TMP/bin:$PATH" TUIOS_SESSION=dotfiles TUIOS_PANE_ID=2d5794a3-d6e8-4bfc-b167-ace767185890

: > "$LOG"; "$SCRIPT" 00d6 >/dev/null
grep -q "capture-pane -s gzyms -w 00d6a69c-1563-45e6-ab31-3537396bbea9" "$LOG" || fail "#1 id in another session: $(cat "$LOG")"
: > "$LOG"; out=$("$SCRIPT" beef)
grep -q capture-pane "$LOG" && fail "#2 unknown id must not capture"
case "$out" in *"no pane"*) ;; *) fail "#2 message: $out" ;; esac
: > "$LOG"; "$SCRIPT" gzyms >/dev/null
grep -q "capture-pane -s gzyms" "$LOG" || fail "#3 session name still works: $(cat "$LOG")"
echo PASS
