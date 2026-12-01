#!/usr/bin/env bash
# The SessionStart hook tells a preset-started orchestrator (ORCH_GROUP set) who it is.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/../../dot_claude/hooks/executable_orch-start.sh"
fail() { echo "FAIL $*"; exit 1; }
export WORK_MONOREPO_DIR=/x/Org/mono WORK_GITHUB_ORG_LOWER=acme PATH="$HERE/..:$PATH"
out=$(ORCH_GROUP=home bash "$HOOK" </dev/null)
case "$out" in *"ORCH home"*) ;; *) fail "#1 name: $out" ;; esac
case "$out" in *"g-orch"*) ;; *) fail "#1 skill: $out" ;; esac
case "$out" in *"Never rename"*) ;; *) fail "#1 rename ban: $out" ;; esac
[ -z "$(env -u ORCH_GROUP bash "$HOOK" </dev/null)" ] || fail "#2 plain session must get nothing"
echo PASS
