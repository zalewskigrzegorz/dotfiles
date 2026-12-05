---
name: cli-hub
description: Look up a ready agent-native CLI for a desktop or web program before building your own automation. Use before writing a CLI, script or GUI automation for an app without an API or MCP (GIMP, Blender, Obsidian, LibreOffice, OBS, n8n, Zotero, ...), and on "czy jest gotowe CLI do X", "cli-hub", "CLI-Anything", "zautomatyzuj program X", "is there a CLI for X".
---

# cli-hub

`cli-hub` (CLI-Anything catalog, `~/.local/bin`, installed by stage 26) lists ready CLIs for 40+ programs.

1. Before you build a CLI or automation for a program with no API/MCP, search first:
   `CLI_HUB_NO_ANALYTICS=1 cli-hub search "<program or task>" --json`, then `cli-hub info <name>`.
2. A hit means you report it to Greg with its `install_cmd` and what it needs. **Installing a CLI from the hub is his decision**, never part of the search.
3. Once he agrees, run the `install_cmd` from `info` as `uv tool install "<spec>"` (not `cli-hub install`: the hub's venv has no `pip`, so it fails). Its entry point is `cli-anything-<name>`, with `--json`.
4. No hit: build our own, as before.
