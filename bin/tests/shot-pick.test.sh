#!/usr/bin/env bash
# shot-pick --pick-for: what happens to the pick when tuios takes it, holds it, and nobody takes it.
set -euo pipefail
bin="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -r "$tmp"' EXIT
export HOME="$tmp/home"
shots="$HOME/Library/CloudStorage/GoogleDrive-x/My Drive/Screenshots"
to="$HOME/Library/Caches/shot-pick/to"
mkdir -p "$shots" "$tmp/stub" "$to"
touch "$shots/System Settings_1.png"
stub() { printf '#!/bin/bash\n%s\n' "$2" >"$tmp/stub/$1"; chmod +x "$tmp/stub/$1"; }
stub fzf 'head -1'
stub curl 'echo "{\"files\":[]}"'
stub pbcopy 'cat >"$OUT/clip"'
stub tuios '[ "$1" = send-text ] || exit 0; [ -z "${HELD:-}" ] || { echo "Input held" >&2; exit 1; }; printf %s "$4" >"$OUT/typed"'
export PATH="$tmp/stub:$PATH" OUT="$tmp/out"
want="\"$shots/System Settings_1.png\" "
pick() { rm -rf "$tmp/out"; mkdir "$tmp/out"; "$bin/shot-pick" --pick-for w1 </dev/null >/dev/null 2>&1; }
is() { [ "$2" = "$3" ] && echo "ok: $1" || { echo "FAIL: $1: got [$2]"; exit 1; }; }

pick
is "an empty prompt gets it typed" "$(cat "$OUT/typed"; echo .)" "$want."

export HELD=1
(for _ in {1..80}; do [ -e "$to/w1" ] && { cat "$to/w1" >"$tmp/mod"; rm "$to/w1"; exit; }; sleep 0.05; done) &
pick
wait
is "a held prompt leaves it to the mod" "$(cat "$tmp/mod"; echo .)" "$want."
is "and the clipboard stays alone" "$(ls "$OUT")" ""

pick
is "nobody took it: the clipboard has it" "$(cat "$OUT/clip"; echo .)" "$want."
is "and no stale file waits for the mod" "$(ls "$to")" ""
