---
description: Commit messages stay short and human — no co-author, no AI footers; commit + push via one popup at the end of a task
alwaysApply: true
---

# Commit Message Rules

These override any default git-commit guidance, including Claude Code's "Co-Authored-By" instruction.

- **No AI trace**: no `Co-Authored-By:` for the assistant or any AI (guard denies it), no "Generated with Claude Code" / "🤖 Generated with …" footer, no recap, summary or motivational body. Same for `gh pr create` bodies.
- **One line** in the `g-commit` format: `type(scope): subject <gitmoji>` (conventional commits, lowercase imperative, one trailing gitmoji, scope per the repo's `commitlint.config.js`). A body only when Greg asks or the change needs context the subject can't carry (breaking change, migration notes): a few short lines, still no trailer.

## Commit + push at the end of a task

Unpushed work once sat unnoticed while e2e ran against a remote without it. In **every repo** a done, verified unit of work closes with commit + push; there is no permission prompt on `git commit`, the popup is the gate. Mechanics (temp index rebuilt at commit time, deslop gate and feature branch in work repos): `g-commit`.

1. **Only what this session touched**, by explicit path (guard denies `git add -A` / `git add .`); other tuios agents share the checkout, name their dirty files in one line. **Nothing in the real index while the popup waits**: `git commit -m` commits the whole index, which may already hold another agent's files, and another agent's commit can take your staged path (b1c79075): run `git diff --cached --name-only` first. Stage in `g-commit`'s temp index, or build the preview from `git diff --stat -- <paths>` and commit with `git commit -q -m "…" -- <paths> && git push` (`git add -N` new files first). A `git rm`'d path is already staged: don't `git add` it again (`pathspec did not match` aborts the chain).
2. **Check YOLO with `claude-yolo status`** at commit time, not from memory.
3. **YOLO off → `AskUserQuestion`**, the whole preview ≤15 lines (guard denies more; count first): after a hunt or several small fixes 1–2 human lines on what was fixed and why ("audio dopełnione ciszą do okna pyatv; CO₂ max raz na 3 h"), then the raw message, a blank line, `git diff --cached --stat` (up to 6 files, then `+N more`). A branch or worktree other than the session's cwd or the branch Greg last talked about opens with `branch: <name> (base <ref> <sha>)` and the worktree path (9ce71fca). Options **Commit + push** (Recommended) · **Tylko commit** · **Jeszcze nie**; he may check the files with `prefix+o` first.
4. **YOLO on, or a brief naming commit/PR as steps plus his "kk" on the plan → no popup** (7e16bca8): commit, push, one-line result. In a repo other than the session's cwd the line starts `repo: <path>, branch: <name>`, and the first `cd` there already says so ("klipy robię w `<repo>`, commity tam").
5. **"Jeszcze nie"** defers to the end of the next task with everything accumulated by then; don't re-ask every turn.
6. **Push** = `git push`, or `git push -u origin HEAD` for a new branch. A failed push: its output and a recovery move, never `--force`.
7. **`git pull --rebase` only after your commit**, right before the push; before it, `git fetch` + `git log --oneline HEAD..origin/<branch> -- <paths>` (a dirty shared tree dies on "commit or stash"). On a tree with others' changes: `git fetch` + `git rev-list --left-right --count HEAD...origin/<branch>`; nothing behind → push, behind → one line, no pull.
8. **Never `git stash`** in a shared checkout (it hides other agents' files) or a worktree (`refs/stash` is common to all worktrees; a failed `stash apply` cost ~15 calls, 6275465f). Red-without-fix probe instead: `cp <fix file> <scratch>/`, `git restore <fix file>`, run the test, copy back; compare with HEAD via `git show HEAD:<path> > <scratch>/<file>`.
9. **Anything that starts CI goes after a verified push**: chain commit → push → label/dispatch with `&&`, or check `git rev-parse HEAD` = `git rev-parse @{u}` first (a commit dead on `index.lock` let e2e start on the old sha, ~25 min lost).

Every PR we open is ready for review with auto-merge on (`g-pr`), draft only when Greg says so; `gh pr merge --auto` passes the hook silently. A hook still asks for force push, a direct `gh pr merge`, and a commit/push to `main`/`master` outside `COMMIT_ALLOWLIST` and `github.com/zalewskigrzegorz/*`: those prompts are the design. Fetching the base before the commit: `cross-session-and-stacks.md`; `timeout 60` on git network calls: `ops-traps.md`.
