---
name: tuios
description: >-
  Drive tuios from inside a pane (`tuios --skill`): read and type into panes,
  wait for work, talk to agents and the person. Also read another window's
  scrollback with `tuios-peek`: "zobacz w terminalu", "co się zawaliło", "co
  agent na 2d57 zrobił", "check terminal".
---

Run `tuios --skill` and follow what it prints. It is the skill for the tuios you have installed.
Run `tuios --skill TOPIC` to print one of the topics it lists.

## Local notes: reading a window with `tuios-peek`

For "co zwróciła ta komenda", "terminal nie przeszło", "zobacz co agent zgłosił", or any command Greg just ran: read the window yourself, no copy-paste. A session (one per repo+branch) has the agent window plus a nu **shell window**. Every pane shows the first 4 characters of its tuios window id at the start of its statusline (`2d57`); Ctrl+click copies the full id. `tuios-peek` wraps `tuios capture-pane`.

```
tuios-peek                 # shell window of $TUIOS_SESSION, excluding your own $TUIOS_PANE_ID
tuios-peek 2d57            # the pane with that id prefix, in any session
tuios-peek gzyms           # agent window of session gzyms
tuios-peek repo-feat-x:3   # exact window, passed to capture-pane -w as is
tuios-peek -n 100          # more lines (default 25)
```

- Output enough (command + result visible) → diagnose. Truncated (mid-error, no command) → ask "Need more scrollback? I can pull 100 lines." and pull only on his yes ("dawaj", "więcej"); `-n 50` for a smaller bump.
- Ids: `tuios list-windows -s <session>`; order: `tuios ls`.
- `no pane found for '<N>'` → not live; `tuios ls`, no blind retry. `no shell pane found in this session` → only the agent window, or not in a tuios pane: ask him to paste or name the window.
- Raw text with ANSI/prompt noise. Doesn't read git/nvim TUIs (he pastes those).
- Pane stuck on an approval prompt: `tuios peek-prompt -s <session> -w <window>` prints it; answering is Greg's (or `respond` with his go-ahead).
- **Read-only**: `tuios-peek` never sends keys or runs commands in his windows.
