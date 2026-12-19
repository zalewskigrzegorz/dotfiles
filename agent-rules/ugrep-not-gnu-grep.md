---
description: In the Bash tool `grep` is Claude Code's embedded ugrep, stricter about regex than GNU grep (BRE `\+ \? \{` error out); rg flag traps
alwaysApply: true
---

# `grep` is ugrep, `rg` has its own traps

- **In the Bash tool `grep` is Claude Code's embedded ugrep** (a shell-snapshot function; `/usr/bin/grep` is BSD): BRE `\+ \? \{ \|` are ERE operators or errors (`invalid syntax`). Use `grep -E` with explicit escapes, `-F` for a fixed string, or `rg`; this also works on the lab's GNU grep.
- **Several patterns are `-e a -e b`**: a second `-F` is not a pattern, `rg -F 'a' -F 'b' .` reads `b` as a path (`No such file or directory`, exit 2). A literal `(`/`[`/`.` → `rg -F`.
- **The lab has no `rg`** (inside `ssh mrglaszki '…'` or `docker exec` there): `grep -E` / `grep -F`.
- Guard denies, with the fix: BRE escapes in `grep`, `rg -E`, `rg --type tsx`, `2>/dev/null` on `rg`, flags after `--`, `\1` without `--pcre2`.
- **`rg` skips gitignored dirs, `node_modules` included**: an empty search there means "ignored", not "rtk hid it". `rg --no-ignore -l '<term>' "$(realpath apps/<app>/node_modules/<pkg>)" -g '*.d.ts'`, with the empty-variable guard (ops-traps).
