#!/usr/bin/env bash
# Nothing of ORCH voice on the lab starts by itself: the courier job of the Mac loads only once the registry says voice
# lives there, the timer of the lab is a file nobody enables. A home of its own, a fake launchctl.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin" "$TMP/home/.local/state/g-orch/voice" "$TMP/src"
printf '#!/bin/sh\necho "$*" >> "%s/calls"\n' "$TMP" > "$TMP/bin/launchctl"; chmod +x "$TMP/bin/launchctl"; : > "$TMP/calls"
export HOME="$TMP/home" PATH="$TMP/bin:$PATH"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME
host="$HOME/.local/state/g-orch/voice/host" plist="$HOME/Library/LaunchAgents/com.greg.orch-courier.plist"
stage() { chezmoi --source "$TMP/src" execute-template < "$ROOT/run_onchange_after_54-orch-courier-launchd.sh.tmpl" > "$TMP/stage" || fail "$1: does not render"; bash "$TMP/stage" >/dev/null || fail "$1: exit"; }

stage "no host file"; cp "$TMP/stage" "$TMP/off"
[ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] || fail "no host file: $(cat "$TMP/calls")"
echo mac > "$host"; stage "another machine"; [ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] || fail "another machine"
echo lab > "$host"; stage lab
if [ "$(uname)" = Darwin ]; then
  grep -q "^bootstrap .*com.greg.orch-courier.plist" "$TMP/calls" || fail "lab: not loaded"
  plutil -lint "$plist" >/dev/null || fail "lab: plist"
  grep -q "<string>$HOME/Code/dotfiles/bin/orch-courier</string>" "$plist" || fail "lab: script"
  cmp -s "$TMP/stage" "$TMP/off" && fail "lab: the same text, chezmoi would not run it again"
  rm "$host"; : > "$TMP/calls"; stage "voice is back"
  [ ! -e "$plist" ] && [ "$(cut -d' ' -f1 "$TMP/calls")" = bootout ] || fail "voice is back: still loaded"
else
  [ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] || fail "the courier is a job of the Mac"
  systemd-analyze --user verify "$ROOT/dot_config/systemd/user/voice-inbox.timer" "$ROOT/dot_config/systemd/user/voice-inbox.service" 2> "$TMP/verify"
  grep 'voice-inbox' "$TMP/verify" | grep -v 'is not executable' && fail "units"
fi

# the timer: only a file, only on Linux, and no stage enables it
! grep -lE 'systemctl.*voice-inbox|voice-inbox\.timer' "$ROOT"/run_* 2>/dev/null || fail "a stage touches the timer"
chezmoi --source "$TMP/src" execute-template < "$ROOT/.chezmoiignore" > "$TMP/ignore" || fail "ignore: does not render"
[ "$(grep -cx '.config/systemd/\*\*' "$TMP/ignore")" = "$([ "$(uname)" = Darwin ] && echo 1 || echo 0)" ] || fail "units are for the lab only"
echo PASS
