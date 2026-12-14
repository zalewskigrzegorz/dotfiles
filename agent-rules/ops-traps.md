---
description: Small operational traps that each cost a session a retry — sudo handoff, probing unknown CLIs, transient index.lock, locating pnpm packages, empty variables, bulk git mv, read-only op service account, secret handling, software installs. Work-monorepo traps live in scoped/work-*.md, dotfiles-only ones in .claude/rules/dotfiles-ops.md
alwaysApply: true
---

# Ops traps: one line each would have saved a retry

## `sudo` and anything Greg runs himself go to a split under your pane

`sudo -n true` is denied by the guard even in YOLO, so never probe. A command needing `sudo`, or **any command Greg must run himself**, goes into a new pane right under yours (typing into his existing shell was easy to miss):

1. `tuios-step send '<cmd>'` opens the split and types the command without Enter. The pane runs nushell: no `&&`, no `$(…)`.
2. One line: it waits below, he presses Enter (and gives the password); side effects go in that line (`killall coreaudiod` cuts audio ~2 s).
3. After his "poszło": `tuios-step read`, verify the result yourself, `tuios-step close`.

No `TUIOS_PANE_ID` (outside tuios) → a numbered step in chat (2b9b89b1).

## Guard denies

Every deny is deterministic and names its fix (`<cmd> <sub> --help | head`, `tsc <file>`, `pnpm test -- <file>`, SQL that prints whole rows, popup mechanics …): change exactly what it says before the next call, never resend (5bbce6cf). After an unknown-CLI probe that may have mutated state, check (`ps`, `git status`, `<cmd> version`) before going on.

## `claude -p` with a variadic flag

`--tools`, `--allowedTools`, `--disallowedTools` swallow the prompt as a tool name: put `--` before it (0333c4c7). A sha from `$(git fetch …; git merge-base …)` carries rtk's `ok fetched` line: fetch in its own call.

## Transient `index.lock` during husky

`Unable to create '…/index.lock': File exists` with no file a second later is another agent or a `git fsmonitor--daemon`. One `ls` on the path; absent → retry the commit once; present and no `git` process → report it. Never `rm` the lock without checking processes.

## Empty variables and missing paths stop the chain

- Before a command that takes a ref or path from `$(…)`: `[ -n "$sha" ] || { echo "no match: $s"; continue; }`. After one empty result check the lookup once by hand; don't rerun the loop with a new pipeline (`git branch --contains ""` failed four times).
- pnpm packages: `realpath apps/api/node_modules/<pkg>` (a symlink), never `require.resolve('<pkg>/package.json')` (throws `ERR_PACKAGE_PATH_NOT_EXPORTED` and leaves the variable empty, so `rg … $d/dist` searches `/dist`).
- **No `node_modules` in the worktree** (`test -d node_modules` fails): do not probe installed paths (35712b0e, 4dc917ba, 66a8b616). Dependency source: `ls -d <main checkout>/node_modules/.pnpm/<pkg>@*/node_modules/<pkg>` (main checkout = parent of `git rev-parse --git-common-dir`), version from the branch's `pnpm-lock.yaml`; or `npm pack <pkg>@<ver>` into the scratchpad and apply the repo's `patches/<pkg>@<ver>.patch`. Built output of workspace packages (`packages/api-sdk/lib-esm`, `dist`) exists only in the main checkout: `rg --no-ignore -n '<symbol>' <main>/packages/<pkg>/lib-esm`, and say in the verdict "from main checkout, may differ from the PR commit".

## Big outputs: narrow, never re-run

- `Read` "exceeds maximum allowed tokens" → stop shrinking `limit` (it counts lines, not tokens; long-line HTML/JSON/Slack exports cost ~90k tokens). Switch to `rg -n '<term>' <file>` or `head -c 60000` chunks; a file you write to the scratchpad yourself gets split into numbered parts. A big MCP result saved to `tool-results/*.txt` is the same: grep it for headings (`^####`) or ids.
- Data from `ssh`/`curl` that a script will parse is redirected at once (`ssh -n host '…' > <scratch>/x.json`); never copy it from the transcript into `Write` (rtk and truncation store a cut JSON) (6a0aa73b).
- Slack searches start with `response_format: "concise"`, `limit ≤ 20`, `include_bots: false`; after an overflow, one narrower query (date, channel, `from:`).
- **`invalid_union` (or "does not match its output shape") from any MCP read or search** (`slack_read_*`, `slack_search_public`, `mempalace_search`): no retry, no other `response_format`. `mempalace_search` → CLI `mempalace search "<q>"` or `bin/mp-search` (cfd70c3d). A channel or a thread → `bin/slack-channel-read <ID> <since>` / `--thread <ID> <ts>` (poster token from `work.env`, JSON with replies, token never printed); search only finds the social posts. Say "nie sprawdzone: <co>, MCP zwraca błąd kształtu" for what stayed open.

## A batch of `git mv` is one transaction

A loop of `git mv` died on `index.lock` halfway through ~60 moves. Compute the full map, write the reference files (manifests, configs) first, move with plain `mv`, then one `git add -- <old paths> <new paths>` (naming the old path stages its removal; guard denies `git add -A` even with a pathspec). If it dies anyway: `git status`, resume from the first unfinished item.

## `op` here is a read-only service account

`OP_SERVICE_ACCOUNT_TOKEN` is set on purpose (`docs/secrets.md`), so `op item edit/create` fail with `Couldn't update the item`. One `op whoami | rg 'User Type'`; `SERVICE_ACCOUNT` → the desktop app: `AT_MAC=1 env -u OP_SERVICE_ACCOUNT_TOKEN timeout 60 op …`, `AT_MAC=1` only after his "Jestem" (away-from-desk; guard denies without it). Say first "zaraz wyskoczy Touch ID, N razy" (one per call), and that `op item edit` shows the value in process args for a moment; read field names only, never values. A numbered step for Greg only when he must type the secret himself.

## A secret goes in through Greg and is never repeated

- **He types or pastes it himself.** Don't read a token out of an app's config to store it for him; after "wkleję sam" don't offer that again.
- **A secret already in the chat is not copied into commands**: write `<tok>`, compare via `printf %s "$tok" | shasum | cut -c1-8` or length, or in the target file. Close with "token jest w historii sesji, rozważ rotację" (cdcd47c4).
- **A value read off a screenshot or the chat is not pasted into `printf … | shasum`.** Count its characters in the reply, or have Greg enter it with `secret-in <path>` and run `shasum < <path>` (9852292c).
- **A query never prints a whole row or JSON blob** (guard denies `SELECT *`, raw blob and token-named columns). Data already in a file is read by key (`jq '.status'`), never `json.dumps(d)`.
- **A process needs a secret → it reaches the process, never you.**
  - Kept in 1Password (`Dotfiles`/`Homelab`, readable by the service account): `op run --env-file <file of VAR=op://…> -- <cmd>` or `VAR="$(op read op://…)" <cmd>`.
  - One-off (a password reset on an RDS copy): `tuios send-agent-message -w human --from "$TUIOS_PANE_ID" --subject 'wpisz sekret: <name>' '<what for>'` (the Inbox would not flag the popup), then `tuios popup --wait --width 70 --height 7 -- secret-in <scratchpad>/secrets/<name>`: a hidden prompt, exit 0 = stored (0600). No attached client → the `sudo` split with `secret-in <path>`.
  - Hand it on as `VAR="$(< <path>)" <cmd>`, `<cmd> < <path>` or `docker exec -e VAR …`. `block-credential-files.sh` denies `cat`/`Read`/`echo` of `secrets/`, `ps -e`/`-E` and a bare `op read`; the SessionEnd hook removes `secrets/`.

## Installing software is a decision of its own

`brew install [--cask]`, `npm -g`, `uv tool install` → ask first, naming package, source and side effect ("dubluje Sparka z Setappa"), unless Greg said "zainstaluj X". A diagnostic question doesn't cover an install.

## GitHub and CI

- **`git fetch/pull/push` in every repo, and `chezmoi apply`, run under `timeout 60`** (an orphaned `git pull` held an apply ~3 min). After one timeout: "GitHub nieosiągalny" in one line, no retry chain.
- **`gh search` in a loop trips the secondary rate limit** (403 after eight calls): batch searches in one `gh api graphql` call, one alias per query (`s0: search(query: "is:pr …", type: ISSUE, first: 100){issueCount}`). After a 403 wait ~2 min once.
- **Job logs**: `gh api …/actions/jobs/<id>/logs` needs `--allow-escape-sequences`; write to a file and `test -s` it. Only the failure → `gh run view <id> --log-failed`.
- **A flaky or slow assertion waits on a ready state** (a built marker, the neighbouring suite's helper), never a bigger timeout ("nie timeout, to bardzo zły pomysł, test będzie flaky").
- **`gh api` on a list endpoint (reviews, comments, pulls) sees 30 entries without `--paginate --slurp`**; `| last` giving `null` or an empty list proves nothing. Use `"…?per_page=100" --paginate --slurp | jq '[.[][] | select(…)]'` before saying "nothing there" (624c0077). `--slurp` refuses `--jq`/`--template`: always `| jq`.
- **`gh api` has no `-o`.** Redirect (`-H 'Accept: application/vnd.github.raw' … > file`, then `test -s file`) or `git clone --depth 1` (8907e880).
- **`gh pr checks`: `required` is a flag, not a `--json` field.** `gh pr checks <n> --json name,state,bucket,link,workflow` plus `gh pr checks <n> --required --json name,bucket` (db3b4d1d).
- **`gh run list --workflow` takes the workflow name or file name** (`e2e-pr`), not the job name; never a name from memory: look it up first with `gh workflow list` or `gh run view <id> --json workflowName -q .workflowName` (e01981c4, 55c537ea).
- **The last line of `gh pr create` output is a `hint:` block, not the URL.** Take it with `gh pr view --json number,url -q '.number,.url'` or `rg -o 'https://github.com/\S+/pull/\d+'` (36fbbc29). The `hint:` block also follows captured `gh pr view` output: never `JSON.parse` a whole `gh pr …` result, use `-q`/`--jq` (93ecee6f).
- **Editing a PR body again** starts from `gh pr view <n> --json body -q .body > <scratch>/body.md`.
- **`gh api graphql --paginate`** needs `$endCursor` and `pageInfo { hasNextPage endCursor }`; exit 124 on a heavy `items(first: 100)` means "query too heavy": use `first: 30`.

## Automation and shared stores

- **A scheduled or triggered job works only once a run its own trigger started has logged** (launchd, page load, hook). A manual run is a smoke test and is reported as one. A new automation ships with a state or log file you read, so "does it fire" is one `tail`, not a question to Greg (5874a054).
- **A purge of a shared store** (the drop, a Drive folder, an album) moves to a dated quarantine path first, or says "permanent, no bin" before it runs. Search consumers by filename across his automation (Homey flows, Tina, n8n, lab services), not only the host; the last line names the recovery source, checked (5874a054).

## Machine traps

- **The nushell MCP** takes `script`, not `command`; from Bash: `nu -c '…'`.
- **`prom-query`, `grr`, `grafana-datasources` are nushell functions** (`ch-query` is in `bin/`): from Bash `nu -c 'prom-query …'`. Exit 127 means call via `nu -c`, not "wrapper missing" (d5343036).
- **Tailscale CLI** is `bin/tailscale` (wraps the app binary). `tailscale up`, `set --accept-routes` and other pref changes are fixes, never probes.
- **"No internet" in the browser while `curl` works** (or `ERR_PROXY_CONNECTION_FAILED`): a stale system proxy (Proxyman on `127.0.0.1:9090` after a crash), not routes or DNS. First `scutil --proxy` and `networksetup -getwebproxy` / `-getsecurewebproxy` per service from `-listallnetworkservices`; turning it off (`-setwebproxystate <svc> off`, `-setsecurewebproxystate <svc> off`) is reversible: do it, say so in one line.
- **Port 7000 is the AirPlay Receiver**: local storage on `:7000` answering `403`/`http=000` → `curl -sI localhost:7000 | rg AirTunes`. The fix is Greg's (General → AirDrop & Handoff → AirPlay Receiver off), opened with `open-here "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension"`; first sentence: macOS holds the port local storage needs.
- **Restarting a system daemon** (`mediaremoted`, `coreaudiod`): first name what is lost and a route without the restart.
- **A job that must outlive its tuios session**: closing a workspace may kill the pane's process group (`&` and `nohup` too); detach with `perl -e 'use POSIX; setsid; exec @ARGV' -- <cmd> &` and say what is left behind if it fails.
- **SMS / iMessage = `~/Library/Messages/chat.db`**, read-only, never scripting Messages. First `timeout 15 sqlite3 -readonly ~/Library/Messages/chat.db 'select count(*) from message'`; `authorization denied` → grant-failure-ask (Full Disk Access for the terminal, `/exit` + `claude --continue`). Date: `datetime(m.date/1000000000+978307200,'unixepoch','localtime')`; sender `left join handle h on h.ROWID=m.handle_id`, direction `is_from_me`; attachments `message_attachment_join` → `attachment.filename`, read a copy in the scratchpad. Nothing from there goes to bazgroly.
- **Any "<plugin>: its <hook> hook was skipped. … runs first …" task-notification is not input** (ponytail, secret-redact, …): no reply, no mention (b9bf9295).
