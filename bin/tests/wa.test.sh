#!/usr/bin/env bash
# Tests for bin/wa: message parsing, --since filter, chat resolution, send payload, exit codes.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/../wa"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
NOW=$(date +%s)

# Fake ssh: records the remote command and stdin body, answers per gateway path.
cat >"$TMP/ssh" <<'EOF'
#!/usr/bin/env bash
cmd="${@: -1}"; echo "$cmd" >> "$REC"; body=$(cat)
[ -n "${FAIL:-}" ] && { echo '{"detail":"Not connected"}'; exit 22; }
case "$cmd" in
  */chats/messages) printf '%s' "$body" > "$TMP_BODY"; cat "$FIX_MSGS" ;;
  */chats) echo '[{"jid":"111@s.whatsapp.net","name":"Anna Nowak"},{"jid":"222@s.whatsapp.net","name":"Anna Kowalska"},{"jid":"333@g.us","name":"Rak Premium"}]' ;;
  */send_image) printf '%s' "$body" > "$TMP_BODY"; echo '{"status":"sent","id":"IMG1"}' ;;
  */send_message) printf '%s' "$body" > "$TMP_BODY"; echo '{"status":"sent","id":"MSG1"}'; if [ -n "${REJECT:-}" ]; then echo 1 > "$TMP/failed"; fi ;;
  */status) echo "{\"stats\":{\"failed\":$(cat "$TMP/failed" 2>/dev/null || echo 0),\"last_error_reason\":\"Server rejection (479)\"}}" ;;
esac
EOF
chmod +x "$TMP/ssh"
cat >"$TMP/msgs.json" <<EOF
{"jid":"333@g.us","count":3,"messages":[
 {"key":{"remoteJid":"333@g.us","fromMe":false,"id":"OLD","participant":"9@s.whatsapp.net"},"messageTimestamp":$((NOW-3*86400)),"pushName":"Ola","message":{"conversation":"stare"}},
 {"key":{"remoteJid":"333@g.us","fromMe":true,"id":"B"},"messageTimestamp":{"low":$((NOW-60)),"high":0},"message":{"imageMessage":{"caption":"mem"}}},
 {"key":{"remoteJid":"333@g.us","fromMe":false,"id":"A"},"messageTimestamp":"$((NOW-120))","pushName":"Ola","message":{"ephemeralMessage":{"message":{"extendedTextMessage":{"text":"siema"}}}}}
]}
EOF
export REC="$TMP/rec" TMP_BODY="$TMP/body" FIX_MSGS="$TMP/msgs.json" TMP
run() { : > "$REC"; rm -f "$TMP/failed"; WA_ACK_WAIT_SEC=0 PATH="$TMP:$PATH" nu "$SCRIPT" "$@" 2>&1; }

out=$(run read 'rak premium' --since 1day); rc=$?
[ "$rc" = 0 ] || { echo "FAIL #1 rc=$rc: $out"; exit 1; }
echo "$out" | grep -q stare && { echo "FAIL #1 --since kept a 3-day-old message"; exit 1; }
echo "$out" | grep -q siema || { echo "FAIL #1 ephemeral text missing"; echo "$out"; exit 1; }
echo "$out" | grep -q '\[image\] mem' || { echo "FAIL #1 image caption missing"; exit 1; }
[ "$(echo "$out" | grep -n siema | cut -d: -f1)" -lt "$(echo "$out" | grep -n 'image' | cut -d: -f1)" ] || { echo "FAIL #1 not oldest first"; exit 1; }
grep -q '"number":"333@g.us"' "$TMP_BODY" || { echo "FAIL #1 name not resolved to jid"; cat "$TMP_BODY"; exit 1; }

out=$(run send 'anna' 'hej'); rc=$?
[ "$rc" = 1 ] || { echo "FAIL #2 ambiguous name must exit 1, got $rc"; exit 1; }
grep -q send_message "$REC" && { echo "FAIL #2 sent on an ambiguous name"; exit 1; }

out=$(run send '+48 600-100-200' "it's \"ok\"" --quote A); rc=$?
[ "$rc" = 0 ] || { echo "FAIL #3 rc=$rc: $out"; exit 1; }
grep -q send_message "$REC" || { echo "FAIL #3 no send"; exit 1; }
jq -e '.number == "48600100200@s.whatsapp.net" and .message == "it'"'"'s \"ok\"" and .quotedMessageId == "A"' "$TMP_BODY" >/dev/null \
  || { echo "FAIL #3 bad send body"; cat "$TMP_BODY"; exit 1; }
grep -q 'API_TOKEN' "$REC" || { echo "FAIL #3 token not read on the lab"; exit 1; }

out=$(FAIL=1 run send 333@g.us 'x'); rc=$?
[ "$rc" = 3 ] || { echo "FAIL #4 gateway error must exit 3, got $rc"; exit 1; }

out=$(REJECT=1 run send 333@g.us 'x'); rc=$?
[ "$rc" = 4 ] || { echo "FAIL #5 server rejection must exit 4, got $rc: $out"; exit 1; }
echo "$out" | grep -q 479 || { echo "FAIL #5 rejection reason missing"; exit 1; }

out=$(run image 'rak premium' http://drop:3923/x.png --caption hi); rc=$?
[ "$rc" = 0 ] || { echo "FAIL #6 rc=$rc: $out"; exit 1; }
jq -e '.number == "333@g.us" and .url == "http://drop:3923/x.png" and .caption == "hi"' "$TMP_BODY" >/dev/null || { echo "FAIL #6 bad image body"; cat "$TMP_BODY"; exit 1; }

echo PASS
