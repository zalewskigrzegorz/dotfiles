#!/usr/bin/env bash
# Tests for scripts/crew: one crew file per orchestrator group, its verdicts and its board cards.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CREW="$HERE/crew"
REPO=$(cd "$HERE/../../.." && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin" "$TMP/Org/mono" "$TMP/dot"
export WORK_MONOREPO_DIR="$TMP/Org/mono" WORK_GITHUB_ORG_LOWER=acme ORCH_GROUP_ROOTS="home=$TMP/dot"
export CREW_ROOT="$TMP/state" ORCH_STATE="$TMP/registry" REVIEW_WATCH_DIR="$TMP/rw"
unset CREW_FILE ORCH_GROUP
# tests 1-13 are about crew.tsv, not cards: keep home card-free here; the board section below unsets this to test the default
export CREW_BOARD_GROUPS=work
cat > "$TMP/bin/tuios" <<EOF
#!/bin/sh
case "\$1" in
  list-agents) jq --arg hide "\$HIDE" 'del(.agents[] | select(.window_id == \$hide))' <<'J'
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
printf '#!/bin/sh\necho "$2" >> "%s"\n[ -z "$RW_FAIL" ] || { echo "gh: HTTP 502"; exit 1; }\necho "${RW:-unsent}"\n' "$TMP/rw.log" > "$TMP/bin/review-watch"; chmod +x "$TMP/bin/review-watch"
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

# 3b: ORCH voice starts no workers
orch-group --register voice v
TUIOS_PANE_ID=v "$CREW" add bbbb sonnet task >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && [ ! -e "$CREW_ROOT/voice" ] || fail "#3b voice has no crew rc=$rc"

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
  ship) printf '%s\n' "\$*" >> "$TMP/ship.log"; [ -z "\$SHIP_FAIL" ] || { echo "ship is refused"; exit 1; } ;;
  task) printf '%s\n' "\$*" >> "$TMP/task.log"
    case "\$2" in
      get) [ -z "\$TASK_GONE" ] || { echo "get-task failed: session x-fix not found."; exit 1; }
           printf '{"id":"t7","stage":"%s","title":"t"}' "\${TASK_STAGE:-doing}" ;;
    esac ;;
esac
EOF
cat > "$TMP/b2/gh" <<'EOF'
#!/bin/sh
# One GraphQL answer, shaped as the query in crew asks for it.
echo call >> "$GH_LOG"
[ -z "$GH_FAIL" ] || { echo "gh: HTTP 502" >&2; exit 1; }
jq -nc --arg s "${PR_STATE:-OPEN}" --arg a "${PR_AUTHOR:-me}" --arg d "$PR_DECISION" --arg b "$PR_BODY" \
  --argjson threads "${PR_THREADS:-[]}" --argjson checks "${PR_CHECKS:-[]}" --argjson comments "${PR_COMMENTS:-[]}" '
  {state: $s, author: {login: $a}, body: $b, reviewDecision: (if $d == "" then null else $d end), mergeStateStatus: "BLOCKED",
   reviews: {nodes: []}, reviewThreads: {nodes: $threads}, comments: {nodes: $comments},
   commits: {nodes: [{commit: {statusCheckRollup: {contexts: {nodes: $checks}}}}]}} as $pr
  | {data: {viewer: {login: "me"}, repository: {parent: null,
      open: {nodes: (if $s == "OPEN" then [$pr] else [] end)},
      closed: {nodes: (if $s == "MERGED" or $s == "CLOSED" then [$pr] else [] end)}}}}'
EOF
export GH_LOG="$TMP/gh.log"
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

# 24: a worker whose window is gone stays in the list as lost, with what its resume needs; only drop removes it
export CREW_BOARD_GROUPS=work
H24="$CREW_ROOT/home/crew.tsv"; : > "$H24"; rm -f "$H24.sids" "$H24.grants"
ORCH_GROUP=home "$CREW" add --grants admin dddd opus walk widget >/dev/null || fail "#24 add"
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" ls) || fail "#24 ls"
case "$out" in *"dddd4444 | - | gone | ctx -% | opus | walk widget | -> lost (resume: sid-d, cwd: $TMP/dot)"*) ;; *) fail "#24 lost not listed: $out" ;; esac
case "$out" in *"0 live, cap 10"*) ;; *) fail "#24 lost counts to the cap: $out" ;; esac
grep -q "^dddd4444" "$H24" || fail "#24 lost row dropped by ls"
[ "$(cut -f4 "$H24.sids")" = lost ] || fail "#24 lost not marked for the statusline: $(cat "$H24.sids")"
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" reap) || fail "#24 reap"
case "$out" in *"skip   dddd4444 walk widget: lost"*) ;; *) fail "#24 reap silent on lost: $out" ;; esac
grep -q "^dddd4444" "$H24" || fail "#24 lost row dropped by reap"
# the window is back (a missed read): an ordinary live row again
out=$(ORCH_GROUP=home "$CREW" ls) || fail "#24 ls back"
case "$out" in *"-> close"*"1 live, cap 10"*) ;; *) fail "#24 not live again: $out" ;; esac
[ -z "$(cut -f4 "$H24.sids")" ] || fail "#24 still marked lost: $(cat "$H24.sids")"
# a live worker is no business of drop
out=$(ORCH_GROUP=home "$CREW" drop dddd 2>&1) && fail "#24 dropped a live worker: $out"
grep -q "^dddd4444" "$H24" || fail "#24 live row dropped"
# add must not register a window that is not there
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" add dddd opus again 2>&1) && fail "#24 added a lost window: $out"
# resume cannot know the workspace of a lost worker: it starts nothing and prints the way back
: > "$TMP/start.args"
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" resume dddd 'Greg: 9' 2>&1) && fail "#24 resumed a lost worker: $out"
case "$out" in *"--resume sid-d"*) ;; *) fail "#24 no way back: $out" ;; esac
[ ! -s "$TMP/start.args" ] || fail "#24 started an agent for a lost worker"
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" drop ddd) || fail "#24 drop: $out"
case "$out" in *"dropped dddd4444 walk widget"*"sid-d"*) ;; *) fail "#24 drop not reported: $out" ;; esac
[ ! -s "$H24" ] && [ ! -s "$H24.sids" ] && [ ! -s "$H24.grants" ] || fail "#24 drop left something"
# ls records a worker added before this file existed; a kept worker can be lost too
printf 'dddd4444\topus\t[keep] walk widget\n' > "$H24"; rm -f "$H24.sids"
ORCH_GROUP=home "$CREW" ls >/dev/null || fail "#24 ls old row"
out=$(HIDE=dddd4444 ORCH_GROUP=home "$CREW" ls) || fail "#24 ls kept lost"
case "$out" in *"-> lost (resume: sid-d"*"0 live, cap 10"*) ;; *) fail "#24 kept lost: $out" ;; esac
unset CREW_BOARD_GROUPS
# drop closes the card, unless another row (the resumed worker) took it over
rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk widget\tdotfiles:t7\n' > "$W"
HIDE=dddd4444 ORCH_GROUP=work "$CREW" drop dddd >/dev/null || fail "#24 drop card"
tlog | grep -q "^task stage t7 done -s dotfiles" || fail "#24 card not closed: $(tlog)"
rm -f "$TMP/task.log"; printf 'dddd4444\topus\twalk\tdotfiles:t7\nbbbb2222\topus\twalk\tdotfiles:t7\n' > "$W"
HIDE=dddd4444 ORCH_GROUP=work "$CREW" drop dddd >/dev/null || fail "#24 drop shared card"
tlog | grep -q "^task stage" && fail "#24 closed a card another worker holds: $(tlog)"
[ "$(cut -f1 "$W")" = bbbb2222 ] || fail "#24 wrong row dropped: $(cat "$W")"
# no agent list (a pane without admin gets null) is not "every window is gone": stop before any verdict
printf 'dddd4444\topus\twalk widget\n' > "$H24"; mkdir -p "$TMP/b3"
printf '#!/bin/sh\necho "{\\"agents\\":null}"\n' > "$TMP/b3/tuios"; chmod +x "$TMP/b3/tuios"
for c in ls "drop dddd" reap; do
  out=$(PATH="$TMP/b3:$PATH" ORCH_GROUP=home "$CREW" $c 2>&1); rc=$?
  [ "$rc" = 2 ] || fail "#24 $c without an agent list rc=$rc: $out"
done
grep -q "^dddd4444" "$H24" || fail "#24 row dropped without an agent list"

# 25: keep does not hide the state: the real verdict stands in brackets, and reap still skips it
export CREW_BOARD_GROUPS=work
say $'Wynik.\n\nCzy zmergować?'
printf 'dddd4444\topus\t[keep] walk\nbbbb2222\topus\tdocs\n' > "$H24"
out=$(ORCH_GROUP=home "$CREW" ls) || fail "#25 ls"
case "$out" in *"-> kept (needs-you: last message asks Greg)"*) ;; *) fail "#25 kept hides the question: $out" ;; esac
case "$out" in *"1 live + 1 kept, cap 10"*) ;; *) fail "#25 footer: $out" ;; esac
rm -f "$TMP/proj/p/sid-d.jsonl"
out=$(ORCH_GROUP=home "$CREW" reap) || fail "#25 reap"
case "$out" in *"skip   dddd4444 [keep] walk: kept (close)"*) ;; *) fail "#25 reap: $out" ;; esac
grep -q "^dddd4444" "$H24" || fail "#25 kept row reaped"

# 26: an open PR of ours says what happens on it, from one gh call; feedback has its own verdict; a failed gh is never a clean PR
prls() { : > "$GH_LOG"; printf 'ffff6666\tsonnet\tpr-fix\n' > "$H24"; HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=home "$CREW" "$@"; }
th() { jq -nc --arg l "$1" --argjson r "$2" '{isResolved: $r, comments: {nodes: [{author: {login: $l}}]}}'; }
out=$(PR_DECISION=REVIEW_REQUIRED PR_THREADS="[$(th me false),$(th bob true)]" \
  PR_CHECKS='[{"name":"lint","conclusion":"FAILURE"},{"context":"e2e","state":"ERROR"},{"name":"ok","conclusion":"SUCCESS"}]' prls ls) || fail "#26 ls"
case "$out" in *"-> pr-open (REVIEW_REQUIRED, 1 thread, BLOCKED, red: e2e lint)"*) ;; *) fail "#26 pr-open note: $out" ;; esac
[ "$(wc -l < "$GH_LOG" | tr -d ' ')" = 1 ] || fail "#26 more than one gh call: $(cat "$GH_LOG")"
# a check re-run green stays in the rollup as FAILURE: only its newest run counts, in any order
out=$(PR_CHECKS='[{"name":"req","conclusion":"SUCCESS","startedAt":"2026-12-18T13:15:29Z"},{"name":"req","conclusion":"FAILURE","startedAt":"2026-12-18T13:13:36Z"},{"name":"lint","conclusion":"FAILURE","startedAt":"2026-12-18T13:10:00Z"}]' prls ls) || fail "#26 ls rerun"
case "$out" in *"-> pr-open (NO_REVIEW, BLOCKED, red: lint)"*) ;; *) fail "#26 re-run check counted as red: $out" ;; esac
out=$(PR_CHECKS='[{"name":"req","conclusion":"SUCCESS","startedAt":"2026-12-18T13:15:29Z"},{"name":"req","conclusion":"FAILURE","startedAt":"2026-12-18T14:00:00Z"}]' prls ls) || fail "#26 ls rerun fail"
case "$out" in *"red: req)"*) ;; *) fail "#26 newest failing run hidden: $out" ;; esac
out=$(PR_THREADS="[$(th bob false),$(th me false)]" prls ls) || fail "#26 ls threads"
case "$out" in *"-> pr-feedback (NO_REVIEW, 2 threads, BLOCKED)"*) ;; *) fail "#26 open thread is no feedback: $out" ;; esac
out=$(PR_DECISION=CHANGES_REQUESTED prls ls) || fail "#26 ls changes"
case "$out" in *"-> pr-feedback (CHANGES_REQUESTED, BLOCKED)"*) ;; *) fail "#26 changes requested is no feedback: $out" ;; esac
out=$(PR_DECISION=CHANGES_REQUESTED prls reap --dry-run) || fail "#26 reap"
case "$out" in *"skip   ffff6666 pr-fix: pr-feedback"*) ;; *) fail "#26 reap: $out" ;; esac
out=$(PR_COMMENTS='[{"author":{"login":"me","__typename":"User"}},{"author":{"login":"bob","__typename":"User"}},{"author":{"login":"ci","__typename":"Bot"}}]' prls ls) || fail "#26 ls comment"
case "$out" in *"-> pr-open (NO_REVIEW, BLOCKED, unanswered comment)"*) ;; *) fail "#26 conversation comment: $out" ;; esac
out=$(PR_COMMENTS='[{"author":{"login":"bob","__typename":"User"}},{"author":{"login":"me","__typename":"User"}}]' prls ls) || fail "#26 ls answered"
case "$out" in *"-> pr-open (NO_REVIEW, BLOCKED)"*) ;; *) fail "#26 answered comment: $out" ;; esac
body=$'<!-- review-policy-v1 -->\r\n### Review required\r\n\r\n- **Human review:** `@acme/team-a` (`rule-a`)\r\n- \xe2\x9c\x85 **Human review:** `@acme/team-b`\r\n- **Check:** `Bot` waiting\r\n\r\n<details>\r\n- **not this**\r\n</details>'
out=$(PR_BODY="$body" prls ls) || fail "#26 ls policy"
case "$out" in *"-> pr-open (NO_REVIEW, BLOCKED, needs Human review: @acme/team-a; Check: Bot waiting)"*) ;; *) fail "#26 policy block: $out" ;; esac
out=$(PR_AUTHOR=bob PR_DECISION=CHANGES_REQUESTED prls ls) || fail "#26 ls foreign"
case "$out" in *"-> awaits-greg (review not submitted)"*) ;; *) fail "#26 someone else's PR: $out" ;; esac
out=$(RW="watching 1 of 3 comments open" PR_AUTHOR=bob prls reap) || fail "#26 reap watching"
case "$out" in *"skip   ffff6666 pr-fix: watching (1 of 3 comments open)"*) ;; *) fail "#26 a watched review was not kept: $out" ;; esac
out=$(RW="over approved" PR_AUTHOR=bob prls reap --dry-run) || fail "#26 reap approved"
case "$out" in *"would remove ffff6666 pr-fix"*) ;; *) fail "#26 an approved review stays: $out" ;; esac
out=$(RW_FAIL=1 PR_AUTHOR=bob prls reap) || fail "#26 reap review unknown"
case "$out" in *"skip   ffff6666 pr-fix: pr-unknown"*) ;; *) fail "#26 reaped without knowing the review: $out" ;; esac
out=$(GH_FAIL=1 prls ls) || fail "#26 ls gh fail"
case "$out" in *"-> pr-unknown (pr: not checked"*) ;; *) fail "#26 gh failure: $out" ;; esac
out=$(GH_FAIL=1 prls reap) || fail "#26 reap gh fail"
case "$out" in *"skip   ffff6666 pr-fix: pr-unknown"*) ;; *) fail "#26 reaped without knowing the PR: $out" ;; esac
out=$(PR_STATE=NONE prls reap --dry-run) || fail "#26 reap none"
case "$out" in *"would remove ffff6666 pr-fix (PR none)"*) ;; *) fail "#26 no PR: $out" ;; esac

# 27: ls asks tuios to read the PR of a worktree worker with a card, so the card moves on; a moved card, a shared checkout and a board switched off ask nothing
unset CREW_BOARD_GROUPS
shipls() { rm -f "$TMP/ship.log"; printf 'ffff6666\tsonnet\tpr-fix\tx-fix:t7\n' > "$W"; HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=work "$CREW" ls 2>&1; }
out=$(shipls) || fail "#27 ls"
[ "$(cat "$TMP/ship.log" 2>/dev/null)" = "ship status -s x-fix -w ffff6666 --refresh" ] || fail "#27 no refresh: $(cat "$TMP/ship.log" 2>&1)"
for st in shipped done; do
  TASK_STAGE=$st shipls >/dev/null || fail "#27 ls $st"
  [ ! -e "$TMP/ship.log" ] || fail "#27 refreshed a $st card"
done
CREW_BOARD_GROUPS= shipls >/dev/null || fail "#27 ls board off"
[ ! -e "$TMP/ship.log" ] || fail "#27 refreshed with the board off"
out=$(SHIP_FAIL=1 shipls) || fail "#27 ls ship fail: $out"
case "$out" in *"warning: board: ship status x-fix:t7"*) ;; *) fail "#27 no warning: $out" ;; esac
case "$out" in *"ffff6666 | x-fix"*"1 live, cap 10"*) ;; *) fail "#27 a failed refresh broke ls: $out" ;; esac
# the same worker seen outside ~/Code/tree (a shared checkout) asks nothing
rm -f "$TMP/ship.log"; printf 'ffff6666\tsonnet\tpr-fix\tx-fix:t7\n' > "$W"
HOME="$TMP" PATH="$TMP/b2:$PATH" ORCH_GROUP=work "$CREW" ls >/dev/null 2>&1 || fail "#27 ls shared checkout"
[ ! -e "$TMP/ship.log" ] || fail "#27 refreshed a worker outside ~/Code/tree"

# 28: the cap is 10 for every group; CREW_CAP still overrides it
: > "$H24"
out=$(CREW_BOARD_GROUPS= ORCH_GROUP=home "$CREW" add dddd opus walk) || fail "#28 add"
case "$out" in *"[1 live, cap 10]"*) ;; *) fail "#28 default cap: $out" ;; esac
out=$(CREW_CAP=3 CREW_BOARD_GROUPS= ORCH_GROUP=home "$CREW" ls) || fail "#28 ls"
case "$out" in *"1 live, cap 3"*) ;; *) fail "#28 CREW_CAP ignored: $out" ;; esac

# 29: an empty id is no prefix: with one window open it would match that window
: > "$H24"
out=$(HOME="$H" PATH="$TMP/b2:$PATH" ORCH_GROUP=home "$CREW" add '' sonnet task 2>&1) && fail "#29 an empty id registered a window: $out"
[ ! -s "$H24" ] || fail "#29 row written for an empty id: $(cat "$H24")"

# 30: a review session without a worktree stays while review-watch watches its PR, and does not use up the cap
mkdir -p "$TMP/b3" "$REVIEW_WATCH_DIR"; git -C "$TMP/dot" remote set-url origin git@github.com:acme/mono.git
cat > "$TMP/b3/tuios" <<EOF
#!/bin/sh
case "\$1" in
  list-agents) echo '{"agents":[{"session":"mono-review-12","window_id":"abab7777","state":"done","cwd":"$TMP/dot","agent_session_id":"sid-r"}]}' ;;
  list-windows) echo '{"windows":[]}' ;;
  *) echo '{}' ;;
esac
EOF
chmod +x "$TMP/b3/tuios"; : > "$TMP/rw.log"
rv() { printf 'abab7777\topus\treview\n' > "$H24"; CREW_BOARD_GROUPS= PATH="$TMP/b3:$PATH" ORCH_GROUP=home "$CREW" "$@"; }
out=$(RW="watching waiting for the author" rv reap) || fail "#30 reap"
case "$out" in *"skip   abab7777 review: watching (waiting for the author)"*) ;; *) fail "#30 watched window closed: $out" ;; esac
grep -qx 'acme/mono#12' "$TMP/rw.log" || fail "#30 asked about the wrong PR: $(cat "$TMP/rw.log")"
for r in approved merged closed stopped; do
  out=$(RW="over $r" rv reap --dry-run) || fail "#30 reap $r"
  case "$out" in *"would close abab7777"*) ;; *) fail "#30 $r: $out" ;; esac
done
case "$(rv ls)" in *"1 live, cap 10"*) ;; *) fail "#30 not live before it is watched" ;; esac
echo '{"prs":{"acme/mono#12":{"window":"abab7777"}}}' > "$REVIEW_WATCH_DIR/state.json"
case "$(RW="watching x" rv ls)" in *"0 live, cap 10"*) ;; *) fail "#30 a watched window counts towards the cap" ;; esac

echo PASS
