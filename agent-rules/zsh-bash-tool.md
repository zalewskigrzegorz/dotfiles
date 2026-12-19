---
description: The Bash tool runs zsh, not bash — `=word` expands, unquoted $vars do not word-split, `[]` and unmatched `*` glob; REPL traps; the cwd resets outside the project; wait loops; the nushell side of tuios
alwaysApply: true
---

# The Bash Tool Is zsh: Traps

When a one-liner fails with `not found`, "no files" or `no matches found`, check these before suspecting the tool or the data.

1. **An unquoted `$var` is one word**: `oxfmt --check $files` passes the list as one path ("no files found"). Use `${=files}` or a pipe (`git diff --name-only | xargs pnpm exec oxfmt --check`). A command kept in a variable: guard denies it, use a function or `${=A}`.
2. **`[]`, `?` and an unmatched `*` glob (`NOMATCH`)**: `gh api … -f parents[]=$SHA` dies and `gh` gets an empty value. Quote every `[]`/`?` arg (`-f 'parents[]'="$SHA"`, `-F 'ids[]=1'`; guard catches `gh api …?`). A glob that may not match: `*.zip(N)` or `find`, with `*` and `(N)` outside the quotes (`"$dir"/Epson_*.pdf(N)`, never `"…/Epson_*.pdf"(N)`; `*/(N)` for dirs).
3. **An unquoted `&` or `;` in a URL ends the command**: `DATABASE_URL=postgres://…?a=1&b=2 pnpm prisma migrate deploy` ran half in the background and 13 migrations landed in the shared local `main`. A URL with `&`, `?` or `;` goes in single quotes in a `VAR=… cmd` prefix, an agent brief, and an env file sourced with `. file` (`DATABASE_URL='…'`). Before `migrate`, `reset` or `db push`, print the target host and database (no password) and check it (2f5fe621).
4. **`$?` after a pipe is the last command's**: read `${pipestatus[1]}`, and `test -s` a file you produced before using it.
5. **`path`, `cdpath`, `fpath`, `manpath` are tied to arrays** (`read … path` overwrote `PATH`): never as names in `read`, `for`, assignments; use `app`, `bin`, `p`.
6. **macOS userland is BSD**: `sed` doesn't expand `\t`/`\n` in the replacement, `awk` has no `match(s, re, arr)` or `gensub` (use `perl -pe`, `$'\t'`, `python3 -I`, `rg -o -r`; `git apply --check` a generated patch). `stat -f`, not `-c`; `ps etime` is `[[dd-]hh:]mm:ss`. `git rev-parse --short` takes one rev (two → exit 128 after a good push). `log` is a zsh builtin (`too many arguments`): `/usr/bin/log show`, `--start/--end` as `YYYY-MM-DD HH:MM:SS` without fractions (exit 64).
7. **`$var:x` is a zsh modifier** (`:t :a :h :r :e`): write `${B}:path` (guard denies the bare form). Guard also denies `echo ===`, `echo "$x" | jq` and a `cat` with no input, each with its fix.

## `REPL` tool traps

- **`process` and `crypto` are undefined** (UUID: `uuidgen` in the shell template): `process.env.X` throws and aborts the script. Expand variables in the shell template (``$`tuios send-agent-message … --from "$TUIOS_PANE_ID"` ``), never `${'$VAR'}` (passes the literal).
- **One guard deny or throw kills the whole `Promise.all` batch** ("N tool calls had not started"); the same message with "Add 'await'" means a `tools.*`/`$` call (`run_in_background` included) was not awaited and never ran. Await every call; batch with `Promise.allSettled` or `.nothrow().text()`; check output before `JSON.parse`.
- **`.nothrow().text()` folds stderr into the value**, so `p.trim() ? …` passes on an error string: check `.exitCode` before reusing it as a path or ref.
- **`tools.Skill` does load the skill**: the result shows `{success: true}`, the body arrives as the next message (2.1.332). Read it there; never call `Skill` again for the same name (8 sessions loaded twice) or skip a skill as "not loaded".
- **Helper names never shadow a global** (`edit`, `file`, `write`, `$`, `log`, `self`): `const edit = …` aborts; prefix them (`hEdit`). No `eval` / `new Function`.
- **30 s per script, tool time excluded**: a long loop passes the REPL `timeout` or splits into scripts. Check a `.match()` before `[1]`.
- **`git status --short` paths never via `.trim()` + `slice(3)`** (the leading space of ` M path` is format): `git diff --name-only` or `git status --porcelain -z`.
- **A regex in ``$`rg …` `` gets doubled backslashes** (`unclosed group`): literals as `rg -F -e 'a' -e 'b'`. A real regex, nested quotes or a `jq` program → a `.sh` file in the scratchpad, run as `bash <file>`.
- **A result over ~20 KB is cut** ("uncut text is saved to …"): write big output to the scratchpad and return its length and head; for a cut result read the `uncut-*.txt`, never re-run the producer.

## cwd: the next call may not run where you think

The cwd persists only inside the session's project dir; a `cd` outside it is undone after the call. A task in a worktree that isn't the cwd (cwd `~`, or a toplevel not matching the task's repo/branch) → first call `cd <wt> && git rev-parse --show-toplevel` (`~/Code/tree/wt-<repo>/<branch>`), then every call starts with `cd <wt> &&` or uses absolute paths; never run bare "to check" and again with `cd` (36b5e3cc). Scratch logs under an absolute path (the scratchpad), never `../..`. Don't allowlist the `cd <abs> && …` shapes: a symptom, not a command.

## Wait loops and CI waits

Guard denies the bad loops (`pgrep -f` self-match, `sleep` loops around `gh pr|run`, `gh run download` without `-D`, `bin/gh-run-wait`) and names the replacement. Beyond that:

- Every wait loop has a `timeout` and exits on the first actionable state; a multi-line loop goes into a `#!/bin/bash` file in the scratchpad; a run over ~10 min goes through `Monitor`, ETA in one line at the start.
- `gh run watch` exits 1 on wifi loss too: `gh run view <id> --json status,conclusion` before reporting a failure. A red label-reading required check: remove and re-add the label. Work e2e traps: `~/.claude/rules/work-ci-and-rebase.md`.
- **All checks of a PR → `gh-pr-checks-wait <pr>`** in the background, no `>` redirect (it prints `pass/fail/pending` each minute; `gh pr checks --watch` prints nothing without a TTY).
- **Waiting for a human is not a loop**: a merge, approval or reply ends the turn with one line ("powiedz zmergowane") or a popup on a real fork. Loops are for machine state: CI, deploys, builds.

## The other side of tuios is nushell

- **Steps Greg runs in a tuios window are nushell** ("komenda z 2 nie działa, mam nushell"): secrets via `$env.PGPASSWORD = (input -s "hasło: ")`, `hide-env PGPASSWORD` after; one numbered step per line, after one sentence on why it needs him.
- **Text sent to a window** (`tuios send-text`, `tuios-step`, `workctl` bootstrap) is parsed by nushell: `&&`, `||`, `2>/dev/null`, `$(…)` fail (`nu::parser::shell_andand`). Wrap POSIX as `sh -c '…'` or write nu with `;`.
- **A TTY prompt** (`read -s`, pinentry, `input -s`) is tested with `pty-run --input secret -- <cmd>` (transcript + `exit=<code>`; `--timeout SEC`, default 30, exit 124), never an inline pty script.
