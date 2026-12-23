#!/usr/bin/env bash
# Tests for the ask-via-orch PreToolUse hook: outside a crew, worker away/at the Mac, ORCH away.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
HOOK="$HERE/../../dot_claude/hooks/pre-tool-use/executable_ask-via-orch.sh"
fail() { echo "FAIL $*"; exit 1; }
export ORCH_STATE=$(mktemp -d); export REVIEW_WATCH_DIR="$ORCH_STATE/rw" WORK_MONOREPO_DIR=/x/Org/mono WORK_GITHUB_ORG_LOWER=acme
mkdir -p "$ORCH_STATE/bin" "$ORCH_STATE/home" "$REVIEW_WATCH_DIR"
cp "$HERE/../orch-group" "$ORCH_STATE/bin/"
printf '#!/bin/sh\necho "{\\"display_name\\":\\"demo-ask\\"}"\n' > "$ORCH_STATE/bin/tuios"
printf '#!/bin/sh\necho "{\\"state\\":\\"$GW\\",\\"why\\":\\"test\\"}"\n' > "$ORCH_STATE/bin/greg-where"
chmod +x "$ORCH_STATE/bin/"*
export PATH="$ORCH_STATE/bin:$PATH"
orch-group --register home orch-1
printf 'worker-1\tsonnet\tdemo\n' > "$ORCH_STATE/home/crew.tsv"
run() { TUIOS_PANE_ID="$1" TUIOS_SESSION="$2" GW="$3" bash "$HOOK" <<<'{"tool_name":"AskUserQuestion","permission_mode":"default"}'; }
dec() { jq -r '.hookSpecificOutput.permissionDecision // "allow"' <<<"${1:-{\}}"; }
[ "$(dec "$(run stranger dotfiles home-away-from-mac)")" = allow ] || fail "#1 pane outside every crew"
[ "$(dec "$(run worker-1 dotfiles mac-active)")" = allow ] || fail "#2 worker, Greg at the Mac"
o=$(run worker-1 dotfiles home-away-from-mac)
[ "$(dec "$o")" = deny ] || fail "#3 worker away: $o"
case "$o" in *"-w orch-1 --subject 'demo-ask: ask'"*) ;; *) fail "#3 mail command: $o" ;; esac
case "$o" in *"env -u TUIOS_PANE_ID"*) fail "#3 same session needs no env -u" ;; esac
o=$(run worker-1 wt-dotfiles-x bebok)
case "$o" in *"env -u TUIOS_PANE_ID tuios send-agent-message"*) ;; *) fail "#4 other session: $o" ;; esac
o=$(run orch-1 dotfiles out)
[ "$(dec "$o")" = deny ] || fail "#5 orch away"
case "$o" in *"odpisz cyfrą"*) ;; *) fail "#5 phone format: $o" ;; esac
case "$(run orch-1 dotfiles bebok)" in *"big screen"*) ;; *) fail "#6 bebok format" ;; esac
[ "$(dec "$(run orch-1 dotfiles mac-active)")" = allow ] || fail "#7 orch at the Mac"
[ "$(dec "$(TUIOS_PANE_ID= bash "$HOOK" </dev/null)")" = allow ] || fail "#8 outside tuios"
orch-group --register voice orch-v
o=$(run orch-v voice mac-active)
[ "$(dec "$o")" = deny ] || fail "#7b ORCH voice never gets a popup, also with Greg at the Mac"
case "$o" in *"pytanie na listę"*) ;; *) fail "#7b hint: $o" ;; esac
# a review window outside the crew that review-watch wakes asks through its orchestrator too
echo '{"prs":{"o/r#1":{"window":"review-1","group":"home"},"o/r#2":{"group":"home"}}}' > "$REVIEW_WATCH_DIR/state.json"
case "$(run review-1 mono-review-1 out)" in *"-w orch-1 --subject 'demo-ask: ask'"*) ;; *) fail "#8b review window away" ;; esac
[ "$(dec "$(run review-1 mono-review-1 mac-active)")" = allow ] || fail "#8b review window, Greg at the Mac"
[ "$(dec "$(run stranger dotfiles out)")" = allow ] || fail "#8b other panes still pass"
# greg-where dead or silent: the popup is allowed (fail open).
printf '#!/bin/sh\nexit 1\n' > "$ORCH_STATE/bin/greg-where"
[ "$(dec "$(run worker-1 dotfiles x)")" = allow ] || fail "#9 greg-where errors"
printf '#!/bin/sh\necho garbage\n' > "$ORCH_STATE/bin/greg-where"
[ "$(dec "$(run worker-1 dotfiles x)")" = allow ] || fail "#10 greg-where prints garbage"
[ "$(dec "$(run orch-v voice x)")" = deny ] || fail "#11 ORCH voice does not depend on greg-where"
echo PASS
