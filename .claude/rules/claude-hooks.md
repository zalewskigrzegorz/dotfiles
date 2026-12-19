---
paths:
  - "dot_claude/hooks/**"
  - "agent-mods/guard/**"
  - "bin/os-title"
---

# Testing a `pre-tool-use/*` hook

Feed it fixture JSON on stdin with guards on (no YOLO marker, `permission_mode: default`) and read `hookSpecificOutput.permissionDecision`. Run a table of `command → expect allow|ask|deny` cases against the working copy **and** against `git show HEAD:<hook>` in a scratch dir: that separates a regression from old behaviour in one pass and catches inconsistencies (commit asked while push passed, 2026-09-25). Read only the cases whose result changed.

# Tab-title hook (`dot_claude/hooks/stop/executable_tuios-claude-title.sh`)

The Haiku Stop hook gives every Claude tab a 3–4 word essence of the task ("Fix: work nie dodaje taba") after the first answer, then at most once per 3 prompts or 10 min, through `os-title` (tuios workspace name, agent window name, statusline); trimmed to 30 chars (`CLAUDE_TUIOS_TITLE_MAX`). It never overwrites a title that differs from its last `.auto` write; `/clear` resets both. Non-Claude tabs keep the shell's name; there is no other auto-title plugin (the nushell icon wrappers for `nvim`/`lg`/`dash` were removed: nvim drew nothing through them). One manual pass for an open session: `CLAUDE_CODE_SESSION_ID=<sid> TUIOS_ENV=1 TUIOS_PANE_ID=<window-id> ~/.claude/hooks/stop/tuios-claude-title.sh --retitle <transcript>`.
