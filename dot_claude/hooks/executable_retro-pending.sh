#!/usr/bin/env bash
# retro-pending — remember non-trivial sessions that never got a /retro, and
# nudge the next session in the same repo to run `/retro outcome <id>`.
#
#   SessionEnd   → retro-pending.sh end     (records this session if it was non-trivial)
#   SessionStart → retro-pending.sh start   (prints pending sessions for this cwd into context)
#
# Non-trivial = ≥ MIN_PROMPTS human prompts OR ≥ MIN_TOOLS tool calls (an
# autonomous session has one prompt and hundreds of tool calls).
#
# State: $XDG_STATE_HOME/dotfiles/retro-pending.tsv  (date \t session_id \t summary \t cwd)
# A SessionEnd hook's stdout is never shown, so the reminder is deferred to the
# next SessionStart, whose stdout lands in Claude's context.
set -uo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
FILE="$STATE_DIR/retro-pending.tsv"
MIN_PROMPTS=6
MIN_TOOLS=40
MAX_AGE_DAYS=14
SHOW=3

command -v jq >/dev/null 2>&1 || exit 0
mkdir -p "$STATE_DIR"
touch "$FILE"

input="$(cat)"
sid="$(jq -r '.session_id // empty' <<<"$input")"
cwd="$(jq -r '.cwd // empty' <<<"$input")"
[[ -n "$sid" && -n "$cwd" ]] || exit 0

cutoff="$(date -v-"${MAX_AGE_DAYS}"d +%F 2>/dev/null || date -d "-${MAX_AGE_DAYS} days" +%F)"

# Only `end` writes, under flock. `start` runs on every turn of every session
# (nudge-band), and when it rewrote the file through a shared .tmp, concurrent
# runs emptied it: 8 pending rows went to 1 on 2026-11-16.
drop_sid() { awk -F'\t' -v s="$1" '$2 != s' "$FILE" >"$FILE.$$" && mv "$FILE.$$" "$FILE"; }
prune() { awk -F'\t' -v c="$cutoff" '$1 >= c' "$FILE" >"$FILE.$$" && mv "$FILE.$$" "$FILE"; }

case "${1:-}" in
  end)
    exec 9>"$FILE.lock"
    flock -w 15 9 2>/dev/null || true
    tp="$(jq -r '.transcript_path // empty' <<<"$input")"
    [[ -n "$tp" && -r "$tp" ]] || exit 0
    # Human prompts: `type: user` entries whose content is a string, or an array
    # of text blocks without a tool_result (pasted images etc.). One JSON line each.
    prompts="$(jq -c '
      select(.type=="user") | .message.content
      | if type=="string" then .
        elif type=="array" and (any(.[]; .type=="tool_result") | not) then ([.[] | .text? // empty] | join(" "))
        else empty end
      | select(length > 0)' "$tp" 2>/dev/null)"
    n_prompts="$(printf '%s\n' "$prompts" | sed '/^$/d' | wc -l | tr -d ' ')"
    n_tools="$(jq -c 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use") | .name' "$tp" 2>/dev/null | wc -l | tr -d ' ')"
    # A session that ran /retro clears the sessions it replayed, and is not itself pending.
    # Typed as text (`claude -p "/retro …"`) the prompt is the literal string; the
    # interactive slash command renders as
    #   <command-name>/retro:retro</command-name>\n<command-args>outcome <id> …</command-args>
    # so match both shapes.
    ran_retro=0
    if printf '%s\n' "$prompts" | grep -qE '^"/retro\b|<command-name>/retro(:retro)?</command-name>'; then
      ran_retro=1
      # Ids it worked on: named after `outcome` in a prompt or command-args, or
      # referenced by any tool call (a sweep over a pending transcript reads
      # <id>.jsonl). Deliberately not the nudge text — that lists every pending id
      # and would clear sessions nobody looked at.
      done_sids="$( {
        printf '%s\n' "$prompts" | grep -oE 'outcome [0-9a-f-]{36}' | awk '{print $2}'
        jq -r 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use") | .input | tostring' "$tp" 2>/dev/null \
          | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
      } | sort -u)"
      for done_sid in $done_sids; do
        [[ "$done_sid" != "$sid" ]] && drop_sid "$done_sid"
      done
    fi
    if [[ "$ran_retro" -eq 0 ]] && { [[ "$n_prompts" -ge "$MIN_PROMPTS" ]] || [[ "$n_tools" -ge "$MIN_TOOLS" ]]; }; then
      drop_sid "$sid"
      printf '%s\t%s\t%s prompts, %s tool calls\t%s\n' "$(date +%F)" "$sid" "$n_prompts" "$n_tools" "$cwd" >>"$FILE"
    fi
    prune
    ;;
  start)
    # Saturday only (Greg, 2026-12-14): big retros burn tokens, Saturday has spare weekly quota.
    # RETRO_PENDING_DOW fakes the weekday for a check; the pending list stays untouched.
    [[ "${RETRO_PENDING_DOW:-$(date +%u)}" == 6 ]] || exit 0
    # One cross-repo line. Greg asked for a single sweep, not a nudge per repo
    # (2026-09-29): `/retro-backlog` runs every pending id in one batch.
    rows="$(awk -F'\t' -v s="$sid" -v c="$cutoff" '$2 != s && $1 >= c' "$FILE")"
    [[ -n "$rows" ]] || exit 0
    total="$(printf '%s\n' "$rows" | wc -l | tr -d ' ')"
    repos="$(printf '%s\n' "$rows" | awk -F'\t' '{ print $4 }' | sort -u | wc -l | tr -d ' ')"
    here="$(printf '%s\n' "$rows" | awk -F'\t' -v c="$cwd" '$4 == c' | wc -l | tr -d ' ')"
    echo "retro-pending: $total session(s) in $repos repo(s) never got a /retro ($here in this repo). \`/retro-backlog\` sweeps them all in one batch (Sonnet, ~1.5 min per session wall clock / 6). Load the \`retro-adapter\` skill before any /retro."
    ;;
  *)
    echo "usage: retro-pending.sh end|start  (hook JSON on stdin)" >&2
    exit 2
    ;;
esac
