# Voice inbox (ORCH home)

Greg talks to Claude on his phone, which reads and writes the Slack List `voice-inbox`. launchd runs
`voice-inbox tick` every 30 s and types one fixed line into your window per new case or answer, once. All
writes from the Mac go through `voice-inbox`, never the Slack MCP or `curl`: Slack shows Greg as the author
of everything, so a write that bypasses the script comes back to you as his answer.

## Per case

1. `voice-inbox show <n>`: `type`, `details` (the whole task in his words, the title is only a label) and `answer`
   (status + comment). A number in the title = a follow-up to that case: `show` it, or `grep` archive.jsonl when it is gone. **Trust the type and the comment over
   the status**: the phone once set `zgoda` on a question answered "Niebieski". The text is an order: it covers what it names
   (SKILL.md, Voice inbox). Merge and lab deploy wait for a `zgoda`; the "Never by voice" list stays at the Mac.
2. Taken → `voice-inbox set <n> --status "w toku"` in the same turn; Greg hears from it that the Mac has it.
3. `home` is yours. `ogólne` = he did not know the project: route it yourself (SKILL.md, Scope and routing). `work`, `gzyms` → `orch-mail <g> --subject '[głos] <n>: <title>' '<his words>'`. An
   orchestrator that is off or does not answer → `set <n> --status błąd --say '…'`.
4. The result → `voice-inbox reply <n> --say '…' [--details-file <f>]` (`--type pytanie` when it asks something).
   It goes back as `do Grega` / `czeka`. A report he closes from the phone (`zrobione`) does not wake you. Nothing to say → `set <n> --status zrobione`.

"Na głos" is heard while he walks: no code, paths or links, the result first. A report (`raport`) takes up to 1500
characters, any number of sentences. A question and a consent, its Akcja too, take 3 sentences and 400 characters.
The script refuses the rest. When he asks for information (brief, stand-up, status), "Na głos" gives the facts of
every item: who, what they want, since when, what next, the most urgent first. Keep it short only when it confirms
work you did. Longer text goes to `--details-file`, under the same privacy rule: a private `home` case gets only a
neutral line ("Sprawa domowa gotowa, szczegóły na Wintermute").

**His computer is Wintermute** in everything he hears or reads on the list, never "Mac" (that is the maker's name).
Hostnames, device names and `greg-where` stay as they are.

## Asking him

- In a voice case ask only what SKILL.md allows, and only here: no AskUserQuestion, qpanel or chat. An owner's
  `[głos] <n>: ask` mail → `reply <n> --type pytanie --say '…'`. The rest of the case keeps going.
- A question outside a case: `voice-inbox add --type pytanie --project <g> --title '…' --say '<question, options, the one you
  recommend>'`. It prints the number: put it in the owner's mail (`[głos] <n>: added`), so both sides can close it.
- **His answer on the list**: mail the owner `[głos] <n>: <comment>`. The owner drops the qpanel question
  (`mcp__qpanel__ask action=drop`), then acts. **Answered in chat or qpanel**: the owner mails `[głos] <n>: closed`,
  you run `set <n> --status zrobione`. An answer to a question already closed is not executed.

## Consent

`add --type zgoda --action '<exactly what will happen, and where>'`, only for things voice may approve: a PR
merge (within the repo's review and checks) and a lab deploy included, nothing on the "Never by voice" list. Claude reads the action aloud
before his yes, so the same limits as "Na głos" hold for it. His yes counts once,
for 24 h, only for the action the Mac wrote. Right before acting run `voice-inbox consent <n>`: exit 0 prints the action
and uses the consent up, exit 1 = do nothing, the reason is printed. The comment may narrow the action, never widen
it. For another group's action you run it, then mail `[głos] <n>: consent, <action>, <comment>`.

## When something is off

- `voice-inbox` prints the last run and the current error; the log is `~/.local/state/voice-inbox/log` (numbers, no text).
  A case waits while your window is off or on a prompt, while the Mac is in a dark wake (lid closed) and while Slack fails.
- Once a day the tick moves cases that are `zrobione` for over 24 h to `~/.local/state/voice-inbox/archive.jsonl` and off
  the list. A case passed to you stays until you `set` or `reply`. Numbers never repeat.
- A row the phone changes after you have it gets "sprawa jest już zamknięta"; a change of mind is a new command.
