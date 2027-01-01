---
paths:
  - "agent-mods/shot-pick/**"
  - "agent-mods/shot-shrink/**"
  - "bin/shot-pick"
  - "dot_claude/hooks/executable_screenshot-attach.sh"
---

# shot-pick and the screenshot hook

How shots reach an agent (the always-on part is `agent-rules/screenshots-location.md`):

- **A fresh shot**: `Cmd+V` in tuios saves the clipboard image to `/tmp/tuios-*/paste/`, shows a card and types the path.
- **Older shots and several at once**: `/shot` / ``prefix+` `` (`bin/shot-pick`). It also lists every drop.mrglaszki.com file, logs and PDFs included, and adds four frames for a picked video (downloaded to `~/Library/Caches/shot-pick/drop/`). Its errors go to `~/Library/Caches/shot-pick/log`.
- **A prompt that already holds text**: tuios 0.14 refuses `send-text` from a pane there (`agent_blocked`, "contains a draft"; the scratch and `shell` keys count as a pane), so the picker leaves the paths in `~/Library/Caches/shot-pick/to/<pane id>` and the mod inserts them with `$.prompt.fill`. No mod in that pane, or an open question: clipboard plus a line saying so. Tests: `bin/tests/shot-pick.test.sh`, `bin/mod-check shot-pick`.
- **A prompt saying screen/ss/zrzut** gets the newest paths from `executable_screenshot-attach.sh`; a session started before the hook needs `/exit` + `claude --continue`.
