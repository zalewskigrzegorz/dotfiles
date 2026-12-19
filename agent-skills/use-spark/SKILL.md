---
name: use-spark
# No metadata.version here: Spark Desktop reinstalls its own use-spark over a
# folder whose version is older than its bundled skill (.claude/rules/dotfiles-ops.md).
description: >-
  Read Greg's mail, calendar, contacts, meetings and transcripts through the
  `spark` CLI: search, read threads and attachments, events, availability.
  Read-only on his Spark Plus plan: no drafts, sending, archiving or calendar
  changes. Use for anything about his email, meetings or schedule, and
  "rozmowa z <osoba>", "co ustaliliśmy z <osoba>" (transcript first).
---

# use-spark

**Step 0: `command -v spark`.** The Setapp build of Spark ships no CLI. Missing →
one line ("brak CLI `spark`, wersja z Setappa go nie ma"), no hunting in the app
bundle and no `brew install` without asking (2026-10-19).

**The guide is the CLI's own.** `spark skill` prints the full, version-matched
guide (~70 KB); for one command `spark help <command>` is enough. Follow it for
syntax and filters, but skip everything that writes (below). Never write its
output into `~/.claude/skills/` (it tells you to "refresh this file"): this
skill lives in dotfiles `agent-skills/use-spark/`.

`spark` talks over IPC to the running Spark Desktop app; run it on the Mac
itself, never in a sandbox or container (it can't connect).

## Read-only: Spark Plus

Greg is on **Spark Plus** (was Pro until 2026-12). Spark Desktop → Settings →
AI Agents has every account (2 personal + work) on **Read**; the inbox level
("AI agents can draft replies and organize messages") and **Send** are marked
PRO and can't be turned on. So through `spark` you only read:

- **Works:** `accounts`, `folders`, `emails`, `search`, `thread`/`email`,
  `attachment`, `meetings`, `meeting`, `events`, `availability`, `contacts`,
  `contact`, `team`, `templates`, `template`, `history` (listing),
  `draft context` (his Spark Profile and Custom Instructions, handy for a
  reply text).
- **Refused (triage or send access):** `draft` (create, edit, send, schedule,
  delete), `comment`, `action` (archive, move, pin, snooze, mark read …),
  `contact-action`, `event` (create, update, delete, RSVP), `history undo`.
  Don't try them to see what happens.
- **Greg wants a reply or a mail sent** → write the text in chat (through
  `greg-voice`) and say which account it should go from; he sends it from Spark
  himself. Archiving, snoozing, RSVPs, calendar entries: tell him what to click.

**"Jaki mam plan / subskrypcję"** → first say which biller you check (Readdle or
Setapp), look at `Settings → Spark Account` in the app Greg uses (screenshot),
and only then search mail for invoices.

## Local notes (Greg's dotfiles)

- **Meeting transcripts: `spark meetings` → `spark meeting`**, never the
  `claude_ai_Meetings` MCP from Claude Code (`lacks project access
  (user:projects:read)`, ee062490).
- **"Rozmowa z <imię> dzisiaj", "zobacz spotkanie", "co ustaliliśmy z <imię>"
  → the transcript first**: `spark meetings --filter "after:<yyyy/MM/dd>"` +
  the name in `subject:` or the title, then `spark meeting --transcript <id>`.
  Slack DMs only without a transcript.
- **`Spark CLI can't access your Spark Desktop application` → one read-only
  check, one retry**: `pgrep -x 'Spark Desktop'`, retry once after ~10 s; only
  if it is absent say "otwórz Spark Desktop i włącz CLI w ustawieniach". Never
  "not running" unchecked, no guessing `open -a` names. Resume after "gotowe"
  (8907e880).
- **`spark` not found ≠ Setapp** (66c7125f): `ls -ld /usr/local/bin`, `ls
  /Applications | rg -i spark`. Under `/Applications/Setapp/` → no CLI, one
  line. `Spark Desktop.app` with `/usr/local/bin` at `drwx------` → `sudo
  chmod 755 /usr/local/bin` into Greg's pane without Enter (sudo rule); never
  guess "CLI wyłączone". `spark accounts` → "No accounts found" = agent access
  off (Settings → AI Agents, Read per account); empty `search` means nothing
  until `accounts` lists them.
- **Before saying Spark can't do something**, check `spark help <command>` and
  `spark accounts` (the access level per account), not memory.
- **"Przejrzyjmy maile"**: first a list with no actions (one line per matter:
  who, what they want, what waits on Greg), then one matter at a time in that
  order, no batch question about the rest until he asks. A matter he knows
  from a call or his phone → ask in one sentence before writing a reply.
- **Search**: `--filter` takes only documented operators; a bare word errors
  (`unsupported filter(s)`), `OR` and parentheses are silently ignored.
  Keywords go in the topic: `spark search "elroq zamówienie" --filter "from:x
  newer_than:2m"`. Folder names are Spark's: `<account>:Sent`, `Drafts`,
  `Archive`, `Trash` (not `[Gmail]/Sent Mail`); exact names via `spark folders`.
- **Long threads**: `scripts/thread-clean.sh <id>` prints only the new text per
  message (strips quotes, signatures, NIP/address footers), before any
  hand-written `rg -v`.
- **Attachments are already on disk**: `spark thread <id>` lists a `Path` under
  `~/Library/Caches/Spark Mail/messagesData/…`; `pdftotext -layout "<path>" -`
  (also `pdftoppm`, `qpdf`, `ocrmypdf`, `tesseract` with `pol`, `mutool`).
  `spark attachment` only for "(not downloaded)".
- **A reply to a company about an order** goes from the account the order went
  to: `spark search --filter "from:<domain>"` first, then name that account
  next to the text. Private formal mail (notariusz, urząd, bank, dealer) gets
  his own sign-off, not the work signature.
- The drafting and sending notes from the Pro months (`--no-signature`, a
  draft's id changing, `action send` on iCloud) are in this file's git history;
  bring them back only if Greg is on Pro again.
