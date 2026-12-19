---
description: a Haiku hook titles Claude tabs; call os-title only when that title would mislead
alwaysApply: true
---

# tuios tab titles: the hook owns them, `os-title` is the override

A Stop hook gives every Claude tab a 3–4 word essence of the task through `os-title`. **Default: do nothing**, no `os-title` at checkpoints. Call `os-title "<3–4 words, PL or EN>"` only when the auto title is actively wrong, with words that stay true for the rest of the session; a hand-set title is sticky (`/clear` resets it). Fire-and-forget, safe outside tuios.
