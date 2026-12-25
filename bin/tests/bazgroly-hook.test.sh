#!/usr/bin/env bash
# Tests for the bazgroly Stop hook: a blocked commit must show in the session, a good one stays silent.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/../../dot_claude/hooks/executable_bazgroly.sh"
fail() { echo "FAIL $*"; exit 1; }
export HOME=$(mktemp -d) GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
R="$HOME/Code/personal/bazgroly"
mkdir -p "$HOME/.claude"
git init -q --bare -b master "$HOME/origin.git"
git clone -q "$HOME/origin.git" "$R" 2>/dev/null
cd "$R" && git checkout -q -B master
echo a > a.md
[ -z "$(bash "$HOOK" push-on-stop)" ] || fail "#1 a good commit must be silent"
[ "$(git rev-parse HEAD)" = "$(git -C "$HOME/origin.git" rev-parse master)" ] || fail "#2 not pushed"
[ -z "$(bash "$HOOK" push-on-stop)" ] || fail "#3 nothing to commit must be silent"
mkdir hooks && printf '#!/bin/sh\nexit 1\n' > hooks/pre-commit && chmod +x hooks/pre-commit
git config core.hooksPath hooks
echo b > b.md
out=$(bash "$HOOK" push-on-stop) || fail "#4 must exit 0"
jq -e '.systemMessage | test("bazgroly") and test("2 ")' <<<"$out" >/dev/null || fail "#5 blocked commit not reported: $out"
echo PASS
