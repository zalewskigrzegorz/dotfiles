# Mocha Neon glyph atlas

Single source of truth for every nerd-font / unicode codepoint used across
the Mocha Neon stack (statusline, starship, nu prompt).
Pair with `docs/mocha-neon-palette.md` (which is the color SOT).

When swapping a glyph: edit ALL referenced files in lockstep. The "Where used"
column is the punch list.

## Convention

- Prefer the `nf-md-*` (Material Design Icons) family for category-wide UI
  glyphs — uniform bbox, large coverage, ~7000+ glyphs.
- Cyber-skull / unicorn-variant (`U+F14C8` / `U+F15C3`) are the **Mocha Neon
  signature glyphs** for prefix-active / prefix-idle / "this is our stack".
- Emoji ONLY when nerd-font lacks a clean equivalent (e.g. `⚡` for power).
- No multi-color emoji as primary signal — they fight the Mocha Neon palette.

## Signature glyphs

| Role | Glyph | Codepoint | Nerd-font name | Where used |
|---|---|---|---|---|
| Prefix-idle (Mocha Neon mascot) | `󱗃` | U+F15C3 | nf-md-unicorn-variant | `starship.toml` `[character]` success_symbol |
| Prefix-active / service mode | `󱓈` | U+F14C8 | nf-md-skull-scan-outline | signature glyph (service-mode indicator) |

## Per-surface glyphs

### Statusline (`dot_claude/executable_statusline.sh`)

| Segment | Glyph | Codepoint | Nerd-font name |
|---|---|---|---|
| `tool_seg` (tool-call counter) | `󰣖` | U+F08D6 | nf-md-hammer-wrench |
| `comp_seg` (compaction counter) | `󰑨` | U+F0468 | nf-md-recycle |
| `wait_seg` (waiting badge) | `󰂚` | U+F00A9 | nf-md-bell |

### Starship (`dot_config/starship/starship.toml`)

| Module | Glyph | Codepoint | Nerd-font name |
|---|---|---|---|
| `[character]` success_symbol | `󱗃` | U+F15C3 | nf-md-unicorn-variant |
| `[character]` error_symbol | `🚨` | U+1F6A8 | emoji rotating-light |
| `[custom.claude_sessions]` format | `🔗` | U+1F517 | emoji link |

### Nushell vi-mode (`dot_config/nushell/autoload/starship.nu`)

| Mode | Glyph | Codepoint | Nerd-font name / Note |
|---|---|---|---|
| Insert (`PROMPT_INDICATOR_VI_INSERT`) | `❯` | U+276F | Heavy right-pointing angle bracket |
| Normal (`PROMPT_INDICATOR_VI_NORMAL`) | `⚡` | U+26A1 | High voltage / zap (gold #FFD700) |

> nu/reedline doesn't expose VISUAL / REPLACE prompt indicators — see
> polish brainstorm for upstream PR + local-hack workarounds.

## Codepoint lookup tips

- nerd-fonts.com → search by name (`md-clock`, `md-calendar-week`).
- `bin/glyph-test` (if it exists) — render a codepoint live in your terminal.
- Iosevka Nerd Font Mono coverage report: see `~/Library/Fonts/`.

## Adding a new glyph

1. Pick from `nf-md-*` if possible (uniform sizing).
2. Verify it renders in **Iosevka Nerd Font Mono** (the dotfiles font).
3. Add to the relevant per-surface section here.
4. Reference by **`\u{xxxxx}` escape** in source where possible
   (nushell and Go code do this; Lua uses literal glyphs
   because they're rendered through static config files).
5. Re-shoot screenshots in `~/Code/personal/bazgroly/dotfiles/screenshots/`.
