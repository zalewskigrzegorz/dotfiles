#!/usr/bin/env bash
# Tests for bin/wife-send: clipboard detection, webhook payload, exit codes.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../wife-send"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# Shim pbpaste, osascript (clipboard image read), pngpaste, curl, sips → record args & control behavior via env.
cat >"$TMP/pbpaste" <<'EOF'
#!/usr/bin/env bash
[ -n "${FAKE_PBPASTE:-}" ] && printf '%s' "$FAKE_PBPASTE"
EOF
cat >"$TMP/osascript" <<'EOF'
#!/usr/bin/env bash
for out; do :; done
if [ -n "${FAKE_PNG_FILE:-}" ]; then cp "$FAKE_PNG_FILE" "$out"; echo public.png
elif [ -n "${FAKE_PNG_BYTES:-}" ]; then printf '%s' "$FAKE_PNG_BYTES" > "$out"; echo public.png
fi
EOF
cat >"$TMP/pngpaste" <<'EOF'
#!/usr/bin/env bash
echo "pngpaste $*" >> "$REC"
exit 1
EOF
cat >"$TMP/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$REC"
for a; do case "$a" in file=@*) cp "${a#file=@}" "$UPLOADED" ;; esac; done
echo "${FAKE_HTTP_STATUS:-204}"
EOF
mkdir "$TMP/sipsdir"
cat >"$TMP/sipsdir/sips" <<'EOF'
#!/usr/bin/env bash
echo "sips $*" >> "$REC"
prev=""; for a; do [ "$prev" = "--out" ] && cp "$src" "$a"; [ "$a" = "--out" ] || src="$a"; prev="$a"; done
EOF
chmod +x "$TMP"/pbpaste "$TMP"/osascript "$TMP"/pngpaste "$TMP"/curl "$TMP"/sipsdir/sips
export REC="$TMP/rec" UPLOADED="$TMP/uploaded.png"

run() {
  : > "$REC"
  PATH="$TMP:${SIPS_DIR-$TMP/sipsdir}:$PATH" \
    WIFE_DISCORD_WEBHOOK="${WEBHOOK-https://discord.test/hook}" \
    FAKE_PBPASTE="${PB:-}" FAKE_PNG_BYTES="${PNG:-}" FAKE_PNG_FILE="${PNGFILE:-}" FAKE_HTTP_STATUS="${HTTP:-204}" \
    "$SCRIPT" "$@"
}

PB="" PNG="" run; rc=$?
[ "$rc" = "1" ] || { echo "FAIL #1 expected exit 1, got $rc"; exit 1; }
[ -s "$REC" ] && { echo "FAIL #1 curl called on empty input"; exit 1; }

PB="hello world" PNG="" run; rc=$?
[ "$rc" = "0" ] || { echo "FAIL #2 expected exit 0, got $rc"; exit 1; }
grep -q 'hello world' "$REC" || { echo "FAIL #2 text not in payload"; cat "$REC"; exit 1; }
grep -q 'application/json' "$REC" || { echo "FAIL #2 no json content-type"; cat "$REC"; exit 1; }

PB="https://example.com" PNG="" run --note "look at this"; rc=$?
[ "$rc" = "0" ] || { echo "FAIL #3 rc=$rc"; exit 1; }
grep -q 'look at this' "$REC" || { echo "FAIL #3 note missing"; exit 1; }
grep -q 'example.com' "$REC" || { echo "FAIL #3 url missing"; exit 1; }

PB="" PNG="fake-png-bytes-here" run; rc=$?
[ "$rc" = "0" ] || { echo "FAIL #4 rc=$rc"; exit 1; }
grep -q -- '-F' "$REC" || { echo "FAIL #4 no multipart"; cat "$REC"; exit 1; }

PB="" PNG="" run --note "just a thought"; rc=$?
[ "$rc" = "0" ] || { echo "FAIL #5 rc=$rc"; exit 1; }
grep -q 'just a thought' "$REC" || { echo "FAIL #5 note-only payload missing"; exit 1; }

WEBHOOK="" PB="text" run; rc=$?
[ "$rc" = "2" ] || { echo "FAIL #6 expected exit 2, got $rc"; exit 1; }

PB="text" HTTP=500 run; rc=$?
[ "$rc" = "3" ] || { echo "FAIL #7 expected exit 3 on HTTP 500, got $rc"; exit 1; }

PB="" PNG="fake-png-bytes-here" run; rc=$?
grep -q 'sips .*--matchTo .*sRGB Profile.icc' "$REC" || { echo "FAIL #8 image not converted to sRGB"; cat "$REC"; exit 1; }
grep -q 'pngpaste' "$REC" && { echo "FAIL #8 pngpaste re-encodes with an inverted gAMA, must not be used"; exit 1; }

# 9. Real sips on a Display P3 PNG: the upload must declare sRGB gamma. A gAMA of 2.2 (what pngpaste
#    writes on macOS 27) makes Discord render the image washed out (mean luma 232 -> 249, contrast 37 -> 11).
if command -v sips >/dev/null; then
  python3 -I - "$TMP/src.png" <<'EOF'
import sys, struct, zlib
w = h = 64
def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b))
rows = b''.join(b'\0' + b''.join(bytes((x * 4, y * 4, 128)) for x in range(w)) for y in range(h))
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'sRGB', b'\0') + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b'')
open(sys.argv[1], 'wb').write(png)
EOF
  sips --matchTo "/System/Library/ColorSync/Profiles/Display P3.icc" "$TMP/src.png" --out "$TMP/p3.png" >/dev/null
  rm -f "$UPLOADED"
  SIPS_DIR="" PB="" PNGFILE="$TMP/p3.png" run >/dev/null; rc=$?
  [ "$rc" = "0" ] && [ -s "$UPLOADED" ] || { echo "FAIL #9 rc=$rc, nothing uploaded"; exit 1; }
  python3 -I - "$UPLOADED" <<'EOF' || exit 1
import sys, struct
d = open(sys.argv[1], 'rb').read(); i = 8; gama = None; srgb = False
while i < len(d):
    n, = struct.unpack('>I', d[i:i + 4]); t = d[i + 4:i + 8]
    if t == b'gAMA': gama, = struct.unpack('>I', d[i + 8:i + 12])
    if t in (b'sRGB', b'iCCP'): srgb = True
    i += 12 + n
if not srgb and (gama is None or abs(gama - 45455) > 50):
    sys.exit(f'FAIL #9 upload declares gAMA {gama} without sRGB/iCCP, renders washed out')
EOF
fi

echo "PASS"
