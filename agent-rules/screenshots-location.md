---
description: Where "look at this" material is — screenshots (hook paths, then the Drive Screenshots folder), scans, the drop, a tuios window — read it instead of asking for a path.
alwaysApply: true
---

# Screenshots, scans, the drop, a window (macOS)

- **"screen", "ss", "screeny", "zrzut", an image he just took**: a prompt saying so already carries the newest paths from the hook (`dot_claude/hooks/executable_screenshot-attach.sh`): read those first. None added → the newest files in `~/Library/CloudStorage/GoogleDrive-*/My\ Drive/Screenshots` (one Drive account; glob and escaped space stay unquoted) (CleanShot `CleanShot_*`, `Bazecor_*`, `X_*` …; Drive may lag a moment). Never ask for the path. A quoted Screenshots path was picked with `/shot` / ``prefix+` `` (`bin/shot-pick`): read exactly that file. A session started before the hook needs `/exit` + `claude --continue`. He hands shots over via the hook, `Cmd+V` in tuios (saves to `/tmp/tuios-*/paste/` and types the path) or `/shot`, never by dragging. The lab has none.
- **"skan", "zeskanowałem", "skaner"** → `…/My Drive/Dom/Skaner/Epson_DDMMYYYYHHMMSS.pdf`. List the whole folder and sort **by the date in the name**, not mtime; read a candidate with `pdftoppm -r 100 -f 1 -l 1 <pdf> <scratch>/p` and `Read` the PNG; no contact sheets (`magick` is not installed); never "not found" before every file was listed by name.
- **"na dropie"** = `drop.mrglaszki.com` (the lab's file drop), not a local folder: `curl -s 'https://drop.mrglaszki.com/?ls' | jq …`, newest by `ts`, download into the scratchpad, read.
- **"zobacz okno X"** ("spójrz na lazygit / nvim / deploy", "co jest w oknie bg:") is a pane in his tuios session, not CleanShot: `tuios list-windows -s "$TUIOS_SESSION"` (match the name), `tuios screenshot -s "$TUIOS_SESSION" -w <id> -o <scratchpad>/<name>.png`, `Read` it (works without focus); text only → `tuios capture-pane -w <id> --lines 40`.
