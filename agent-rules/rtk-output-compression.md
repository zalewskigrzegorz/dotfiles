---
description: rtk (Rust Token Killer) compresses command output through a PreToolUse Bash hook — the few things to invoke by hand, and when its filtering lies
alwaysApply: true
---

# rtk: output compression on the Bash tool

`rtk` runs as a PreToolUse hook on `Bash` (`rtk hook claude`) that rewrites e.g. `git status` into `rtk git status`: never prefix `rtk` by hand. By hand only: `rtk gain` (`--history` per command), `rtk discover`, `rtk proxy <cmd>` (filtering off), `rtk recall <hash>`.

- **Nothing is lost**: output a filter elided or a failed run cut is stored (rtk 1.4: `recall.db`); the hint `[+N hidden: rtk recall <hash>]` names it. Run `rtk recall <hash>` (`--grep`, `--from`, `--full`) instead of re-running. Unknown subcommands pass through untouched.
- **A rewritten command auto-allows** (`permissionDecision: "allow"`; explicit `deny`/`ask` rules still win). Deliberate: anything that must keep prompting needs an explicit `ask`/`deny` rule or `exclude_commands` in rtk's `config.toml`.
- **Telemetry stays off** (`rtk telemetry status` → `enabled: no`); never `rtk telemetry enable`: work identifiers must not leave the machine.
- **Existence checks** ("does X exist / which files match") go through `rtk proxy <cmd>` the first time, or `Glob`/`Read`: a filtered `find`, `ls` or `rg -l` can come back empty, grouped (`dir/ (N files)`) or `[+N hidden …]` while the file exists (57 re-runs once); never feed that to a script or the next command (REPL `.split`, `xargs`). **Only existence checks**: content searches (`rg -n`, `-B/-A`) use plain `rg` or `Grep` capped with `-m N` (guard denies `rtk proxy rg -n`). `rg` skipping gitignored dirs is not rtk: see `ugrep-not-gnu-grep.md`.
- **rtk parsers fail on `vitest`** ("All parsing tiers failed", the real error hidden) **and `eslint`** (JSON parse EOF): `rtk proxy pnpm exec vitest run <file>` / `rtk proxy npx eslint <files>` from the first try, filter with `rg` (6275465f, 8907e880).
