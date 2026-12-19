---
description: Every AI-generated scratch artifact (plan, spec, brainstorm, analysis, audit, research note, design doc) lives in the bazgroly repo. Only human-facing docs (README, CHANGELOG, in-repo docs/ trees, etc.) stay in the project repo.
alwaysApply: true
---

# AI Artifact Location

**Every AI-generated meta-artifact lives in the `bazgroly` repo**, never in the repo you work in. This overrides the default save paths of `superpowers:writing-plans`, `brainstorming`, `executing-plans`, `subagent-driven-development` and any ad-hoc file.

- **bazgroly**: plans, specs, design docs, architecture notes, brainstorms, option comparisons, decision logs, analyses, audits, research and investigation notes, code reviews written as files, debugging timelines, AI post-mortems, any scratch markdown, hand copies of Plan Mode exports.
- **Project repo**: `README.md`, `CHANGELOG.md`, `LICENSE`, `CONTRIBUTING.md`, shipped docs (`docs/`, `apps/*/docs/`), code comments and docstrings, commit/PR/issue bodies, config, source, tests. The test: **would a teammate notice if this file disappeared from the project repo?**
- "Zanotuj pomysł, obrabiamy później" → a `notes/` file in his words; pros and cons, a visual or a send only after his "kk"; no `superpowers:brainstorming`, the goal is known (e4228afc).

Path: `~/Code/personal/bazgroly/<repo-basename>/{plans,specs,brainstorm,analysis,notes}/YYYY-MM-DD-<topic>.md` (specs `-<topic>-design.md`); `<repo-basename>` from `git rev-parse --show-toplevel`, outside a repo `scratch/` or another descriptive folder. Create the dir, never refuse; say the path. The repo is `github.com/zalewskigrzegorz/bazgroly` (private): `~/.claude/hooks/bazgroly.sh` stages on Edit/Write and squash-commits + pushes on Stop, so no manual commit, never `--no-verify`; if it fails, fix it.

**A spec, plan or HTML mockup Greg must approve** opens in the same turn with `plannotator annotate <file> --gate --json --result-file <scratch>/review.json` (`--result-file` needs `--gate --json`; the MCP tool failed on CC 2.1.326, plannotator#3578, 36fbbc29), started detached (a plain background job died with its call twice and lost the decision): `perl -e 'use POSIX; setsid; exec @ARGV' -- plannotator annotate … > <scratch>/plannotator.log 2>&1 &`, then `ps -axo pid,etime,command | rg '[p]lannotator'` and the URL from the log (e9227bc8). Read `decision` from the result file: `Approved` = go-ahead, `Feedback` = revise and reopen (d709807a). A page under review is never reopened or restarted: changes wait for the result file, then a new review; the pane that started the server stays open until the result file exists (2026-12-11).

## Never

- `git add` an AI artifact in a project repo or put one in a commit/PR; one created there by mistake moves to bazgroly and the in-repo copy goes. No silent relocation, no `docs/superpowers/` anywhere.
- **A connection string with credentials** (`postgres://user:pass@host/…`) in **any** file (plan, spec, agent brief, notes, scratch script), even local dev defaults: bazgroly is on GitHub and the secret-scan hook blocks the whole write. Point at the file ("`DATABASE_URL` from `packages/database/.env.example`") or use `$DATABASE_URL`.
- **Getting round a `scan-secrets` block**: the hook wins, even in YOLO; no assembling the file from pieces or writing it with `node` (86abd453). Use a point `Edit` on lines without the secret; a fixture that must carry one → ask Greg once. Fake connection strings, existing secret constants in code and token-looking fixture values (`demo-token-…`) are blocked the same: name the field neutrally or drop it. After one block never resend the same content through another writer (b46e5491).
