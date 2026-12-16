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
# tests 1-13 are about crew.tsv, not cards: keep home card-free here; the board section below unsets this to test the default
export CREW_BOARD_GROUPS=work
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
  task) printf '%s\n' "\$*" >> "$TMP/task.log"
    [ -z "\$TASK_FAIL" ] || { echo "task is refused: no task grant"; exit 1; }
    tsess=dotfiles; twin=""; prev=""
    for a in "\$@"; do case "\$prev" in -s) tsess="\$a" ;; -w) twin="\$a" ;; esac; prev="\$a"; done
    case "\$2" in
      add) printf '{"id":"t7","session":"%s","success":true}' "\$tsess" ;;
      claim) # like tuios: the pane must live in the card's session
        case "\$twin" in aaaa*) ws=mono-feat ;; bbbb*|dddd*) ws=dotfiles ;; *) ws="\$tsess" ;; esac
        [ "\$ws" = "\$tsess" ] || { echo "claim-task failed: no window found matching \"\$twin\"."; exit 1; } ;;
      rm) [ -z "\$TASK_RM_FAIL" ] || { echo "rm refused"; exit 1; } ;;
      get) printf '{"id":"t7","stage":"%s","title":"the todo title"}' "\${TASK_STAGE:-doing}" ;;
    esac ;;
  start-agent) printf '%s\n' "\$*" >> "$TMP/start.args"
    case "\$*" in *"--grants admin"*) [ -z "\$REFUSE_GRANTS" ] || { echo "start-agent is refused: a pane can never give more grants than it holds"; exit 1; } ;; esac
    case "\$*" in *--permission-mode*) [ -z "\$REFUSE_MODE" ] || { echo "start-agent is refused: the new agent asks for permission mode auto, wider than the agent that starts it"; exit 1; } ;; esac
    echo "Pane eeee5555-0000-4000-8000-000000000000" ;;
esac
EOF
chmod +x "$TMP/bin/tuios"
printf '#!/bin/sh\necho "${GREG_STATE:-mac-active}"\n' > "$TMP/bin/greg-where"; chmod +x "$TMP/bin/greg-where"
export PATH="$TMP/bin:$REPO/bin:$PATH" CLAUDE_PROJECTS="$TMP/proj"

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
grep -q -- "--name walk -s dotfiles --workspace 5 --cwd $TMP/dot --grants admin --model opus --prompt Greg: 1 = deploy -- --resume sid-d" "$TMP/start.args" || fail "#8 args: $(cat "$TMP/start.args")"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'"opus"$'\t'"walk widget$" "$CREW_ROOT/home/crew.tsv" || fail "#8 row"
grep -q "^dddd4444" "$CREW_ROOT/home/crew.tsv" && fail "#8 old row kept"
# 8b: no recorded grants = admin by default, recorded for the next resume; an explicit narrower value wins and stays recorded
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'admin$ "$CREW_ROOT/home/crew.tsv.grants" || fail "#8b default admin not recorded"
: > "$CREW_ROOT/home/crew.tsv"; rm -f "$CREW_ROOT/home/crew.tsv.grants"; : > "$TMP/start.args"
ORCH_GROUP=home "$CREW" add --grants read,write dddd opus walk widget >/dev/null || fail "#8b add"
ORCH_GROUP=home "$CREW" resume dddd 'Greg: 2' >/dev/null || fail "#8b resume"
grep -q -- "--grants read,write --model opus" "$TMP/start.args" || fail "#8b narrow lost: $(cat "$TMP/start.args")"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'read,write$ "$CREW_ROOT/home/crew.tsv.grants" || fail "#8b narrow not recorded"

# 9: away (auto mode) and tuios refuses the wider mode: one retry without it, model kept, worker restored
ORCH_GROUP=home "$CREW" add dddd sonnet walk widget >/dev/null || fail "#9 add"
: > "$TMP/start.args"
out=$(GREG_STATE=away REFUSE_MODE=1 ORCH_GROUP=home "$CREW" resume dddd 'Greg: 2') || fail "#9 resume: $out"
[ "$(wc -l < "$TMP/start.args" | tr -d ' ')" = 2 ] || fail "#9 want 2 start calls: $(cat "$TMP/start.args")"
sed -n 1p "$TMP/start.args" | grep -q -- "--permission-mode auto" || fail "#9 first try without mode"
sed -n 2p "$TMP/start.args" | grep -q -- "--permission-mode" && fail "#9 retry kept the mode"
sed -n 2p "$TMP/start.args" | grep -q -- "--model sonnet" || fail "#9 retry lost the model"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'"sonnet"$'\t'"walk widget$" "$CREW_ROOT/home/crew.tsv" || fail "#9 row"

# 10: a worker whose last message asks Greg is needs-you, never reaped (done != finished)
mkdir -p "$TMP/proj/p"
say() { jq -nc --arg t "$1" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}' > "$TMP/proj/p/sid-d.jsonl"; }
for msg in $'Gotowe.\n\nNapisz kk, dam popup' $'Wynik.\n\nCzy zmergować **to**?' $'Wynik.\n❓ **(1) który plik?**\nkoniec' 'kk'; do
  say "$msg"; : > "$CREW_ROOT/home/crew.tsv"
  ORCH_GROUP=home "$CREW" add dddd sonnet chat >/dev/null || fail "#10 add"
  out=$(ORCH_GROUP=home "$CREW" reap --dry-run) || fail "#10 reap"
  case "$out" in *"skip   dddd4444 chat: needs-you"*) ;; *) fail "#10 not needs-you for [$msg]: $out" ;; esac
done
say $'Zrobione, kk niepotrzebne.\n\nPR otwarty, testy zielone.'
out=$(ORCH_GROUP=home "$CREW" reap --dry-run) || fail "#10 reap done"
case "$out" in *"would close dddd4444"*) ;; *) fail "#10 finished worker not closable: $out" ;; esac
rm -f "$TMP/proj/p/sid-d.jsonl"

# 11: resume carries the grants recorded at crew add, and moves them to the new pane
: > "$CREW_ROOT/home/crew.tsv"; rm -f "$CREW_ROOT/home/crew.tsv.grants"; : > "$TMP/start.args"
ORCH_GROUP=home "$CREW" add --grants admin dddd opus walk widget >/dev/null || fail "#11 add"
[ "$(cat "$CREW_ROOT/home/crew.tsv")" = "$(grep "^dddd4444" "$CREW_ROOT/home/crew.tsv")" ] || fail "#11 row"
ORCH_GROUP=home "$CREW" resume dddd 'Greg: 3' >/dev/null || fail "#11 resume"
grep -q -- "--grants admin --model opus" "$TMP/start.args" || fail "#11 grants lost: $(cat "$TMP/start.args")"
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'admin$ "$CREW_ROOT/home/crew.tsv.grants" || fail "#11 grants not moved"
grep -q "^dddd4444" "$CREW_ROOT/home/crew.tsv.grants" && fail "#11 old grants kept"

# 12: the lead may hold less than the worker did: resume falls back to read,write instead of losing the worker
ORCH_GROUP=home "$CREW" add --grants admin dddd opus walk widget >/dev/null || fail "#12 add"
: > "$TMP/start.args"
out=$(REFUSE_GRANTS=1 ORCH_GROUP=home "$CREW" resume dddd 'Greg: 4' 2>&1) || fail "#12 resume: $out"
sed -n 2p "$TMP/start.args" | grep -q -- "--grants read,write" || fail "#12 fallback: $(cat "$TMP/start.args")"
case "$out" in *"could not give admin"*) ;; *) fail "#12 no warning: $out" ;; esac
grep -q "^eeee5555-0000-4000-8000-000000000000"$'\t'admin$ "$CREW_ROOT/home/crew.tsv.grants" || fail "#12 admin not kept for the next try"

# 13: reap skips a worker whose own PR is still open (it babysits to merge), removes it once the PR is merged
H="$TMP/h"; WT="$H/Code/tree/wt-x/fix"; mkdir -p "$WT" "$TMP/b2" "$TMP/b3"
git init -q --bare "$TMP/remote.git" && git clone -q "$TMP/remote.git" "$WT" 2>/dev/null &&
  git -C "$WT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m i && git -C "$WT" push -q -u origin HEAD 2>/dev/null || fail "#13 git"
cat > "$TMP/b2/tuios" <<EOF
#!/bin/sh
case "\$1" in
  list-agents) echo '{"agents":[{"session":"x-fix","window_id":"ffff6666","state":"idle","cwd":"$WT","agent_session_id":"sid-f"}]}' ;;
  task) printf '%s\n' "\$*" >> "$TMP/task.log"
    case "\$2" in
      get) [ -z "\$TASK_GONE" ] || { echo "get-task failed: session x-fix not found."; exit 1; }
           printf '{"id":"t7","stage":"doing","title":"t"}' ;;
    esac ;;
esac
EOF
cat > "$TMP/b2/gh" <<'EOF'
#!/bin/sh
case "$1" in
  api) echo me ;;
  pr) echo "{\"state\":\"${PR_STATE:-OPEN}\",\"author\":{\"login\":\"${PR_AUTHOR:-me}\"},\"reviews\":[]}" ;;
esac
EOF
printf '#!/bin/sh\nexit ${WCTL_RC:-0}\n' > "$TMP/b2/workctl"
chmod +x "$TMP/b2/tuios" "$TMP/b2/gh" "$TMP/b2/workctl"
: > "$CREW_ROOT/home/crew.tsv"
HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=home "$CREW" add ffff sonnet pr-fix >/dev/null || fail "#13 add"
out=$(HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=home "$CREW" reap --dry-run) || fail "#13 reap"
case "$out" in *"skip   ffff6666 pr-fix: pr-open"*) ;; *) fail "#13 open own PR not skipped: $out" ;; esac
out=$(PR_STATE=MERGED HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=home "$CREW" reap --dry-run) || fail "#13 reap merged"
case "$out" in *"would remove ffff6666 pr-fix"*) ;; *) fail "#13 merged PR not removable: $out" ;; esac

# --- board cards (default groups work, gzyms, home): tuios task cards as a view of the crew ---
unset CREW_BOARD_GROUPS
git -C "$TMP/dot" remote add origin https://example.invalid/acme/dot.git
tlog() { cat "$TMP/task.log" 2>/dev/null; }
W="$CREW_ROOT/work/crew.tsv"; mkdir -p "$CREW_ROOT/work"
TAB=$'\t'

# 14: a group that is not switched on makes no card call at all: add, keep, reap, resume
export CREW_BOARD_GROUPS="work gzyms"
rm -f "$TMP/task.log"; : > "$CREW_ROOT/home/crew.tsv"
ORCH_GROUP=home "$CREW" add dddd opus walk widget >/dev/null || fail "#14 add"
ORCH_GROUP=home "$CREW" keep dddd >/dev/null || fail "#14 keep"
ORCH_GROUP=home "$CREW" resume dddd 'Greg: 5' >/dev/null || fail "#14 resume"
: > "$CREW_ROOT/home/crew.tsv"
ORCH_GROUP=home "$CREW" add dddd opus walk widget >/dev/null || fail "#14 add2"
ORCH_GROUP=home "$CREW" reap >/dev/null || fail "#14 reap"
[ ! -e "$TMP/task.log" ] || fail "#14 card call from a disabled group: $(tlog)"
# the switch: an empty CREW_BOARD_GROUPS turns even work off
: > "$CREW_ROOT/work/crew.tsv"
CREW_BOARD_GROUPS= ORCH_GROUP=work "$CREW" add dddd opus walk widget >/dev/null || fail "#14 switch off"
[ ! -e "$TMP/task.log" ] || fail "#14 switch off still calls: $(tlog)"
# the default: work, gzyms and home all get a card, and every card is --ask-first
unset CREW_BOARD_GROUPS
for g in work gzyms home; do
  rm -f "$TMP/task.log"; mkdir -p "$CREW_ROOT/$g"; : > "$CREW_ROOT/$g/crew.tsv"
  ORCH_GROUP=$g "$CREW" add dddd opus walk widget >/dev/null || fail "#14 default add $g"
  tlog | grep -q "^task add .*--ask-first" || fail "#14 default: no ask-first card for $g: $(tlog)"
  [ "$(tlog | grep -c '^task add')" = "$(tlog | grep '^task add' | grep -c -- '--ask-first')" ] || fail "#14 default: $g add without ask-first"
  tlog | grep -q -e 'dispatch' -e 'set-mode' && fail "#14 default: $g touched a dispatch mode: $(tlog)"
done

# 15: add in group work makes an --ask-first card for the worker's repository, claims it for the window, keeps the id on the row
rm -f "$TMP/task.log"; : > "$W"
out=$(ORCH_GROUP=work "$CREW" add dddd opus walk widget) || fail "#15 add"
tlog | grep -q "^task add .*--ask-first" || fail "#15 no ask-first card: $(tlog)"
tlog | grep -q -- "--project https://example.invalid/acme/dot.git" || fail "#15 project: $(tlog)"
tlog | grep -q -- "-s dotfiles" || fail "#15 session: $(tlog)"
tlog | grep -q "^task claim t7 -s dotfiles -w dddd4444" || fail "#15 claim: $(tlog)"
[ "$(tlog | grep -c '^task add')" = "$(tlog | grep '^task add' | grep -c -- '--ask-first')" ] || fail "#15 an add without ask-first"
[ "$(cut -f4 "$W")" = dotfiles:t7 ] || fail "#15 card not on the row: $(cat "$W")"
case "$out" in *"card dotfiles:t7"*) ;; *) fail "#15 card not reported: $out" ;; esac

# 16: a row without a card id keeps working: ls, keep, reap make no card call
rm -f "$TMP/task.log"
printf 'dddd4444\topus\twalk widget\n' > "$W"
ORCH_GROUP=work "$CREW" ls >/dev/null || fail "#16 ls"
ORCH_GROUP=work "$CREW" keep dddd >/dev/null || fail "#16 keep"
grep -q "^dddd4444$TAB"opus"$TAB"'\[keep\] walk widget$' "$W" || fail "#16 keep row: $(cat "$W")"
printf 'dddd4444\topus\twalk widget\n' > "$W"
out=$(ORCH_GROUP=work "$CREW" reap) || fail "#16 reap"
case "$out" in *"closed dddd4444"*) ;; *) fail "#16 not closed: $out" ;; esac
[ ! -e "$TMP/task.log" ] || fail "#16 card call for a row without card: $(tlog)"

# 17: keep holds the card id, reap closes the card unless tuios already moved it to shipped or done
printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
ORCH_GROUP=work "$CREW" keep dddd >/dev/null || fail "#17 keep"
[ "$(cut -f4 "$W")" = dotfiles:t7 ] || fail "#17 keep lost the card: $(cat "$W")"
for st in doing review; do
  rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
  TASK_STAGE=$st ORCH_GROUP=work "$CREW" reap >/dev/null || fail "#17 reap $st"
  tlog | grep -q "^task stage t7 done -s dotfiles" || fail "#17 card not closed from $st: $(tlog)"
done
for st in shipped done; do
  rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
  TASK_STAGE=$st ORCH_GROUP=work "$CREW" reap >/dev/null || fail "#17 reap $st"
  tlog | grep -q "^task stage" && fail "#17 moved a $st card: $(tlog)"
done

# 18: resume gives the card to the new window and keeps it on the new row
rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
ORCH_GROUP=work "$CREW" resume dddd 'Greg: 6' >/dev/null || fail "#18 resume"
tlog | grep -q "^task claim t7 -s dotfiles -w eeee5555-0000-4000-8000-000000000000" || fail "#18 claim: $(tlog)"
[ "$(cut -f4 "$W")" = dotfiles:t7 ] || fail "#18 card not on the new row: $(cat "$W")"

# 19: a card failure never breaks add, reap or resume: one warning, the crew row is still written and closed
rm -f "$TMP/task.log"; : > "$W"
out=$(TASK_FAIL=1 ORCH_GROUP=work "$CREW" add dddd opus walk widget 2>&1) || fail "#19 add: $out"
case "$out" in *"warning: board"*) ;; *) fail "#19 no warning: $out" ;; esac
[ "$(cat "$W")" = "dddd4444$TAB"opus"$TAB"'walk widget' ] || fail "#19 row: $(cat "$W")"
printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
out=$(TASK_FAIL=1 ORCH_GROUP=work "$CREW" resume dddd 'Greg: 7' 2>&1) || fail "#19 resume: $out"
printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
out=$(TASK_FAIL=1 ORCH_GROUP=work "$CREW" reap 2>&1) || fail "#19 reap: $out"
case "$out" in *"closed dddd4444"*) ;; *) fail "#19 not closed: $out" ;; esac

# 20: crew todo puts a not-started task on the board in todo, and add --card takes that card over instead of making a second
rm -f "$TMP/task.log"; : > "$W"
out=$(cd "$TMP/dot" && ORCH_GROUP=work "$CREW" todo write the docs) || fail "#20 todo: $out"
tlog | grep -q "^task add .*--ask-first" || fail "#20 todo card: $(tlog)"
tlog | grep -q -- "--stage" && fail "#20 todo set a stage: $(tlog)"
case "$out" in *"card dotfiles:t7"*) ;; *) fail "#20 todo prints no card: $out" ;; esac
rm -f "$TMP/task.log"
ORCH_GROUP=work "$CREW" add --card dotfiles:t7 dddd opus walk docs >/dev/null || fail "#20 take over"
tlog | grep -q "^task add" && fail "#20 second card made: $(tlog)"
tlog | grep -q "^task claim t7 -s dotfiles -w dddd4444" || fail "#20 claim: $(tlog)"
[ "$(cut -f4 "$W")" = dotfiles:t7 ] || fail "#20 row: $(cat "$W")"
rm -f "$TMP/task.log"
(cd "$TMP/dot" && CREW_BOARD_GROUPS="work gzyms" ORCH_GROUP=home "$CREW" todo nope) >/dev/null 2>&1
[ ! -e "$TMP/task.log" ] || fail "#20 todo in a disabled group: $(tlog)"

# 21: --card from a session other than the worker's: tuios claims only for a pane of the card's own session,
# so the card is remade in the worker's session (same title), claimed there, and the old Todo card removed
git -C "$TMP/Org/mono" init -q && git -C "$TMP/Org/mono" remote add origin https://example.invalid/acme/mono.git || fail "#21 git"
rm -f "$TMP/task.log"; : > "$W"
out=$(ORCH_GROUP=work "$CREW" add --card dotfiles:t7 aaaa opus fix docs 2>&1) || fail "#21 add: $out"
case "$out" in *warning*) fail "#21 warned: $out" ;; esac
tlog | grep -q "^task add .*-s mono-feat .*the todo title" || fail "#21 no card in the worker session: $(tlog)"
tlog | grep -q "^task claim t7 -s mono-feat -w aaaa1111" || fail "#21 claim: $(tlog)"
tlog | grep -q "^task claim t7 -s dotfiles" && fail "#21 claimed in the lead's session: $(tlog)"
tlog | grep -q "^task rm t7 -s dotfiles" || fail "#21 old card not removed: $(tlog)"
[ "$(cut -f4 "$W")" = mono-feat:t7 ] || fail "#21 row: $(cat "$W")"
# the old card stays when the new one cannot be made (nothing holds the work then, but nothing is lost)
rm -f "$TMP/task.log"; : > "$W"
out=$(TASK_FAIL=1 ORCH_GROUP=work "$CREW" add --card dotfiles:t7 aaaa opus fix docs 2>&1) || fail "#21 add fail: $out"
tlog | grep -q "^task rm" && fail "#21 removed the old card without a new one: $(tlog)"
[ -z "$(cut -f4 "$W")" ] || fail "#21 row kept a card nobody holds: $(cat "$W")"
# a refused rm only warns; the row takes the new card
rm -f "$TMP/task.log"; : > "$W"
out=$(TASK_RM_FAIL=1 ORCH_GROUP=work "$CREW" add --card dotfiles:t7 aaaa opus fix docs 2>&1) || fail "#21 add rm fail: $out"
case "$out" in *"warning: board"*) ;; *) fail "#21 no warning on refused rm: $out" ;; esac
[ "$(cut -f4 "$W")" = mono-feat:t7 ] || fail "#21 row after refused rm: $(cat "$W")"

# 22: keep leaves the worker's grants alone, and a re-add (no --grants) keeps grants, the [keep] mark and the card
G="$CREW_ROOT/home/crew.tsv.grants"
export CREW_BOARD_GROUPS=work
: > "$CREW_ROOT/home/crew.tsv"; rm -f "$G"; : > "$TMP/start.args"
ORCH_GROUP=home "$CREW" add --grants admin dddd opus walk widget >/dev/null || fail "#22 add"
ORCH_GROUP=home "$CREW" keep dddd >/dev/null || fail "#22 keep"
grep -q "^dddd4444$TAB"admin$ "$G" || fail "#22 keep dropped the grants: $(cat "$G" 2>&1)"
ORCH_GROUP=home "$CREW" resume dddd 'Greg: 8' >/dev/null || fail "#22 resume"
grep -q -- "--grants admin" "$TMP/start.args" || fail "#22 kept worker resumed without admin: $(cat "$TMP/start.args")"
: > "$CREW_ROOT/home/crew.tsv"; : > "$G"
ORCH_GROUP=home "$CREW" add --grants admin dddd opus walk widget >/dev/null || fail "#22 add2"
ORCH_GROUP=home "$CREW" keep dddd >/dev/null || fail "#22 keep2"
ORCH_GROUP=home "$CREW" add dddd opus walk widget again >/dev/null || fail "#22 re-add"
grep -q "^dddd4444$TAB"admin$ "$G" || fail "#22 re-add dropped the grants: $(cat "$G")"
grep -q "^dddd4444$TAB"opus"$TAB"'\[keep\] walk widget again$' "$CREW_ROOT/home/crew.tsv" || fail "#22 re-add lost the keep mark: $(cat "$CREW_ROOT/home/crew.tsv")"
ORCH_GROUP=home "$CREW" add --grants read,write dddd opus walk widget >/dev/null || fail "#22 re-add with grants"
grep -q "^dddd4444$TAB"read,write$ "$G" || fail "#22 explicit grants not taken: $(cat "$G")"
[ "$(grep -c '^dddd4444' "$G")" = 1 ] || fail "#22 grants row duplicated: $(cat "$G")"
unset CREW_BOARD_GROUPS
# a re-add takes over the worker's existing card, it does not make a second one
rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
ORCH_GROUP=work "$CREW" add dddd opus walk widget again >/dev/null || fail "#22 re-add card"
tlog | grep -q "^task add" && fail "#22 re-add made a second card: $(tlog)"
[ "$(cut -f4 "$W")" = dotfiles:t7 ] || fail "#22 re-add lost the card: $(cat "$W")"

# 23: reap of a workctl worker: workctl rm kills the card's session, so the card is gone with it: no warning.
# A refused removal touches no card and keeps the row.
rm -f "$TMP/task.log"; printf 'ffff6666\tsonnet\tpr-fix\tx-fix:t7\n' > "$W"
out=$(TASK_GONE=1 PR_STATE=MERGED HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=work "$CREW" reap 2>&1) || fail "#23 reap: $out"
case "$out" in *"removed ffff6666"*) ;; *) fail "#23 not removed: $out" ;; esac
case "$out" in *warning*) fail "#23 warning for a card that went with its session: $out" ;; esac
[ ! -s "$W" ] || fail "#23 row kept: $(cat "$W")"
rm -f "$TMP/task.log"; printf 'ffff6666\tsonnet\tpr-fix\tx-fix:t7\n' > "$W"
out=$(WCTL_RC=1 PR_STATE=MERGED HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=work "$CREW" reap 2>&1) || fail "#23 reap refused: $out"
case "$out" in *"workctl rm"*failed*) ;; *) fail "#23 refusal not reported: $out" ;; esac
[ ! -e "$TMP/task.log" ] || fail "#23 touched a card after a refused removal: $(tlog)"
grep -q "^ffff6666" "$W" || fail "#23 row dropped after a refused removal"
# the session survives (a plain close): the card ends in done
rm -f "$TMP/task.log"; printf 'ffff6666\tsonnet\tpr-fix\tx-fix:t7\n' > "$W"
out=$(PR_STATE=MERGED HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=work "$CREW" reap 2>&1) || fail "#23 reap alive: $out"
tlog | grep -q "^task stage t7 done -s x-fix" || fail "#23 live-session card not closed: $(tlog)"

echo PASS
