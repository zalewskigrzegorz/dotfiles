# Raycast Script Commands

## Installation

Nothing to click: `run_after_35-raycast-scripts-compat.sh.tmpl` runs on every
chezmoi apply, symlinks each script listed in its loop from
`~/.config/raycast/scripts` into `~/Code/Labs/shortcuts`, and sets that directory
as Raycast's only script directory (`scriptCommandsDirectories`). Symlinks, not
copies, so an edit to a rendered script reaches Raycast without re-running the
hook. It also deletes the old `~/raycast/script-commands` mirror.

A new script needs both its `executable_<name>` source here and a line in that
loop; without the line Raycast never sees it.

Scripts that need the work project root are rendered by chezmoi templates from
the same 1Password-backed pieces used by the Nushell `WORK_PROJECT_DIR`
expression: `WORKSPACE_DIR`, `WORK_COMPANY`, and `WORK_MAIN_PROJECT`.

## Available Scripts

- `clearGithubNotification.sh` - mark GitHub notifications as read.
- `create-new-branch.sh` - update `main` and create a typed branch in the work project.
- `read-claude.sh` - speak the focused tuios pane's last Claude answer (`bin/read-claude`, ElevenLabs); run again to stop.
- `resolve-email-alias.sh` - map a `+tag` Gmail alias to the same tag at the forwarding domain (argument or clipboard).
- `run-e2e-on-github.sh` - trigger GitHub E2E by toggling the `run_e2e` label.
- `send-to-rak.sh` - send the clipboard image to the Rak Premium WhatsApp group (`bin/wa-meme`). On the iPhone use WhatsApp in the normal share sheet.
- `send-to-wife.sh` - send the clipboard (text, URL, image) to the wife's Discord channel with an optional note (`wife-send`).

## MCP on macOS (Raycast, no repo)

- Use only HTTPS in Raycast MCP URLs (Apple policy):
  - `https://mcp.mrglaszki.com/homey/mcp`
  - `https://mcp.mrglaszki.com/excalidraw/mcp`
- HTTP (`http://...`) can still be used for LAN/server-side tests, but not as a Raycast MCP URL on macOS.
- Server-side setup uses one wildcard certificate (`*.mrglaszki.com`) with SAN entries for `*.mrglaszki.com` and `mcp.mrglaszki.com`.
- (cert install niepotrzebny — lab używa zaufanego certu Let's Encrypt na *.mrglaszki.com)
- DNS note: a separate `mcp.mrglaszki.com` record is not required when your wildcard (for example `*.mrglaszki.com`) already points to the same Traefik IP.
- Traefik serves one HTTPS host/certificate with two paths (`/homey/mcp`, `/excalidraw/mcp`) from `docker/config/traefik/mcp-gateway.yml`.

### TLS error quick fix (`Reason: A TLS error caused the secure connection to fail`)

(cert install niepotrzebny — lab używa zaufanego certu Let's Encrypt na *.mrglaszki.com)

If issues persist, verify DNS resolution points to Traefik:
   - `dig +short mcp.mrglaszki.com`

Then quit Raycast completely and launch again.
