#!/usr/bin/env bash
# Statusline: an orchestrator pane shows "ORCH <name>" in place of the session number.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
SL="$HERE/dot_claude/executable_statusline.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
case "$1" in
  ls) echo '[{"name":"s1"},{"name":"s2"}]' ;;
  get-window) printf '{"display_name":"%s"}' "$WINNAME" ;;
  get-agent-state) printf '{"meta":{"role":"%s"}}' "$ROLE" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
run() { # $1 pane id, $2 window name, $3 role -> statusline text without colours
  TMPDIR="$TMP/c-$1" PATH="$TMP/bin:$PATH" TUIOS_SESSION=s2 TUIOS_PANE_ID="$1" WINNAME="$2" ROLE="$3" \
    bash "$SL" <<<'{"session_id":"t","model":{"display_name":"opus"},"workspace":{"current_dir":"/tmp"}}' \
    | perl -pe 's/\e\[[0-9;]*m//g'
}
mkdir -p "$TMP/c-a" "$TMP/c-b" "$TMP/c-c"
out=$(run a "ORCH gzyms" "")
case "$out" in *"ORCH gzyms"*) ;; *) fail "#1 name missing: $out" ;; esac
case "$out" in *"▸"*) fail "#1 number still shown: $out" ;; esac
out=$(run b "fix login" "")
case "$out" in *"▸2"*) ;; *) fail "#2 plain pane keeps ▸2: $out" ;; esac
case "$out" in *ORCH*) fail "#2 plain pane shows ORCH: $out" ;; esac
out=$(run c "whatever" "orch")
case "$out" in *"ORCH "*"▸"*|*"▸"*) fail "#3 role only must drop the number: $out" ;; *ORCH*) ;; *) fail "#3 role only: $out" ;; esac
mkdir -p "$TMP/c-d"
out=$(ORCH_GROUP=home WORK_GITHUB_ORG_LOWER=acme run d "renamed by hand" "")
case "$out" in *"ORCH home"*) ;; *) fail "#4 ORCH_GROUP env must win: $out" ;; esac
echo PASS
