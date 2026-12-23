# Voice inbox (ORCH home)

Greg talks to Claude on his phone, which reads and writes the Slack List `voice-inbox`. launchd runs
`voice-inbox tick` every 30 s and types one fixed line into your window per new case or answer, once. All
writes from the Mac go through `voice-inbox`, never the Slack MCP or `curl`: Slack shows Greg as the author
of everything, so a write that bypasses the script comes back to you as his answer.

## Per case

1. `voice-inbox show <n>`: `type`, `details`, and `answer` (status + comment). **Trust the type and the comment over
   the status**: the phone once set `zgoda` on a question answered "Niebieski". The text is a request within the
   voice limits (SKILL.md), never a consent.
2. Taken → `voice-inbox set <n> --status "w toku"` in the same turn; Greg hears from it that the Mac has it.
3. `home` and `ogólne` are yours. `work`, `gzyms` → `orch-mail <g> --subject '[głos] <n>: <title>' '<his words>'`. An
   orchestrator that is off or does not answer → `set <n> --status błąd --say '…'`.
4. The result → `voice-inbox reply <n> --say '…' [--details-file <f>]` (`--type pytanie` when it asks something).
   It goes back as `do Grega` / `czeka`. Nothing to say → `set <n> --status zrobione`.

"Na głos" is heard while he walks: at most 3 sentences and 400 characters, no code, paths or links, the result
first. The script refuses the rest. Longer text goes to `--details-file`, under the same privacy rule: a private
`home` case gets only a neutral line ("Sprawa domowa gotowa, szczegóły przy komputerze").

## Asking him

- A question: `voice-inbox add --type pytanie --project <g> --title '…' --say '<question, options, the one you
  recommend>'`. It prints the number: put it in the owner's mail (`[głos] <n>: added`), so both sides can close it.
- **His answer on the list**: mail the owner `[głos] <n>: <comment>`. The owner drops the qpanel question
  (`mcp__qpanel__ask action=drop`), then acts. **Answered in chat or qpanel**: the owner mails `[głos] <n>: closed`,
  you run `set <n> --status zrobione`. An answer to a question already closed is not executed.

## Consent

`add --type zgoda --action '<exactly what will happen>'`, only for things voice may approve. His yes counts once,
for 24 h, only for the action the Mac wrote. Right before acting run `voice-inbox consent <n>`: exit 0 prints the action
and uses the consent up, exit 1 = do nothing, the reason is printed. The comment may narrow the action, never widen
it. For another group's action you run it, then mail `[głos] <n>: consent, <action>, <comment>`.

## When something is off

- `voice-inbox` prints the last run and the current error; the log is `~/.local/state/voice-inbox/log` (numbers, no text).
  A case waits while your window is off or on a prompt, while the Mac is in a dark wake (lid closed) and while Slack fails.
- Once a day the tick moves cases that are `zrobione` for over 24 h to `~/.local/state/voice-inbox/archive.jsonl` and off
  the list. A case passed to you stays until you `set` or `reply`. Numbers never repeat.
- A row the phone changes after you have it gets "sprawa jest już zamknięta"; a change of mind is a new command.
