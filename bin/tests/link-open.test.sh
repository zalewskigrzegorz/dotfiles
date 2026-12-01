#!/usr/bin/env bash
# bin/link-open (tuios appearance.link_opener): copy:// links go to the clipboard, the rest to the system opener.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../link-open"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $*"; exit 1; }
mkdir -p "$TMP/bin"
printf '#!/bin/sh\ncat > "%s/clip"\n' "$TMP" > "$TMP/bin/pbcopy"
printf '#!/bin/sh\necho "$*" > "%s/opened"\n' "$TMP" > "$TMP/bin/open"
chmod +x "$TMP/bin/pbcopy" "$TMP/bin/open"
export PATH="$TMP/bin:$PATH"
"$SCRIPT" 'copy://2d5794a3-d6e8' || fail "#1 exit"
[ "$(cat "$TMP/clip")" = 2d5794a3-d6e8 ] || fail "#1 clipboard: $(cat "$TMP/clip")"
[ -e "$TMP/opened" ] && fail "#1 must not open"
"$SCRIPT" 'https://example.com/x' || fail "#2 exit"
[ "$(cat "$TMP/opened")" = https://example.com/x ] || fail "#2 web link goes to open"
echo PASS
