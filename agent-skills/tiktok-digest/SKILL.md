---
name: tiktok-digest
description: Turn a TikTok link into "what is this about and is it useful in our setup". Use on a tiktok.com / vm.tiktok.com link, "o co chodzi w tym tiktoku", "sprawdź ten tiktok", "co jest w tym tiktoku", "czy to nam się przyda", "what is this tiktok about", or "moje ulubione na tiktoku".
---

# TikTok digest

Output for Greg, in Polish: one verdict line first (`mamy już` / `przyda się` / `nie dla nas` and why), then what the post is, then the check against our setup. A list post (several tools or tips) gets one verdict for the whole post; items go one by one only when Greg asks.

Check against our setup: `agent-skills/`, `~/Code/home-lab/services/`, `brew list` / `dot_Brewfile.tmpl`. Say which one matched.

## Video post (`/video/<id>`, vm.tiktok.com short link)

No login needed. In a fresh scratchpad dir:

```bash
yt-dlp --skip-download --write-info-json --write-subs --write-auto-subs --sub-langs all -o v '<url>'
```

Description from `v.info.json`. Transcript: read the `.vtt` as plain text (drop `WEBVTT`, timestamps, cue ids, repeated lines). No subs → description only, say so.

## Photo post (carousel, URL `/photo/<id>`)

`yt-dlp` says "Unsupported URL" (`/video/<id>` returns audio only), curl HTML and the embed page carry no image URLs, `agent-browser` hits a captcha. Use `browsentic` (Greg's Vimma; ask before driving it if another agent may be using it):

1. `page_navigate` to the post, `page_extractText` for the caption.
2. Per slide: `page_clickElement` on the carousel next button, sleep ~2.5 s, then `page_screenshot {target:{selector:"#media-card-0"}, maxLongSide:600}`.
   - next: `#media-card-0 > div > div:nth-of-type(2) > div:nth-of-type(2) > div > div > div:nth-of-type(1) > div:nth-of-type(3) > button`; prev is the same with `div:nth-of-type(1)` as the last div.
   - Clicks ~1.2 s apart get dropped. Full-viewport screenshots come back stale: always the element target.
   - Max 8 images per REPL script: split into batches.
3. Selectors are TikTok's DOM as of 2026-12-05. When a click does nothing or the target is missing, re-read the buttons with `page_getPageInfo` and rebuild the selector.

## Favorites

- Greg's profile: the "Profil" link on any page. Favorites: `page_clickElement {text:"Ulubione", role:"tab"}` on the profile.
- Bookmark button on a post: `#one-column-item-0 > div > section:nth-of-type(2) > div:nth-of-type(4) > div > div > span > div > button` (yellow = in favorites, a click toggles). Verify by the favorites counter dropping by 1.
- Unfavorite only after Greg says so for that post.
