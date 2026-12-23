---
description: >-
  Greg's plain-text Polish brief of what waits on him in Slack (DMs, mentions,
  threads, #dev and #general) and in mail (all Spark accounts), plus today's
  calendar and one line of home/weather. Audio via ElevenLabs only on request
  (`/brief tts`). Run it only when Greg asks for his brief.
---

# brief

> **Private work context — READ FIRST:** `~/.local/state/dotfiles/secrets/work-context.md` (*work-context*: Greg's Slack user ID, the `#dev` and `#general` channel IDs under "Slack — daily-brief per-channel filter", roster). Shell: `source ~/.local/state/dotfiles/secrets/work.env`.

Triggers: "brief", "daily brief", "morning brief", "co dziś", "co na dziś", "co mam na slacku i w mailu", `/brief` (was `/daily-brief`).

Arguments: none → text only, new items only (see No repeats). `all` → also what earlier briefs showed. `tts` (or a follow-up "przeczytaj" / "czytaj na głos") → read it aloud, see TTS. `<N>d` → widen the Slack window (default 5 d) and the mail window (default 3 d).

## By voice (a voice-inbox case)

The result is a `raport` (g-orch `references/voice-inbox.md`), not a digest: "Na głos", up to 1500 characters, gives every
item with who, what they want, since when and what next, the most urgent first. The whole brief goes to
`--details-file`. It is the company's Slack: private items (private mail, health, home, payments, car) stay neutral,
no client names.

## Output contract

Plain Polish text in the terminal, no audio, no persona, no jokes, no preamble, no closing line. Four blocks in this order, a block with nothing in it is omitted (not "nic nowego"): `SLACK`, `MAIL`, `DZIŚ`. Max ~35 lines. One line per item: **who (full name) + where + when + what they want**. Coworkers by full name from the `work-people` matrix, never a login or a bare first name. Links stay as plain URLs. Nothing found anywhere → one line: `Cicho: nic nie czeka na Ciebie na Slacku ani w mailu.`

```
SLACK
Czeka na Ciebie:
- <Imię Nazwisko> (DM, dziś 08:04): prosi o ponowne spojrzenie na <link do PR>
- <Imię Nazwisko> (DM, wczoraj 12:11): propozycja designu, pyta o opinię
Wzmianki:
- <Imię Nazwisko> (#<kanał>, 30.11): rerun przeszedł, pierwszy padł przez race w deployu
Wątki:
- #<kanał>, <Imię Nazwisko> odpisał po Tobie: <jedno zdanie>
#dev: <Imię Nazwisko>: nowa wersja frameworka wyszła. <Imię Nazwisko>: zasada do changelogów.
#general: przypomnienie o ankiecie.

MAIL
- <Nadawca> (iCloud, 2.12): e-faktura nr <numer>, w załączniku
- <Nadawca> (gmail, 2.12): zamówienie czeka na weryfikację płatności
- <Imię Nazwisko> (praca, 1.12): zaproszenie na spotkanie, 15.12 14:30

DZIŚ
16:00 <spotkanie>. Odbiór odpadów segregowanych. Od 15:00 marznący deszcz, wieczorem mgła.
```

## Slack

Deferred MCP: `ToolSearch("select:mcp__claude_ai_Slack__slack_search_public_and_private,mcp__claude_ai_Slack__slack_read_channel")` first, never conclude it's absent. **Channels and threads are read with `bin/slack-channel-read`, not the MCP** (`slack_read_channel` on a channel and `slack_read_thread` return `invalid_union`; DM reads in step 1 stay on the MCP): `slack-channel-read <CHANNEL_ID> <since>` → JSON of messages since the date, each with its thread replies; `slack-channel-read --thread <CHANNEL_ID> <thread_ts>` → one thread, root first. Users come as IDs: map them with `work-people`. Never print the token. Always `include_bots: false` (search), `limit ≤ 20`, `response_format: "concise"` unless a step says otherwise. `<GREG_ID>` = Greg's user ID from work-context; `<since>` = today minus the window (`YYYY-MM-DD`).

1. **DMs waiting on Greg.** `query: "to:me after:<since>"`, `channel_types: "im,mpim"`. For every distinct partner (user ID from the result) call `slack_read_channel` with `channel_id = <that user ID>`, `limit: 3`. Waiting = the newest message is the partner's, not Greg's. Drop a last message that is only thanks, "ok" or a reaction; keep the rest with one line on what they want ("prosi o…", "pyta o…", or "bez pytania" for a plain statement).
2. **Mentions.** `query: "<@<GREG_ID>> after:<since>"`, public and private channels. Keep a mention Greg has not answered in that thread or channel since.
3. **Threads Greg is in.** `query: "from:<@<GREG_ID>> after:<since>"`, `response_format: "detailed"`, channels only. The `Permalink` carries `thread_ts=<root>`; for each distinct root (max 6) `slack-channel-read --thread <channel ID from the permalink> <root>`. Keep threads where the last reply is someone else's and newer than Greg's last message; one sentence on what was said. `thread_not_found` or an `invalid_union` error on one thread → skip it, say nothing.
4. **`#dev` and `#general`** (the only channels read; IDs from work-context). `slack-channel-read <CHANNEL_ID> <since 2 days ago>` each, replies included. Keep announcements, incidents, rules and tooling changes from the last 2 days. Skip bots (Academy reminders), social posts, birthdays, jokes, answers to something already settled in the thread. Max 3 lines for `#dev`, 1 for `#general`. The script fails (`slack error: …`, exit 1) → one line `Slack: nie udało się odczytać (<błąd>)`, no fallback to search (it returns only social posts).

Order inside `SLACK`: waiting on Greg (oldest first), mentions, threads, `#dev`, `#general`. A person who appears in more than one list gets one line.

## Mail

Spark archives automatically, so the Inbox is almost always empty: read **all folders of all accounts** (work, gmail, iCloud), not `Inbox`.

```bash
spark search --filter "newer_than:3d" --page-size 50      # no --in = every folder, every account; Trash/Spam/Blocked excluded
spark email <id>                                          # only when the subject alone doesn't say what is wanted
```

Keep only what makes sense for a person:
- mail from humans (also replies to Greg's own mail), customer and vendor replies;
- calendar: invitations, changes, cancellations;
- comments, shares and mentions in documents;
- things that need action: invoices, payments, deadlines, a parcel with a problem, anything from a bank, tax office, ZUS, leasing, insurer, a security incident at a vendor Greg uses.

Drop: marketing, promotions, newsletters, digests, product-update and pricing notices, ratings and survey requests, login links, receipts and order/shipping notifications with nothing wrong, a flow that is already finished (parcel collected), mail Greg sent to himself, family-app activity reports, meeting-notes bots. Snoozed mail in `Later` stays untouched. A thread with several messages is one line. One line each: `<sender> (<account: praca|gmail|iCloud>, <date>): <what, and the action if there is one>`. Newest first, max 10. Never open attachments, never reply, archive or mark anything.

## Dziś

One block, 1–3 lines, skip what is empty.

- **Calendar:** `spark events` (today, from now). Read every entry's `Calendar:` and `Attendees:`, never truncate. Drop silently events on `Familijne`, `Home`, `Team: Dom` and holiday calendars, and the all-day `Home` marker, unless Greg is an invited attendee of something else. One line: time + title; an external attendee adds their company.
- **Dom (Homey `home_report`, kinds `alarms`, `waste`, `pets`)**, only what needs action: litter box full (Lucy, `Lucy Room`), low battery on a pet tracker (Daisy, Buffy by name), no walk in 24 h (`in_geofence` true and `lastUpdated` older than 24 h), waste collection today or tomorrow with the types, pollen alert (`alarm_generic.plesnie` on `Pylenie`: "antyhistamina przed wyjściem"), `alarm_virus`, smoke or water alarms. Drop silently: Garden plant sensors, the mower, battery 0% on plants, connectivity, `alarm_contact` (Garden Door is open every morning on purpose).
- **Pogoda** only on an anomaly: `curl -s "wttr.in/Tarnowskie+Gory?format=j1"`, range > 7 °C, any hour `chanceofrain` > 50, rain/snow/hail/freezing rain/fog, below 0 °C or above 28 °C. Say the window ("od 15:00 marznący deszcz").

No walk-window planner, no USD, no air quality, no Tina, no git activity, no Hindsight callbacks, no Reminders export. Dropped on purpose (Greg, 2026-12-03): PRs live in Gzyms, the Rick persona and default audio are gone.

## TTS (on request only)

Only for `/brief tts` or a follow-up asking to read it. Never by default, never without the text first.

1. Show the text brief, then write a spoken version of it: natural, conversational Polish prose for a normal voice, 150–300 words, short sentences, no list markers, no URLs, no IDs, no `[bracket]` audio tags (v2 reads them aloud). Coworkers by full name. **No digits at all**: numbers, dates and clock times as words ("piętnastego grudnia o czternastej trzydzieści"), and anything a Polish voice would mangle spelled the way it is pronounced (a name with a digit, an acronym, a domain: "Łan Pasłord", "el de e", "Pyszne kropka pe el"). Check `[[ "$SPOKEN" =~ [0-9] ]]` is false before the call.
2. Never `op read` (Touch ID mid-brief): the key is `$ELEVENLABS_API_KEY` from `chezmoi apply`; empty → "TTS pominięte: brak ELEVENLABS_API_KEY w env" and stop.

```bash
KEY="$ELEVENLABS_API_KEY"; [ -z "$KEY" ] && { echo "TTS pominięte: brak ELEVENLABS_API_KEY w env"; exit 0; }
VOICE="8EWWaNTDrqObI22Gvo1q"     # "Aleksandra - Urgent and Inviting", Polish female (picked by Greg 2026-12-03); before: Bartlomiej v2 DTZOFDiEo6RpVklQfFpj; others: Magdalena N0GCuK2B0qwWozQNTS8F, Julia 3U1eLgixPqHuRDH10Wyb
MODEL="eleven_multilingual_v2"   # NOT eleven_v3: v3 drifts the voice between takes (2026-06-15)
mkdir -p ~/Documents/briefings; OUT=~/Documents/briefings/$(date +%Y-%m-%d-%H%M%S)-daily-brief.mp3
curl -sS -X POST "https://api.elevenlabs.io/v1/text-to-speech/$VOICE" -H "xi-api-key: $KEY" -H "Content-Type: application/json" \
  -d "$(jq -n --arg t "<SPOKEN_TEXT>" --arg m "$MODEL" '{text:$t, model_id:$m, voice_settings:{stability:0.7, similarity_boost:0.8, style:0, use_speaker_boost:true}}')" \
  --output "$OUT" && test -s "$OUT" && afplay "$OUT"
printf '%s\n' "<SPOKEN_TEXT>" > "${OUT%.mp3}.txt"    # transcript next to the mp3 (`brief ls` previews it)
```

`voice_settings` match Greg's tuned ElevenLabs sliders (2026-06-15). A failed call: report the HTTP error text from the `--output` file (`head -c 300`), no retry loop.

## 1:1 agenda → Obsidian (auto, silent)

A `spark events` entry is a 1:1 when the title has `1:1`/`1on1`/`one-on-one`/`one on one`, is `<A>:<B>` or `<A> / <B>`, has `Catch up with`/`Sync with`/`Spotkanie z`, or `Attendees:` is exactly Greg + one. Take the other person's first name, matched to the roster or an existing folder under `10 - Projects/1:1/`; new name → new folder and a file with one H1. Mention it in `DZIŚ` in one clause ("agenda 1:1 z <full name> w Obsidianie").

```bash
VAULT="$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Knowlage"
FILE="$VAULT/10 - Projects/1:1/$PERSON/11 $PERSON.md"; TODAY="$(date +%Y-%m-%d)"
# Newest on top: the agenda goes above the first dated section, under the H1.
if ! grep -qF "## $TODAY — Agenda (daily-brief)" "$FILE" 2>/dev/null; then
  mkdir -p "$(dirname "$FILE")"
  [ -f "$FILE" ] || printf '# %s — 1:1\n\n> Jedna notatka na osobę. Nowe rzeczy na górze, stare schodzą w dół.\n' "$PERSON" > "$FILE"
  export SEC="$(printf '## %s — Agenda (daily-brief)\n\n%s\n' "$TODAY" "<bullets>")"
  awk '!done && /^## /{print ENVIRON["SEC"]; print ""; done=1} {print} END{if(!done){print ""; print ENVIRON["SEC"]}}' "$FILE" > "$FILE.tmp" && mv "$FILE.tmp" "$FILE"
fi
```

Bullets (Polish, one actionable line each, ≤ 12 words, no notes section), from what this run already read plus `gh search prs --involves <their GitHub login> --state open --owner "$WORK_GITHUB_ORG"` and Hindsight `recall` (`max_tokens=512`) on their name: PRs where they review or last commented on Greg's work, Slack threads where they pinged him or he owes a reply, mutual action items. Nothing → `- Brak konkretnych tematów, spytaj o blokery i co potrzebuje`. Write fails (iCloud, non-Mac) → skip silently.

## No repeats (Greg, 2026-12-03: "tylko nowe, zero powtórek")

A brief shows only what no earlier brief showed. State: `~/.local/state/brief/seen.txt`, one key per line with the date it was shown: `<YYYY-MM-DD>\t<key>`.

- Keys: Slack message `slack:<channel or DM partner ID>:<message time "YYYY-MM-DD HH:MM:SS">`, mail `mail:<spark id>` (a thread: the id of its newest message), calendar `cal:<event id>`, home `home:<kind>:<date>` (waste, pollen, alarms: once per day).
- Before writing the brief, drop every item whose key is in the file. A DM partner who wrote again after the seen message is new (the new message has a new key).
- After the text is shown (TTS or not), append the keys of every line shown, then keep only the last 30 days: `awk -v d="$(date -v-30d +%F)" '$1 >= d' seen.txt > seen.tmp && mv seen.tmp seen.txt`.
- Nothing new anywhere → `Cicho: nic nowego od ostatniego briefu.`
- `/brief all` ignores the file for one run (and still appends).

## Anti-hallucination

Report only what the sources show. A next step only when mechanical (`prosi o…`, `czeka na odpowiedź`). Unconfirmable → drop the line. A source that failed (MCP error, spark down) → one line in the block: `Slack: nie udało się odczytać (<błąd w 5 słowach>)`, never a guess.
