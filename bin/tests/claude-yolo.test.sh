#!/usr/bin/env bash
# Tests for bin/claude-yolo: the marker per session, its 24 h cleanup, and the standing one of ORCH voice.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../claude-yolo"
export HOME; HOME=$(mktemp -d); trap 'rm -rf "$HOME"' EXIT
unset XDG_STATE_HOME ORCH_STATE ORCH_GROUP TUIOS_PANE_ID
D="$HOME/.local/state/dotfiles/claude-yolo" REG="$HOME/.local/state/g-orch/voice"
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$HOME/bin" "$REG"
# tuios places the caller by its pid: REAL is the pane the process really runs in, VIA how the daemon knows it
cat > "$HOME/bin/tuios" <<'EOF'
#!/bin/sh
[ -n "$REAL" ] || exit 1
printf '{"window":"%s","via":"%s"}' "$REAL" "${VIA:-pid}"
EOF
# the chain above the script: NEST=1 puts a second claude there
cat > "$HOME/bin/ps" <<'EOF'
#!/bin/sh
case "$4" in
  900) echo "901 /x/claude" ;;
  901) if [ -n "$NEST" ]; then echo "902 /x/claude"; else echo "1 tuios"; fi ;;
  902) echo "1 tuios" ;;
  *) echo "900 zsh" ;;
esac
EOF
printf '#!/bin/sh\necho Darwin\n' > "$HOME/bin/uname"
chmod +x "$HOME/bin/"*
export PATH="$HOME/bin:$PATH"
yolo() { CLAUDE_CODE_SESSION_ID="$1" "$SCRIPT" "$2"; }

yolo s1 on >/dev/null; [ -f "$D/s1" ] || fail "#1 on"
echo pane-v > "$REG/window"

# only the pane the registry names, known by its pid
REAL=pane-x TUIOS_PANE_ID=pane-v ORCH_GROUP=voice yolo s2 voice >/dev/null 2>&1 && fail "#2 the environment alone must not pass"
REAL=pane-v VIA=token yolo s2 voice >/dev/null 2>&1 && fail "#2 only a pane known by pid"
REAL="" yolo s2 voice >/dev/null 2>&1 && fail "#2 no daemon, no marker"
mkdir -p "$HOME/fake/voice"; echo pane-x > "$HOME/fake/voice/window"
REAL=pane-x ORCH_STATE="$HOME/fake" yolo s2 voice >/dev/null 2>&1 && fail "#2 a registry named by the environment"
NEST=1 REAL=pane-v yolo s2 voice >/dev/null 2>&1 && fail "#2 a claude started inside the voice pane"
[ -e "$D/s2" ] && fail "#2 marker written"
REAL=pane-v yolo s3 voice >/dev/null || fail "#3 the registered pane"
[ -f "$D/s3" ] || fail "#3 marker"

# after 24 h every other marker goes, this one stays
touch -t 202601010000 "$D/s1" "$D/s3"
yolo s4 status >/dev/null
[ -e "$D/s1" ] && fail "#4 an old marker expires"
[ -f "$D/s3" ] || fail "#4 the voice marker does not"

# a restart or /clear is a new session: the old marker goes, there is one at a time
yolo s5 on >/dev/null
REAL=pane-v yolo s6 voice >/dev/null
[ -e "$D/s3" ] && fail "#5 the old voice session keeps nothing"
[ -f "$D/s5" ] && [ -f "$D/s6" ] || fail "#5 others stay"

# Greg's decision for the lab: ORCH voice there runs on a short list of commands, never on YOLO; its --mark goes on
printf '#!/bin/sh\necho Linux\n' > "$HOME/bin/uname"; chmod +x "$HOME/bin/uname"
REAL=pane-v yolo s7 voice >/dev/null || fail "#6 --mark must not die on it"
[ -e "$D/s7" ] && fail "#6 YOLO on the lab"
echo PASS
