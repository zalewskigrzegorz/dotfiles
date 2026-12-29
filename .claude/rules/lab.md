---
paths:
  - "run_*"
  - "private_dot_ssh/**"
  - "bootstrap.sh"
---

# Lab (`minis`, Debian)

- **Connect:** `ssh mrglaszki` (chezmoi-templated `~/.ssh/config`), `HostName 192.168.50.10` on purpose: AdGuard runs on that host, so ssh must not depend on its DNS. DNS `mrglaszki` → 192.168.50.10 is an AdGuard rewrite; the old `lab` name and `*.lab` rewrites are gone (2026-10-23).
- **tuios runs there too.** From the Mac, outside a tuios pane: `os-mrglaszki` (`tuios attach --host mrglaszki`, `[hosts.mrglaszki]`) draws the lab session in a plain Ghostty window, nothing nested (`docs/tuios.md`).
- **Terminfo, once per remote**, so nvim accepts `xterm-ghostty`: `infocmp -x xterm-ghostty | ssh <host> -- tic -x -`.
- Login shell is `bash`: run `nu` after login, or `chsh -s $(which nu)` after adding nu to `/etc/shells`.
- **Update:** `ssh mrglaszki '~/bin/sync update'` (git pull in `~/Code/dotfiles`, a git checkout and chezmoi's source there, + apply). `sync` loads the 1Password token, a bare `chezmoi diff` over ssh dies on templates. A changed Brewfile makes stage 10 upgrade every listed formula (47 on 2026-12-26): `HOMEBREW_BUNDLE_NO_UPGRADE=1` in front keeps them.

## Two places for claude

ORCH voice lives here since 2026-12-29 (`voice-inbox.timer`, session `voice`). The place `agent` is off: no `~/Code/home-lab`, no `lab-agent.timer`.

- **`bin/claude-slot`** starts claude in one of two places (flock held by claude itself, free after `kill -9`): `voice` and `agent`; a third one gets "zajęte". Both run with `--restricted` + `dontAsk`: the lab's own settings, CLAUDE.md, hooks, plugins and MCP stay out.
- **The list is `claude-slots/<role>.json`, checked twice**: by Claude Code and by `claude-slot gate` (a PreToolUse hook, exit 2). The gate is not optional: in `dontAsk` Claude Code still runs `cat`, `hostname`, `a; b` and `a | b` of read-only commands by itself (probed on 2.1.319). A new command goes into the JSON and into `bin/tests/claude-slot.test.sh`.
- **`bin/lab-agent`**: voice writes an order, `lab-agent.timer` starts and closes the agent. **`bin/lab-git`** is its only git: branches `lab/<topic>`, never `main`.
- **A test never starts these with the real `HOME`**: tuios windows take the environment of the daemon, not of the caller. A scratch daemon started without its own `HOME` opened a real claude in the real home-lab checkout (2026-12-25).
- Switched on by hand, in this order: the link from the head of `bin/claude-slot`, `systemctl --user enable --now lab-agent.timer`, `tuios-orch --restart voice --unattended`.

## `run_*` scripts on the lab

The lab's `rsync` and other brew tools sit in `/home/linuxbrew/.linuxbrew/bin`, missing from a non-interactive PATH (stage 28 failed while 30 and 33 worked, fixed in `521ce06`).

- A script calling `rsync` or any brew tool exports the linuxbrew PATH at its top, as stage 30 does. Mac-only stages (`if eq .chezmoi.os "darwin"`) are exempt.
- Check with `ssh mrglaszki 'command -v rsync'`.
