#!/bin/bash
# PLN/USD from the public NBP API (no key): the last 30 mid rates give the rate, the trend and the chart. Bash 3.2, curl, jq.
# Notifies when the rate leaves its 30-day range (a new 30-day high or low); an optional fixed threshold adds a crossing alert.
JQ="$(command -v jq || echo /usr/bin/jq)"
every="${GZYMS_OPT_EVERY:-3600}"; case "$every" in ''|*[!0-9]*|0) every=3600;; esac
thr="${GZYMS_OPT_THRESHOLD:-}"; case "$thr" in *[!0-9.]*) thr="";; esac
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/gzyms"; mkdir -p "$CACHE"
URL='https://api.nbp.pl/api/exchangerates/rates/a/usd/last/30/?format=json'
notify() { "$JQ" -nc --arg id "$1" --arg t "$2" --arg b "$3" '{notify: {id: $id, title: $t, body: $b, level: "warning", sound: "message"}}'; }
poll() {
  local res rate date range side prev
  res=$(curl -fsS --max-time 20 "$URL" 2>/dev/null)
  rate=$("$JQ" -r '.rates[-1].mid // empty' <<< "$res" 2>/dev/null)
  date=$("$JQ" -r '.rates[-1].effectiveDate // empty' <<< "$res" 2>/dev/null)
  if [ -z "$rate" ]; then
    echo "{\"item\":{\"id\":\"pln-usd\",\"text\":\"USD ?\",\"icon\":\"dollarsign.circle\",\"expect\":$every,\"error\":\"NBP did not answer. Check the network. Trying again in a while.\"}}"
    return
  fi
  # "high <old max>" / "low <old min>" when today's rate is outside the 29 days before it; once per NBP date.
  range=$("$JQ" -r '[.rates[].mid] as $v | $v[:-1] as $p | $v[-1] as $r
    | if ($p | length) < 2 then "" elif $r > ($p | max) then "high \($p | max)" elif $r < ($p | min) then "low \($p | min)" else "" end' <<< "$res")
  if [ -n "$range" ] && [ "$(cat "$CACHE/pln-usd.range" 2>/dev/null)" != "$date ${range%% *}" ]; then
    notify pln-usd-range "USD at a 30-day ${range%% *}" "Now $rate PLN, the 30-day ${range%% *} was ${range#* } (NBP, $date)."
    echo "$date ${range%% *}" > "$CACHE/pln-usd.range"
  fi
  if [ -n "$thr" ]; then
    side=$(awk -v r="$rate" -v t="$thr" 'BEGIN{print (r>=t)?"above":"below"}')
    prev=$(cat "$CACHE/pln-usd.side" 2>/dev/null)
    [ -n "$prev" ] && [ "$prev" != "$side" ] && notify pln-usd-cross "USD crossed $thr PLN" "Now $rate PLN ($side the threshold)."
    echo "$side" > "$CACHE/pln-usd.side"
  fi
  local color=overlay arrow=minus
  prev=$("$JQ" -r '.rates[-2].mid // empty' <<< "$res" 2>/dev/null)
  if [ -n "$prev" ]; then
    case $(awk -v r="$rate" -v p="$prev" 'BEGIN{print (r>p)?"up":(r<p)?"down":"flat"}') in
      up) color=green arrow=arrow.up;; down) color=red arrow=arrow.down;; esac
  fi
  # The popup: the rate with its change over 1, 7 and 30 days, the 30 rates as a chart, min, max and average.
  # The chart takes one reference line: the fixed threshold when set, else the 30-day edge the rate is nearer to.
  "$JQ" -c --arg color "$color" --arg arrow "$arrow" --arg thr "$thr" --argjson e "$every" '
    def r4: . * 10000 | round / 10000;
    def day: strptime("%Y-%m-%d") | mktime | strftime("%e %b") | ltrimstr(" ");
    [.rates[].mid] as $v | [.rates[].effectiveDate] as $d | $v[-1] as $r | ($thr | tonumber? // null) as $t
    | ($v | min) as $lo | ($v | max) as $hi
    | def ch($n; $l): ($r - $v[-1 - $n] | r4) as $x
        | {label: $l, text: ((if $x > 0 then "+" else "" end) + ($x | tostring)), color: (if $x > 0 then "green" elif $x < 0 then "red" else "overlay" end)};
    {item: {id: "pln-usd", text: ":\($arrow)@\($color): \($r)", icon: "dollarsign.circle", color: $color, expect: $e,
      tooltip: ("USD = \($r) PLN (NBP, \($d[-1])). Previous day \($v[-2]). 30 days: \($lo) to \($hi)." + (if $t then " Threshold \($thr)." else "" end)),
      menu: [
        {value: "\($r)", color: $color, unit: "PLN per USD · NBP, \($d[-1] | day)",
         deltas: [ch(1; "1 d"), ch(5; "7 d"), ch(($v | length) - 1; "30 d")]},
        {chart: {values: $v, labels: [$d[] | day], color: "sky",
          line: (if $t then {value: $t, label: "threshold"} elif ($hi - $r) <= ($r - $lo) then {value: $hi, label: "30-day max"} else {value: $lo, label: "30-day min"} end)}},
        {stats: [{label: "min", value: ($lo | tostring)}, {label: "max", value: ($hi | tostring)},
                 {label: "avg", value: ($v | add / length | r4 | tostring)}]}]}}' <<< "$res"
}
( while :; do poll; sleep "$every"; done ) & loop=$!
cat >/dev/null   # stdin ends: Gzyms is gone
kill $loop 2>/dev/null
