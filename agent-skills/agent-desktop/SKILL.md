---
name: agent-desktop
description: >-
  Drive native macOS apps through the accessibility tree with the agent-desktop
  CLI: click, type, read UI state, menus, windows, screenshots. Use for any
  desktop GUI task outside a web page ("kliknij w aplikacji", "open app", "read
  the UI", "computer use"). Web pages → agent-browser or browsentic.
---

# agent-desktop

This file is a pointer: the guide matching the installed CLI ships inside it. Load it before any work (markdown is in `.data.content`):

```bash
agent-desktop status                                          # platform, permissions, supported_surfaces
agent-desktop skills get desktop  | jq -r .data.content       # core guide: observe → act → verify, refs, retry rules
agent-desktop skills get platform | jq -r .data.content       # the macOS skill: permissions, headless refusals
agent-desktop <command> --help                                # flags; the guides don't repeat them
```

The core loop in one breath: `snapshot --skeleton --app "<App>" -i --compact` → `snapshot --root <ref> -i --compact` → act on the qualified ref (`@s…:eN`) → re-read the same region. Retry an action only when `disposition.retry` is `safe`; anything else may have landed. `--headed` (physical input) only with Greg's go-ahead, never to recover from a headless failure.

## Local notes (Greg's dotfiles)

- An element's ref is `.ref_id` in the JSON. `list-windows` returns an array in `.data`.
- `PERM_DENIED`: first `agent-desktop skills get platform` and `grant-failure-ask`, not `tccd` logs.
- Apps start in the background on another workspace. For a demo use `open-here -a <App>`.
- **Element off screen:** after `ACTION_FAILED … offscreen` or `ACTION_NOT_SUPPORTED` on `scroll-to`, stop trying ref actions on that element. `agent-desktop list-windows --app <App>` gives the window bounds; scroll with `--headed mouse-wheel --x <cx> --y <cy> --dy 4` in a loop, at most 3 times (`--dy 15` overshot), and `snapshot` after each step. `--headed` takes over the cursor, so tell Greg in one line first.
