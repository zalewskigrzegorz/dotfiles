#!/usr/bin/env bash
# Tests for bin/orch-group: repo path -> orchestrator group, group -> home session and name.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../orch-group"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }

# Fake repos so the test never depends on real checkouts or work names.
mkdir -p "$TMP/Org/mono" "$TMP/Org/small" "$TMP/gz" "$TMP/dot" "$TMP/plain/sub" "$TMP/none" "$TMP/Orgx"
git -C "$TMP/gz" init -q && git -C "$TMP/gz" commit -q --allow-empty -m init
git -C "$TMP/gz" worktree add -q "$TMP/wt-gz" -b feat || fail "#0 worktree setup"
export WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme
export ORCH_GROUP_ROOTS="gzyms=$TMP/gz;home=$TMP/dot:$TMP/plain"

[ "$("$SCRIPT" "$TMP/Org/mono")" = work ] || fail "#1 monorepo"
[ "$("$SCRIPT" "$TMP/Org/small")" = work ] || fail "#1b sibling work repo"
[ "$("$SCRIPT" "$TMP/plain/sub")" = home ] || fail "#2 non-git subdir by prefix"
[ "$("$SCRIPT" "$TMP/wt-gz")" = gzyms ] || fail "#3 worktree maps through its main checkout"
[ -z "$("$SCRIPT" "$TMP/none")" ] || fail "#4 unknown path prints nothing"
"$SCRIPT" "$TMP/none" || fail "#4 unknown path exits 0"
[ -z "$("$SCRIPT" /)" ] || fail "#5 root"
[ -z "$("$SCRIPT" "$TMP/Orgx")" ] || fail "#6 prefix must stop at a path boundary"

[ "$("$SCRIPT" --all | tr '\n' ' ')" = "work gzyms home voice " ] || fail "#7 --all order"
[ "$("$SCRIPT" --home home)" = "dotfiles	$HOME/Code/dotfiles" ] || fail "#8 --home home"
[ "$("$SCRIPT" --home work)" = "mono	$TMP/Org/mono" ] || fail "#8 --home work"
[ "$("$SCRIPT" --home voice)" = "voice	$HOME/Code/dotfiles" ] || fail "#8 --home voice: a session of its own"
"$SCRIPT" --home nope >/dev/null 2>&1 && fail "#9 unknown group must fail"

[ "$("$SCRIPT" --name work)" = "ORCH acme" ] || fail "#10 work window name"
[ "$("$SCRIPT" --name home)" = "ORCH home" ] || fail "#10 home window name"
[ "$("$SCRIPT" --name voice)" = "ORCH voice" ] || fail "#10 voice window name"
[ "$("$SCRIPT" --from-name "ORCH acme")" = work ] || fail "#11 name back to group"
[ "$("$SCRIPT" --from-name "ORCH gzyms")" = gzyms ] || fail "#11 gzyms"
[ -z "$("$SCRIPT" --from-name "fix login")" ] || fail "#12 not an ORCH name"

# --session reads tuios ls; stub tuios on PATH.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tuios" <<EOF
#!/bin/sh
cat <<'J'
[{"name":"mono-feat","worktree":{"repo_root":"$TMP/Org/mono","path":"$TMP/wt"}},
 {"name":"Wintermute","worktree":{"repo_root":"$TMP/Org/mono"}},
 {"name":"voice","worktree":{"repo_root":"$TMP/dot"}},
 {"name":"apps"}]
J
EOF
chmod +x "$TMP/bin/tuios"
export PATH="$TMP/bin:$PATH"
[ "$("$SCRIPT" --session mono-feat)" = work ] || fail "#13 session via repo_root"
[ "$("$SCRIPT" --session Wintermute)" = home ] || fail "#14 Wintermute override"
[ "$("$SCRIPT" --session voice)" = voice ] || fail "#14b the voice session is voice, not its cwd's group"
[ -z "$("$SCRIPT" --session apps)" ] || fail "#15 session without worktree"
[ -z "$("$SCRIPT" --session ghost)" ] || fail "#16 missing session"

# Registry: the picker records the one window per group; nothing the agent says changes it.
export ORCH_STATE="$TMP/state"
[ -z "$("$SCRIPT" --window home)" ] || fail "#17 empty registry"
"$SCRIPT" --register home 3e02e21b-aaaa || fail "#18 register"
[ "$("$SCRIPT" --window home)" = 3e02e21b-aaaa ] || fail "#18 window"
[ "$("$SCRIPT" --pane 3e02e21b-aaaa)" = home ] || fail "#19 pane -> group"
[ -z "$("$SCRIPT" --pane other)" ] || fail "#19 unknown pane"
[ -z "$("$SCRIPT" --pane "")" ] || fail "#19 empty pane id"
"$SCRIPT" --register home 9999 && [ -z "$("$SCRIPT" --pane 3e02e21b-aaaa)" ] || fail "#20 re-register replaces"
"$SCRIPT" --register nope x 2>/dev/null && fail "#21 unknown group"
[ -z "$("$SCRIPT" --host home)" ] || fail "#23 no host file = this machine"
echo lab > "$TMP/state/home/host"; [ "$("$SCRIPT" --host home)" = lab ] || fail "#23 host"
"$SCRIPT" --register home "$(printf 'abc\nnot ready')" 2>/dev/null && fail "#22 a multi-line id must be refused"

# Two tuios servers: while the recorded window is alive on one, nobody on the other takes the group over.
cat > "$TMP/bin/tuios" <<'EOF'
#!/bin/sh
[ "${XDG_RUNTIME_DIR:-}" = "$SRV" ] && cat "$SRV/agents.json" || echo '{"agents":[]}'
EOF
export SRV="$TMP/srv"; mkdir -p "$SRV/tuios"; : > "$SRV/tuios/tuios.sock"
unset XDG_RUNTIME_DIR
echo '{"agents":[{"window_id":"live"}]}' > "$SRV/agents.json"
XDG_RUNTIME_DIR="$SRV" "$SCRIPT" --register gzyms live || fail "#24 register on its own server"
"$SCRIPT" --set-session gzyms other 2>/dev/null && fail "#24 set-session from the other server"
out=$("$SCRIPT" --register gzyms intruder 2>&1) && fail "#24 register from the other server"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || fail "#24 one line: $out"
case "$out" in *"$SRV/tuios/tuios.sock"*) ;; *) fail "#24 names the server: $out" ;; esac
[ "$("$SCRIPT" --window gzyms)" = live ] && [ ! -e "$ORCH_STATE/gzyms/session" ] || fail "#24 registry untouched"
"$SCRIPT" --elsewhere gzyms 2>/dev/null || fail "#25 elsewhere"
XDG_RUNTIME_DIR="$SRV" "$SCRIPT" --elsewhere gzyms && fail "#25 its own server is not elsewhere"
XDG_RUNTIME_DIR="$SRV" "$SCRIPT" --register gzyms next || fail "#25 its own server replaces as before"
echo '{"agents":[]}' > "$SRV/agents.json"
"$SCRIPT" --register gzyms taker || fail "#26 the window is gone there: free to take"
[ "$("$SCRIPT" --window gzyms)" = taker ] || fail "#26 taken"
echo PASS
