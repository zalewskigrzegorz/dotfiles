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
push="$HOME/Library/LaunchAgents/com.greg.orch-courier-push.plist"
stage() { chezmoi --source "$TMP/src" execute-template < "$ROOT/run_onchange_after_54-orch-courier-launchd.sh.tmpl" > "$TMP/stage" || fail "$1: does not render"; bash "$TMP/stage" >/dev/null || fail "$1: exit"; }

stage "no host file"; cp "$TMP/stage" "$TMP/off"
[ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] && [ ! -e "$push" ] || fail "no host file: $(cat "$TMP/calls")"
echo mac > "$host"; stage "another machine"; [ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] && [ ! -e "$push" ] || fail "another machine"
echo lab > "$host"; stage lab
if [ "$(uname)" = Darwin ]; then
  grep -q "^bootstrap .*com.greg.orch-courier.plist" "$TMP/calls" || fail "lab: not loaded"
  plutil -lint "$plist" >/dev/null || fail "lab: plist"
  grep -q "<string>$HOME/Code/dotfiles/bin/orch-courier</string>" "$plist" || fail "lab: script"
  grep -q "^bootstrap .*com.greg.orch-courier-push.plist" "$TMP/calls" && plutil -lint "$push" >/dev/null || fail "lab: no push"
  plutil -convert json -o - "$plist" | jq -e '.StartInterval == 30 and (.KeepAlive == null) and (.ProgramArguments | length) == 4' >/dev/null || fail "lab: the 30 s run"
  plutil -convert json -o - "$push" | jq -e --arg s "$HOME/Code/dotfiles/bin/orch-courier" '.ProgramArguments == ["/usr/bin/env", "-u", "XDG_RUNTIME_DIR", $s, "listen"] and .KeepAlive == {SuccessfulExit: false} and .StartInterval == null' >/dev/null || fail "lab: the listener"
  cmp -s "$TMP/stage" "$TMP/off" && fail "lab: the same text, chezmoi would not run it again"
  rm "$host"; : > "$TMP/calls"; stage "voice is back"
  [ ! -e "$plist" ] && [ ! -e "$push" ] && [ "$(cut -d' ' -f1 "$TMP/calls" | tr '\n' ' ')" = 'bootout bootout ' ] || fail "voice is back: still loaded"
else
  [ ! -s "$TMP/calls" ] && [ ! -e "$plist" ] || fail "the courier is a job of the Mac"
  systemd-analyze --user verify "$ROOT"/dot_config/systemd/user/{voice-inbox,lab-agent}.{timer,service} 2> "$TMP/verify"
  grep -E 'voice-inbox|lab-agent' "$TMP/verify" | grep -v 'is not executable' && fail "units"
fi

# the timers: only files, only on Linux, and no stage enables them or puts anything in the place of claude
! grep -lE 'systemctl.*(voice-inbox|lab-agent)|(voice-inbox|lab-agent)\.timer|claude-slot' "$ROOT"/run_* 2>/dev/null || fail "a stage touches the timers or claude"
[ ! -e "$ROOT/bin/claude" ] || fail "bin/ is first on the PATH of the Mac: a claude there would replace Greg's"
chezmoi --source "$TMP/src" execute-template < "$ROOT/.chezmoiignore" > "$TMP/ignore" || fail "ignore: does not render"
[ "$(grep -cx '.config/systemd/\*\*' "$TMP/ignore")" = "$([ "$(uname)" = Darwin ] && echo 1 || echo 0)" ] || fail "units are for the lab only"
grep -qx 'claude-slots/\*\*' "$TMP/ignore" || fail "claude-slots is no part of the home"

# the preset: admin and YOLO on the Mac as before, on the lab the closed start without admin
chezmoi --source "$ROOT" execute-template < "$ROOT/dot_config/tuios/config.d/readonly_10-dotfiles.toml.tmpl" > "$TMP/tuios.toml" || fail "tuios config: does not render"
sed -n '/^\[agents.presets.orch-voice\]/,/^$/p' "$TMP/tuios.toml" > "$TMP/preset"
chezmoi --source "$ROOT" execute-template < "$ROOT/dot_profile.tmpl" > "$TMP/profile" || fail "profile: does not render"
if [ "$(uname)" = Darwin ]; then
  grep -qx 'agent = "claude"' "$TMP/preset" && grep -qx 'grants = \["admin"\]' "$TMP/preset" || fail "the Mac's preset changed: $(cat "$TMP/preset")"
  grep -q claude-slot "$TMP/tuios.toml" "$TMP/profile" && fail "claude-slot on the Mac"
else
  grep -qx "agent = \"$HOME/Code/dotfiles/bin/claude-slot voice\"" "$TMP/preset" && grep -qx 'grants = \["read"\]' "$TMP/preset" || fail "preset: $(cat "$TMP/preset")"
  grep -qE 'admin|args|permission' "$TMP/preset" && fail "preset: more than it needs: $(cat "$TMP/preset")"
  mkdir -p "$HOME/.local/bin"; real=$(PATH=/usr/bin:/bin sh -c '. "$1"; echo "$PATH"' _ "$TMP/profile")
  [[ "$real" = "$HOME/.local/bin:"* ]] || fail "claude is replaced before the link exists: $real"
  mkdir -p "$HOME/.local/share/claude-slot/bin"; ln -s "$ROOT/bin/claude-slot" "$HOME/.local/share/claude-slot/bin/claude"
  real=$(PATH=/usr/bin:/bin sh -c '. "$1"; command -v claude' _ "$TMP/profile")
  [ "$real" = "$HOME/.local/share/claude-slot/bin/claude" ] || fail "the link is not first: $real"
fi
echo PASS
