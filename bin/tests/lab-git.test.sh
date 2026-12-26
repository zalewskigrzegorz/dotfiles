#!/usr/bin/env bash
# Tests for bin/lab-git: only branches lab/<topic>, never main, no hooks, no secrets. Real git, a bare origin in a temp folder.
set -u
SCRIPT="$(cd "$(dirname "$0")" && pwd)/../lab-git"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
export HOME="$TMP/home" GIT_CONFIG_NOSYSTEM=1; mkdir -p "$HOME/Code"
git config --global user.name t; git config --global user.email t@example.invalid; git config --global init.defaultBranch main
git init -q --bare "$TMP/origin"; git clone -q "$TMP/origin" "$HOME/Code/home-lab" 2> /dev/null; cd "$HOME/Code/home-lab" || exit 1
echo one > a; git add a; git commit -qm one; git push -q origin main; main=$(git rev-parse main)
printf '#!/bin/sh\ntouch "%s/ran"\n' "$TMP" | tee .git/hooks/pre-commit .git/hooks/pre-push > .git/hooks/post-checkout; chmod +x .git/hooks/*

echo two > a
"$SCRIPT" commit "x" 2> /dev/null && fail "a commit on main"
"$SCRIPT" push 2> /dev/null && fail "a push of main"
"$SCRIPT" start fix-x 2> /dev/null && fail "start with changes lying around"
git checkout -q -- a
for n in "" ../x "a b" -f X "a..b" "x/y"; do "$SCRIPT" start "$n" 2> /dev/null && fail "topic '$n'"; done
rm -f "$TMP/ran"
"$SCRIPT" start fix-x > /dev/null || fail start
[ "$(git branch --show-current)" = lab/fix-x ] || fail "branch: $(git branch --show-current)"
echo two > a; echo new > b
"$SCRIPT" status | grep -q "lab/fix-x" || fail status
"$SCRIPT" diff | grep -q "+two" || fail diff
"$SCRIPT" commit "fix(a): two" > /dev/null || fail commit
[ "$(git show --stat --format= | grep -c '|')" = 2 ] || fail "commit: new files too"
"$SCRIPT" log | grep -q "fix(a): two" || fail log
"$SCRIPT" push > /dev/null 2>&1 || fail push
[ "$(git -C "$TMP/origin" rev-parse lab/fix-x)" = "$(git rev-parse HEAD)" ] || fail "the branch is not on origin"
[ "$(git -C "$TMP/origin" rev-parse main)" = "$main" ] || fail "main moved"
[ ! -e "$TMP/ran" ] || fail "a hook ran: code of the repo"
for f in .env services/x/.env.local secrets.yaml tls.key .github/workflows/x.yml; do
  mkdir -p "$(dirname "$f")"; echo x > "$f"; "$SCRIPT" commit "x" 2> /dev/null && fail "committed $f"; rm -f "$f"
done
git diff --cached --quiet || fail "a refused commit leaves files staged"
"$SCRIPT" push main 2> /dev/null && fail "push takes no arguments"; "$SCRIPT" push --force 2> /dev/null && fail "push --force"
"$SCRIPT" diff --no-index a b 2> /dev/null && fail "diff takes no arguments"
git switch -q main; git push -q origin :lab/fix-x 2> /dev/null; "$SCRIPT" push 2> /dev/null && fail "push from main"
git switch -q --detach; "$SCRIPT" push 2> /dev/null && fail "push of a detached head"
"$SCRIPT" 2> /dev/null && fail "no command"; "$SCRIPT" reset 2> /dev/null && fail "reset"
echo PASS
