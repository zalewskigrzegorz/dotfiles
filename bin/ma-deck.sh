#!/bin/bash
# Stream Deck -> Music Assistant (lab). Token: ~/.local/state/dotfiles/secrets/music-assistant-token
#   ma-deck.sh to <player_id>   move the current queue to that speaker and play
#   ma-deck playpause | vol up|down   on the speaker last picked with "to"
set -u
export PATH=/opt/homebrew/bin:/usr/bin:/bin
TOK="$HOME/.local/state/dotfiles/secrets/music-assistant-token"
STATE="$HOME/.local/state/ma-deck"; mkdir -p "$STATE"
LOG="$STATE/log"
api() { # api <command> <json args>
  curl -s -m 10 -H @<(printf 'Authorization: Bearer %s\nContent-Type: application/json\n' "$(<"$TOK")") \
    -d "{\"message_id\":\"deck\",\"command\":\"$1\",\"args\":$2}" http://192.168.50.10:8095/api
}
last() { cat "$STATE/last" 2>/dev/null; }
echo "$(date +%FT%T) $*" >> "$LOG"
case "${1:-}" in
  to)
    target=$2
    # source: a playing queue, else paused, else any with a current item; never the target itself
    src=$(api player_queues/all '{}' | jq -r --arg t "$target" '
      [.[] | select(.queue_id != $t and .current_item != null)]
      | (map(select(.state=="playing")) + map(select(.state=="paused")) + .)[0].queue_id // empty')
    echo "$target" > "$STATE/last"
    if [ -n "$src" ]; then
      api player_queues/transfer "{\"source_queue_id\":\"$src\",\"target_queue_id\":\"$target\",\"auto_play\":true}" >> "$LOG"
    else
      api player_queues/play "{\"queue_id\":\"$target\"}" >> "$LOG"
    fi ;;
  playpause) api player_queues/play_pause "{\"queue_id\":\"$(last)\"}" >> "$LOG" ;;
  vol) api "players/cmd/volume_${2:-up}" "{\"player_id\":\"$(last)\"}" >> "$LOG" ;;
  *) echo "usage: ma-deck.sh to <player_id> | playpause | vol up|down" >&2; exit 2 ;;
esac
echo >> "$LOG"
