---
description: Which browser stack to use — browsentic (Greg's logged-in Vimma), the vimma MCP (fallback), agent-browser (unattended) — and the rules for acting inside his logged-in sessions.
alwaysApply: true
---

# Browser stacks

| Stack | Use it when |
| --- | --- |
| **`browsentic`** (MCP → Vimma, his daily browser) | **Default for his logged-in browser**: read, click, type, screenshot while he watches. Rides his session; the MCP refuses submits, uploads, captchas and tab switches by design (those go to Greg). Tab, error and recovery mechanics: skill `browsentic`. |
| **`vimma`** (MCP → Vimma's agent workspace) | **Fallback** when Browsentic is down (skill `browsentic` → "Down, hung…"): straight to `vimma_screenshot` / `vimma_read_page`, never `screencapture`; say "Browsentic nieaktywny, jadę na Vimmie". Own tabs and cookies; showing a page, sending a form or paying asks every time. |
| **`agent-browser`** (skill, Chrome/CDP, own profile) | **Unattended throwaway work**: public page, docs scrape, URL check, a deployed page, a test needing no intervention. Cheapest in tokens. |

**His login or his eyes → `browsentic`; down → `vimma`; otherwise → `agent-browser`.** Sites that block `agent-browser` (otomoto.pl, anti-bot classifieds) → `browsentic`. `WebFetch` 429 or no price on a shop page → same turn `page_openTab` + `page_extractText`, no retry popup. Never propose `bsk` (removed 2026-10-30, Comet stays installed) or `claude-in-chrome` (retired, in `permissions.deny`). macOS only; the lab has no browser.

- **A `claude.ai/artifact/…` link** → `mcp__claude-artifacts__read_artifact` (`read_shared_artifact` only after its refusal names it), never his browser: the wrapper is an iframe, so a browser read lands two tabs (wrapper + `frame.claudeusercontent.com`) in front of him (2026-12-17). Showing it to him = one `openin-vimma`.
- **A link for a known Vimma workspace** → `openin-vimma work|personal|private <url>` (lands in `1:work`, `2:personal`, `◆ private`, no picker). Plain `open` / `open-here <url>` raises OpenIn's picker and you won't know where it landed. The agent workspace has no route from outside (`docs/setapp-apps.md`, "OpenIn").
- **A step list starting "open <url>" in his browser: open it yourself** with `browsentic` in the same turn (127b663a); login, DevTools and copying a token stay his. **Minting a token or API key behind his login** is a browser job too ("to co mam zrobić? ogarnij to"): `browsentic` to the token page, he logs in, you click generate, he copies; the clipboard goes straight into the consumer (`pbpaste | docker login --password-stdin`, `op item create`), never echoed or written to a file; offer to store it in 1Password, `pbcopy < /dev/null` last (233482bc). Say if the consumer keeps it in plaintext (`~/.docker/config.json` without a credential helper).

## Rules inside his logged-in sessions

1. **Read-only by default.** Sending, posting, paying, deleting or changing account settings needs his go-ahead in the moment, even in YOLO. A plain "Save"/"Delete" click in a single-page app is not a submit and goes through, so this rule is the gate. "Cofnij"/"wycofaj" is not a go-ahead for Delete: undo only what the tool did itself or ask; delete only after a named "usuń to" (02fd3d1c).
2. **Never export credential material** (cookies, `localStorage` auth, passwords, bearer tokens) to a file, log, transcript or message. Pass Browsentic's sealed placeholders (`⟦password:…⟧`) through unchanged, never rebuild them.
3. **Human steps are his**: login, 2FA, an unanswerable captcha, an irreversible confirm. Stop, say what is ready, carry on in the same tab after. Exceptions: a one-time code delivered by email is fetched by you (`spark search`, `spark thread`), used once, never echoed or stored (app-push, SMS and hardware-key codes stay his; 8907e880); a throwaway credential for an account he is deleting is generated and filled by you, never asked of him, not repeated (c7069206). Before handing him the last step, read the real labels on screen (open the dropdown, screenshot); never name a label you haven't seen (69043183).
4. **`SITE_BLOCKED`** (ING, 1Password) is his list: no retry, no other route.
5. **Leave his tabs alone**: open yours with `active: false` (foreground only the page he should read now), never `page_navigate` his open tab for side research (it replaces his page), close what you opened when the task ends but not while his hand test on it is pending (cb43fc0b, 40afe755).
