# Agent config sync (Claude Code)

This repo is the single source of truth for Claude Code. Everything in `agent-skills/`, `agent-rules/`, and `agent-mcp/` ships to Claude Code; `chezmoi apply` performs the sync.

## Layout

```
dotfiles/
├── agent-skills/                  # skills
│   └── <name>/SKILL.md
├── agent-rules/
│   ├── <name>.md                  # always-loaded rules (alwaysApply: true)
│   └── scoped/<name>.md           # path-scoped rules (paths:)
├── agent-mcp/
│   └── mcp-servers.json.tmpl      # MCP servers
├── .chezmoitemplates/
│   └── claude-settings.json       # managed settings keys
└── dot_claude/
    ├── modify_settings.json.tmpl  # merges claude-settings.json into live ~/.claude/settings.json
    └── hooks/
```

The `agent-*` directories are listed in `.chezmoiignore` so they don't materialize at `$HOME` — only their rendered/synced outputs do.

## What gets rendered where

| Source | Claude target |
| --- | --- |
| `agent-skills/<name>/` | `~/.claude/skills/<name>/` |
| `agent-rules/<name>.md` | `~/.claude/CLAUDE.md` (only entries with `alwaysApply: true`) |
| `agent-rules/scoped/<name>.md` | `~/.claude/rules/<name>.md` (file must start with `---\npaths:`) |
| `agent-mcp/mcp-servers.json.tmpl` | Claude user scope via `claude mcp add` (in `~/.claude.json`) |

The sync runs from three chezmoi scripts in the repo root: `run_onchange_after_30-agent-skills-sync.sh.tmpl`, `…31-agent-rules-sync.sh.tmpl`, `…32-agent-mcp-sync.sh.tmpl`. Each carries a fingerprint derived from its source files; chezmoi re-runs it whenever the fingerprint changes.

## Adding a new skill

1. Create `agent-skills/<name>/SKILL.md` (and any helper scripts) in this repo.
2. `sync` (`chezmoi apply`) — it appears in `~/.claude/skills/`. Don't rsync `agent-skills/` by hand: stage 30 also keeps the private and work-scoped skills in place.

## Adding a rule

- Always loaded (every session, counts toward the instruction budget): `agent-rules/<name>.md` with `alwaysApply: true`; stage 31 concatenates the body into `~/.claude/CLAUDE.md`.
- Loaded when a matching file is read: `agent-rules/scoped/<name>.md` whose file starts with `---\npaths: "<glob>, <glob>"` (or a YAML list); stage 31 copies it to `~/.claude/rules/` with a managed marker, and removes it when the source goes.
- Private (work-identifying) rules: the same two layouts under `~/.local/state/dotfiles/secrets/agent-rules/` inside `PRIVATE_AGENT_ASSETS_TAR`.
- Anything else (`alwaysApply: false`, `globs:`) is skipped by both passes.

## Adding a new MCP server

1. Edit `agent-mcp/mcp-servers.json.tmpl` and add an entry under `mcpServers`. Use chezmoi template syntax for any environment-specific paths (e.g. `{{ .chezmoi.homeDir }}`).
2. For secrets, use `{{ onepasswordRead "op://Dotfiles/<item>/<field>" }}`. Don't put PATs/credentials in the file.
3. `chezmoi apply`. Claude gets `claude mcp remove` + `add --scope user` for each server.

Verify:

```bash
claude mcp list
```

Claude Code reloads new MCP entries automatically.

## Removing entries

- Delete the file/folder from `agent-skills/`, `agent-rules/`, or the entry from `agent-mcp/mcp-servers.json.tmpl`.
- `chezmoi apply`:
  - Skills: rsync `--delete` removes the target dir; a skill that was also placed into a work repo goes on `RETIRED` in stage 30 in the same commit.
  - Rules: regenerated, not rsync'd. `~/.claude/CLAUDE.md` is rewritten from scratch; scoped rules are pruned by their managed marker.
  - MCP: stage 32 removes user-scope servers the template no longer declares.

## Secrets via 1Password

`chezmoi apply` shells out to `op read` whenever a template calls `onepasswordRead`. Make sure the 1Password CLI is signed in (`op whoami` works) before applying. On a fresh machine: `op account add`, then sync.

The vault name comes from `~/.config/chezmoi/chezmoi.toml` (`onePasswordVault = "Dotfiles"`).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Skill missing in Claude | Check `~/.claude/skills/<name>` exists. If not, run `sync`. |
| `chezmoi apply` fails on MCP | Check `~/.config/chezmoi/chezmoi.toml` is loaded and `op` is signed in (only matters when a template uses `onepasswordRead`). |
| Claude doesn't see a new MCP server | `claude mcp list`. If missing, re-run `chezmoi apply --force`. If `chrome-devtools`/stdio servers fail with "unknown option" — confirm the sync script uses `--` between the server name and its command. |
| Claude `CLAUDE.md` doesn't reflect a new rule | Confirm `alwaysApply: true` in the rule's frontmatter or, for a scoped rule, that the file starts with `---\npaths:`; otherwise it's skipped intentionally. |

## Implementation notes

- **Why rsync, not `skills-cli`, for shared skills?** `skills-cli` treats `agent-skills/` as one skill named after the source ("dotfiles-skills") and ships the whole tree as a single wrapper. We need each subdirectory to be its own top-level skill at the target. Rsync gives us that directly. Community skills from skills.sh load per session with `npx skills use` (skill `skill-scout`); nothing installs a `skills` CLI globally.
- **Why no Claude global `~/.claude.json` template?** Claude rewrites that file as runtime state — templating it would race with the app. Instead, the sync script invokes `claude mcp add --scope user` per server, which is the supported way to register MCP user-scope.
- **Why is `nushell-mcp.json.tmpl` (at repo root) separate from `agent-mcp/`?** It's read by Raycast from `~/nushell-mcp.json`, a fixed path. The nushell server itself is also listed in `agent-mcp/mcp-servers.json.tmpl` for Claude. Both files reference the same binary.
