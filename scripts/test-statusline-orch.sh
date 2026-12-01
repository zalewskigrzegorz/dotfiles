#!/usr/bin/env bash
# Statusline: the registered orchestrator pane shows "ORCH <name>" in place of the session number.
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
esac
EOF
chmod +x "$TMP/bin/tuios"
ln -s "$HERE/bin/orch-group" "$TMP/bin/orch-group"
export ORCH_STATE="$TMP/state" WORK_MONOREPO_DIR=/x/Org/mono WORK_GITHUB_ORG_LOWER=acme
unset ORCH_GROUP
run() { # $1 pane id, $2 window name -> statusline text without colours
  mkdir -p "$TMP/c-$1"
  TMPDIR="$TMP/c-$1" PATH="$TMP/bin:$PATH" TUIOS_SESSION=s2 TUIOS_PANE_ID="$1" WINNAME="$2" \
    bash "$SL" <<<'{"session_id":"t","model":{"display_name":"opus"},"workspace":{"current_dir":"/tmp"}}' \
    | perl -pe 's/\e\[[0-9;]*m//g; s/\e\]8;;[^\e]*\e\\//g'
}
"$TMP/bin/orch-group" --register gzyms pane-a
out=$(run pane-a "Food order")
case "$out" in *"ORCH gzyms"*) ;; *) fail "#1 registered pane: $out" ;; esac
case "$out" in *"▸"*) fail "#1 number still shown: $out" ;; esac
out=$(run 2d5794a3-d6e8 "fix login")
case "$out" in "2d57 "*) ;; *) fail "#2 plain pane starts with its 4-char pane id: $out" ;; esac
case "$out" in *"▸"*) fail "#2 no session number any more: $out" ;; esac
raw=$(TMPDIR="$TMP/c-2d5794a3-d6e8" PATH="$TMP/bin:$PATH" TUIOS_SESSION=s2 TUIOS_PANE_ID=2d5794a3-d6e8 WINNAME=x bash "$SL" <<<'{"session_id":"t","model":{"display_name":"opus"},"workspace":{"current_dir":"/tmp"}}')
case "$raw" in *$'\e]8;;2d5794a3-d6e8\e\\'*) ;; *) fail "#2b the id is an OSC 8 link whose target is the bare id" ;; esac
out=$(run pane-c "ORCH home")
case "$out" in *ORCH*) fail "#3 a name alone makes no orchestrator: $out" ;; esac
out=$(ORCH_GROUP=home run pane-d "renamed by hand")
case "$out" in *"ORCH home"*) ;; *) fail "#4 ORCH_GROUP env: $out" ;; esac
echo PASS
