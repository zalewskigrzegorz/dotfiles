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
[ -z "$(env -u ORCH_GROUP -u TUIOS_PANE_ID bash "$HOOK" </dev/null)" ] || fail "#2 plain session must get nothing"
# After /exit + claude --continue the env is gone, the registry is not.
export ORCH_STATE=$(mktemp -d)
orch-group --register gzyms pane-z
out=$(env -u ORCH_GROUP TUIOS_PANE_ID=pane-z bash "$HOOK" </dev/null)
case "$out" in *"ORCH gzyms"*) ;; *) fail "#3 registry: $out" ;; esac
# Pane closed, claude --resume in a new window: the session id finds the group, the new window takes over.
mkdir -p "$ORCH_STATE/bin"; printf '#!/bin/sh\necho "{\\"agents\\":[]}"\n' > "$ORCH_STATE/bin/tuios"; chmod +x "$ORCH_STATE/bin/tuios"
out=$(env -u ORCH_GROUP TUIOS_PANE_ID=pane-z bash "$HOOK" <<<'{"session_id":"sess-1"}')
[ "$(orch-group --by-session sess-1)" = gzyms ] || fail "#4 session recorded"
out=$(env -u ORCH_GROUP TUIOS_PANE_ID=pane-new PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-1"}')
case "$out" in *"ORCH gzyms"*) ;; *) fail "#5 resumed in a new window: $out" ;; esac
[ "$(orch-group --window gzyms)" = pane-new ] || fail "#5 new window registered"
# The recorded window still runs: the resumed copy stays a plain session.
printf '#!/bin/sh\necho "{\\"agents\\":[{\\"window_id\\":\\"pane-new\\"}]}"\n' > "$ORCH_STATE/bin/tuios"
out=$(env -u ORCH_GROUP TUIOS_PANE_ID=pane-3 PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-1"}')
[ -z "$out" ] || fail "#6 two orchestrators: $out"
[ "$(orch-group --window gzyms)" = pane-new ] || fail "#6 registry untouched"
# ORCH voice: the preset's env alone makes nobody voice; the registered pane gets YOLO before its first call
printf '#!/bin/sh\necho "$CLAUDE_CODE_SESSION_ID $*" >> "$ORCH_STATE/yolo"\n' > "$ORCH_STATE/bin/claude-yolo"; chmod +x "$ORCH_STATE/bin/claude-yolo"
out=$(ORCH_GROUP=voice TUIOS_PANE_ID=pane-v PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-v"}')
[ -z "$out" ] && [ ! -e "$ORCH_STATE/yolo" ] && [ ! -e "$ORCH_STATE/voice/session" ] || fail "#7 env alone: $out"
(sleep 1; orch-group --register voice pane-v) &   # tuios-orch writes the registry a moment after the start
out=$(ORCH_GROUP=voice TUIOS_PANE_ID=pane-v PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-v"}')
case "$out" in *"ORCH voice"*) ;; *) fail "#8 registered: $out" ;; esac
[ "$(cat "$ORCH_STATE/yolo")" = "sess-v voice" ] || fail "#8 YOLO for this session: $(cat "$ORCH_STATE/yolo")"
out=$(env -u ORCH_GROUP TUIOS_PANE_ID=pane-new PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-1"}')
[ "$(wc -l < "$ORCH_STATE/yolo" | tr -d ' ')" = 1 ] || fail "#9 another orchestrator gets no YOLO"
# The group's orchestrator is alive on another tuios server: a pane started from the preset here learns it is not one.
mkdir -p "$ORCH_STATE/srv/tuios"; : > "$ORCH_STATE/srv/tuios/tuios.sock"; unset XDG_RUNTIME_DIR
printf '#!/bin/sh\n[ -n "$XDG_RUNTIME_DIR" ] && echo "{\\"agents\\":[{\\"window_id\\":\\"far\\"}]}" || echo "{\\"agents\\":[]}"\n' > "$ORCH_STATE/bin/tuios"
XDG_RUNTIME_DIR="$ORCH_STATE/srv" orch-group --register home far
out=$(ORCH_GROUP=home TUIOS_PANE_ID=pane-h PATH="$ORCH_STATE/bin:$PATH" bash "$HOOK" <<<'{"session_id":"sess-h"}')
case "$out" in *"not the orchestrator"*) ;; *) fail "#10 second server: $out" ;; esac
case "$out" in *"standing orchestrator"*) fail "#10 still told it is one: $out" ;; esac
[ "$(orch-group --window home)" = far ] && [ ! -e "$ORCH_STATE/home/session" ] || fail "#10 registry changed"
echo PASS
