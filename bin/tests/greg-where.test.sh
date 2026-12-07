#!/usr/bin/env bash
# Tests for bin/greg-where: every state from injected signals, a dead source, the override.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
GW="$HERE/../greg-where"
fail() { echo "FAIL $*"; exit 1; }
export GW_STATE_DIR=$(mktemp -d) GW_NOW=1796650000 GW_MAC_LOCKED=false
iso() { date -u -r $(( GW_NOW - $1 )) +%Y-%m-%dT%H:%M:%SZ; }
P_OFFICE='{"phones":{"greg":"office"},"devices":{"macbook":"office"}}'
P_BED='{"phones":{"greg":"bedroom"},"devices":{"macbook":"office"}}'
P_FUN='{"phones":{"greg":"fun_room"},"devices":{"macbook":"office"}}'
P_LIV='{"phones":{"greg":"livingroom"},"devices":{"macbook":"office"}}'
P_CABLE='{"phones":{"greg":"bedroom"},"devices":{"macbook":null}}'
P_OUT='{"phones":{"greg":null},"devices":{"macbook":"office"}}'
B_OFF='{"category":"wyłączony","last_active":null}'
B_ON="{\"category\":\"gra\",\"last_active\":\"$(iso 60)\"}"
st() { GW_MAC_IDLE="$1" GW_PRESENCE_JSON="$2" GW_BEBOK_JSON="$3" bash "$GW" --state; }
[ "$(st 20 "$P_OFFICE" "$B_OFF")" = mac-active ] || fail "#1 phone with the mac + input"
[ "$(st 20 "$P_BED" "$B_OFF")" = mac-active ] || fail "#2 phone on the bedroom AP, Greg at the desk"
[ "$(st 200 "$P_LIV" "$B_OFF")" = home-away-from-mac ] || fail "#2b cat on the keyboard, Greg downstairs"
[ "$(st 200 "$P_FUN" "$B_OFF")" = home-away-from-mac ] || fail "#2c cat on the keyboard, Greg in the fun room"
[ "$(st 900 "$P_OFFICE" "$B_OFF")" = home-away-from-mac ] || fail "#3 in the office, mac idle 15 min"
[ "$(st 20 "$P_CABLE" "$B_OFF")" = mac-active ] || fail "#4 macbook zone unknown: phone at home + input"
[ "$(st 200 "$P_OUT" "$B_OFF")" = out ] || fail "#5 phone gone"
[ "$(st 900 "$P_FUN" "$B_ON")" = bebok ] || fail "#6 bebok in use"
[ "$(st 600 "$P_CABLE" "$B_ON")" = bebok ] || fail "#7 bebok input fresher than the mac"
[ "$(GW_MAC_LOCKED=true st 20 "$P_OFFICE" "$B_OFF")" = home-away-from-mac ] || fail "#8 screen locked"
# A Mac in active use wins over zones and BEBOK (the 2026-12-07 signal set: idle 40 s, BEBOK "inne" 10 s ago, both in fun_room).
P_FUN2='{"phones":{"greg":"fun_room"},"devices":{"macbook":"fun_room"}}'
B_INNE="{\"category\":\"inne\",\"last_active\":\"$(iso 10)\"}"
[ "$(st 40 "$P_FUN2" "$B_INNE")" = mac-active ] || fail "#14 mac idle 40 s beats bebok + zones"
[ "$(st 20 "$P_LIV" "$B_ON")" = mac-active ] || fail "#14b mac idle 20 s, phone downstairs, bebok busy"
[ "$(st 20 "$P_OUT" "$B_OFF")" = mac-active ] || fail "#14c mac idle 20 s, phone gone"
[ "$(GW_MAC_LOCKED=true st 40 "$P_FUN2" "$B_INNE")" = bebok ] || fail "#14d locked is not active"
[ "$(st 200 "$P_FUN2" "$B_INNE")" = bebok ] || fail "#14e idle 200 s: old rules still apply"
bash "$GW" set bebok 30 >/dev/null; [ "$(st 40 "$P_FUN2" "$B_INNE")" = bebok ] || fail "#14f override above active"; bash "$GW" clear
# Dead sources: never an error, the state from what is left, errors listed.
j=$(GW_MAC_IDLE=900 GW_PRESENCE_JSON= GW_BEBOK_JSON= bash "$GW")
[ "$(jq -r .state <<<"$j")" = out ] || fail "#9 nothing known: $j"
[ "$(jq -r '.errors | length' <<<"$j")" = 2 ] || fail "#9 errors: $j"
[ "$(jq -r .ask <<<"$j")" = phone ] || fail "#9 ask"
# Greg's own words win until they expire.
bash "$GW" set office 30 >/dev/null || fail "#10 set"
[ "$(st 20 "$P_OFFICE" "$B_OFF")" = office ] || fail "#10 override"
[ "$(GW_NOW=$(( GW_NOW + 1900 )) st 20 "$P_OFFICE" "$B_OFF")" = mac-active ] || fail "#11 override expired"
bash "$GW" set nowhere 2>/dev/null && fail "#12 unknown state accepted"
bash "$GW" set bebok >/dev/null; bash "$GW" clear
[ "$(st 20 "$P_OFFICE" "$B_OFF")" = mac-active ] || fail "#13 clear"
echo PASS
