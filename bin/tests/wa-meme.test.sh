#!/usr/bin/env bash
# Tests for bin/wa-meme: clipboard image -> drop upload -> wa image with the lab-internal URL.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../wa-meme"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

cat >"$TMP/osascript" <<'EOF'
#!/usr/bin/env bash
for out; do :; done
[ -n "${FAKE_PNG:-}" ] && { printf '%s' "$FAKE_PNG" > "$out"; echo public.png; }
exit 0
EOF
cat >"$TMP/sips" <<'EOF'
#!/usr/bin/env bash
echo "sips $*" >> "$REC"
prev=""; for a; do [ "$prev" = "--out" ] && cp "$src" "$a"; [ "$a" = "--out" ] || src="$a"; prev="$a"; done
EOF
cat >"$TMP/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$REC"
[ -n "${DROP_FAIL:-}" ] && exit 22
echo "https://drop.mrglaszki.com/meme-abc.png"
EOF
cat >"$TMP/wa" <<'EOF'
#!/usr/bin/env bash
echo "wa $*" >> "$REC"
exit "${WA_RC:-0}"
EOF
chmod +x "$TMP"/osascript "$TMP"/sips "$TMP"/curl "$TMP"/wa
export REC="$TMP/rec"
run() { : > "$REC"; PATH="$TMP:$PATH" FAKE_PNG="${PNG:-}" DROP_FAIL="${DROPFAIL:-}" WA_RC="${WARC:-0}" nu "$SCRIPT" "$@" 2>&1; }

out=$(PNG="" run); rc=$?
[ "$rc" = 1 ] || { echo "FAIL #1 no image must exit 1, got $rc"; exit 1; }
grep -qE '^(curl|wa) ' "$REC" && { echo "FAIL #1 uploaded or sent without an image"; exit 1; }

out=$(PNG="png-bytes" run --note "haha"); rc=$?
[ "$rc" = 0 ] || { echo "FAIL #2 rc=$rc: $out"; exit 1; }
grep -q 'sRGB Profile.icc' "$REC" || { echo "FAIL #2 not converted to sRGB"; exit 1; }
grep -q 'https://drop.mrglaszki.com/?want=url' "$REC" || { echo "FAIL #2 drop upload missing"; cat "$REC"; exit 1; }
grep -q '^wa image Rak Premium http://drop:3923/meme-abc.png --caption haha --bg-check$' "$REC" || { echo "FAIL #2 wrong wa call"; cat "$REC"; exit 1; }

out=$(PNG="png-bytes" DROPFAIL=1 run); rc=$?
[ "$rc" = 3 ] || { echo "FAIL #3 drop failure must exit 3, got $rc"; exit 1; }
grep -q '^wa ' "$REC" && { echo "FAIL #3 sent after a failed upload"; exit 1; }

out=$(PNG="png-bytes" WARC=4 run); rc=$?
[ "$rc" = 4 ] || { echo "FAIL #4 wa rejection must propagate exit 4, got $rc"; exit 1; }

echo PASS
