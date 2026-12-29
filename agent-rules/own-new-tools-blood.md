---
description: Own new small tools are written in Blood; what stays as it is and how the version is bumped.
alwaysApply: true
---

# Own New Tools: Blood

A new CLI or script **for ourselves** that would otherwise be a `scriptc`, Python or >~40-line bash file is written in [Blood](https://github.com/anomalyco/blood) (pre-alpha). "For ourselves" = run by hand by Greg or an agent, in dotfiles, home-lab or Labs. In dotfiles it goes into `blood/` (read `blood/CLAUDE.md` first), with tests in `*_tests.blood`.

**Stays as it is:**

- work repos, and anything a teammate has to maintain
- shell one-liners, glue around one or two commands, chezmoi `run_*` scripts
- hooks, guard, and whatever runs by itself (launchd, timers, voice, orch, `workctl`)
- config formats, and plugins that need their own language (HA, n8n, Raycast, Gzyms, Claude mods)
- anything touching secrets, crypto or TLS: Blood's are unaudited. HTTPS goes through `curl`

**Existing scripts are not rewritten** unless Greg asks for that script by name.

**Never from memory**: check syntax with `blood guide`, `blood map --sig`, `blood show --docs`. Blocked for more than ~20 minutes on the language itself → write it in TypeScript (`scriptc`) and say so.

**Version**: pinned in `.chezmoidata/blood.toml`, bumped only when a tool needs a fix or feature from a newer release, or on Greg's word, never by `blood update`. A bump = the steps in `blood/CLAUDE.md`, all tests green, output of each tool compared, one commit.
