---
name: iphone-mobile-mcp
description: >-
  Drive Greg's iPhone over USB through the mobile-mcp MCP (mobilecli): what
  works (tap, swipe, type, long-press) and what does not (drag), the dialogs on
  the phone and the Mac, autolock, the phone vanishing from MCP, home-screen
  layout without drag. Use on "iphone", "telefon", "ułóż ekrany", "ekran
  główny", "porządki na telefonie", "mobile-mcp", or any task that clicks
  through the iPhone.
---

# iPhone through mobile-mcp

Two sessions (2026-11-29) spent hours rediscovering this; read it before the first device call.

## Setup and dialogs

- mobile-mcp runs through `mobilecli` over USB; the Device Kit is signed with the profile in `~/.config/mobilecli-ios/`. `mobile_list_available_devices` first, the id goes into every call.
- **Announce every dialog before the call that raises it** ("zaraz na telefonie wyskoczy X, stuknij Y"): Trust this computer, Developer Mode, and Finder's backup encryption question (pick "Don't Encrypt"; Skip Backup does not work).
- **A locked phone stops the agent**: only Greg can unlock it. At the start read Autolock, set it to Never, write the old value into the first status line, restore it at the end.
- **Phone gone from MCP** (`No local device`, `PairRecord`, `ReadPair failed 22`): Greg unlocks, re-plugs the cable, taps Trust. Wi-Fi alone does not bring it back.

## What works

- Tap, swipe, type, long-press work. **Drag does not** (`mobile_drag_on_screen` and `mobilecli io drag --hold` both fail, in and out of edit mode): never plan on it.
- A long-press on an icon opens its context menu ("Remove App" sits there: read the menu before tapping).
- `mobile_uninstall_app` removes without a prompt on the phone: confirm the list with Greg first.
- Settings › Storage "last used" reaches back about a month only.
- Use `mobile_list_elements_on_screen` and tap by label; normalise labels for double spaces ("Worx  Landroid"). A loop of list/tap goes into one REPL helper with a `timeout`, not one tool call per tap.
- **Proof screenshots go to files** with `mobile_save_screenshot` into the scratchpad as you go; paths into the report.

## Home-screen layout without drag

1. Delete the old pages ("Remove This Page?"): apps stay in the App Library. Apps on a hidden page can't be added from the Library.
2. Library › long-press › "Add to Home Screen", in layout order.
3. The dock and web clips (Collie and other web apps are not in the Library) need a drag: hand them to Greg in the first mail, not mid-run.
4. **More than ~10 apps to place → don't click**: give Greg the layout as an HTML list (open it in Vimma), he moves them by hand faster.
