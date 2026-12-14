# dashboard

One line above the prompt with a summary of the session, and a pane with the details behind it.

![dashboard in a Claude Code session](assets/screenshot.png)

- The line says in words what it counts: tuios agents this session started (and how many need you), commands running in the background (`bg`), then agenda items, the branch's PR checks, standup and retro.
- Press the line, or run `/dashboard`, to open the pane, ordered by what needs you: agents first (press a name to focus its pane), then background commands, one row per description with its last output line and finished runs folded into one line. Agenda, PR and To do show only when they have something; one dim line names the empty sections and what each is for.
- A background command that ends shows a toast, ✓ or ✗.

Agents come from `tuios list-agents` (every session with the pane's admin grant, else this session). Needs `agenda` and `pr-band`. Standup and retro counts show only with `nudge-band`, which is optional. The browser buttons use `open`, so they work on macOS.
