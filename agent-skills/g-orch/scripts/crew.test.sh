#!/usr/bin/env bash
# Tests for scripts/crew: one crew file per orchestrator group, and the one-time migrate.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CREW="$HERE/crew"
REPO=$(cd "$HERE/../../.." && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin" "$TMP/Org/mono" "$TMP/dot"
export WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme ORCH_GROUP_ROOTS="home=$TMP/dot"
export CREW_ROOT="$TMP/state" ORCH_STATE="$TMP/registry"
unset CREW_FILE ORCH_GROUP
cat > "$TMP/bin/tuios" <<EOF
#!/bin/sh
case "\$1" in
  list-agents) cat <<'J'
{"agents":[{"session":"mono-feat","window_id":"aaaa1111","state":"working","cwd":"$TMP/Org/mono"},
           {"session":"dotfiles","window_id":"bbbb2222","state":"working","cwd":"$TMP/dot"},
           {"session":"apps","window_id":"cccc3333","state":"idle","cwd":"/"},
           {"session":"dotfiles","window_id":"dddd4444","state":"idle","cwd":"$TMP/dot","agent_session_id":"sid-d","workspace":5,"name":"walk"}]}
J
  ;;
  ls) echo '[{"name":"mono-feat","worktree":{"repo_root":"$TMP/Org/mono"}},{"name":"dotfiles","worktree":{"repo_root":"$TMP/dot"}}]' ;;
  get-window) printf '{"display_name":"%s"}' "\$WINNAME" ;;
  start-agent) printf '%s\n' "\$*" >> "$TMP/start.args"
    case "\$*" in *--permission-mode*) [ -z "\$REFUSE_MODE" ] || { echo "start-agent is refused: the new agent asks for permission mode auto, wider than the agent that starts it"; exit 1; } ;; esac
    echo "Pane eeee5555-0000-4000-8000-000000000000" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
printf '#!/bin/sh\necho "${GREG_STATE:-mac-active}"\n' > "$TMP/bin/greg-where"; chmod +x "$TMP/bin/greg-where"
export PATH="$TMP/bin:$REPO/bin:$PATH"

# 1: a pane that is no orchestrator must not write anywhere
TUIOS_PANE_ID=p WINNAME="ORCH acme" "$CREW" add aaaa sonnet task >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] || fail "#1 refuse rc=$rc"
[ -e "$CREW_ROOT" ] && [ -n "$(find "$CREW_ROOT" -type f)" ] && fail "#1 wrote a file"

# 2: ORCH_GROUP picks the group file
ORCH_GROUP=home "$CREW" add bbbb sonnet docs >/dev/null || fail "#2 add"
grep -q "^bbbb2222" "$CREW_ROOT/home/crew.tsv" || fail "#2 row not in home"

# 3: the registry picks the group for the orchestrator's own pane
orch-group --register work p
TUIOS_PANE_ID=p WINNAME="Food order" "$CREW" add aaaa opus fix >/dev/null || fail "#3 add"
grep -q "^aaaa1111" "$CREW_ROOT/work/crew.tsv" || fail "#3 row not in work"

# 4: migrate splits the old global file by the worker's session, drops gone windows
rm -rf "$CREW_ROOT"; mkdir -p "$CREW_ROOT"
printf 'aaaa1111\topus\tfix\nbbbb2222\tsonnet\tdocs\ngone9999\tsonnet\told\ncccc3333\tsonnet\tside\n' > "$CREW_ROOT/crew.tsv"
out=$("$CREW" migrate) || fail "#4 migrate"
[ "$(cut -f1 "$CREW_ROOT/work/crew.tsv")" = aaaa1111 ] || fail "#4 work file"
[ "$(cut -f1 "$CREW_ROOT/home/crew.tsv")" = bbbb2222 ] || fail "#4 home file"
grep -rq gone9999 "$CREW_ROOT"/*/crew.tsv && fail "#4 gone row kept"
[ -e "$CREW_ROOT/crew.tsv.migrated" ] && [ ! -e "$CREW_ROOT/crew.tsv" ] || fail "#4 old file not renamed"

# 5: a live worker in no group is kept as an orphan and named, not silently dropped
grep -q "^cccc3333" "$CREW_ROOT/orphans.tsv" || fail "#5 orphan not kept"
case "$out" in *"orphan cccc3333"*) ;; *) fail "#5 orphan not reported: $out" ;; esac

# 6: a re-run after an interrupted migrate adds no duplicates
cp "$CREW_ROOT/crew.tsv.migrated" "$CREW_ROOT/crew.tsv"
"$CREW" migrate >/dev/null || fail "#6 rerun"
[ "$(wc -l < "$CREW_ROOT/work/crew.tsv" | tr -d ' ')" = 1 ] || fail "#6 duplicate rows"

# 7: reap skips an idle worker in a shared checkout with fresh dirty files, closes it once clean, names its session
git -C "$TMP/dot" init -q && git -C "$TMP/dot" -c user.email=t@t -c user.name=t commit -q --allow-empty -m i || fail "#7 git"
echo x > "$TMP/dot/f"
ORCH_GROUP=home "$CREW" add dddd sonnet chat >/dev/null || fail "#7 add"
out=$(ORCH_GROUP=home "$CREW" reap) || fail "#7 reap"
case "$out" in *"skip   dddd4444 chat: fresh"*) ;; *) fail "#7 fresh not skipped: $out" ;; esac
rm "$TMP/dot/f"
out=$(ORCH_GROUP=home "$CREW" reap) || fail "#7 reap2"
case "$out" in *"closed dddd4444 chat (session sid-d)"*) ;; *) fail "#7 not closed: $out" ;; esac

# 8: resume closes the worker and starts its session again with Greg's answer, keeping model and task
ORCH_GROUP=home "$CREW" add dddd opus walk widget >/dev/null || fail "#8 add"
out=$(ORCH_GROUP=home "$CREW" resume dddd 'Greg: 1 = deploy') || fail "#8 resume: $out"
grep -q -- "--name walk -s dotfiles --workspace 5 --cwd $TMP/dot --grants read,write --model opus --prompt Greg: 1 = deploy -- --resume sid-d" "$TMP/start.args" || fail "#8 args: $(cat "$TMP/start.args")"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'"opus"$'\t'"walk widget$" "$CREW_ROOT/home/crew.tsv" || fail "#8 row"
grep -q "^dddd4444" "$CREW_ROOT/home/crew.tsv" && fail "#8 old row kept"

# 9: away (auto mode) and tuios refuses the wider mode: one retry without it, model kept, worker restored
ORCH_GROUP=home "$CREW" add dddd sonnet walk widget >/dev/null || fail "#9 add"
: > "$TMP/start.args"
out=$(GREG_STATE=away REFUSE_MODE=1 ORCH_GROUP=home "$CREW" resume dddd 'Greg: 2') || fail "#9 resume: $out"
[ "$(wc -l < "$TMP/start.args" | tr -d ' ')" = 2 ] || fail "#9 want 2 start calls: $(cat "$TMP/start.args")"
sed -n 1p "$TMP/start.args" | grep -q -- "--permission-mode auto" || fail "#9 first try without mode"
sed -n 2p "$TMP/start.args" | grep -q -- "--permission-mode" && fail "#9 retry kept the mode"
sed -n 2p "$TMP/start.args" | grep -q -- "--model sonnet" || fail "#9 retry lost the model"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'"sonnet"$'\t'"walk widget$" "$CREW_ROOT/home/crew.tsv" || fail "#9 row"

echo PASS
