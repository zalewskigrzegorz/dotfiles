---
name: govee-pixel-anim
description: Find, make and wire animated backgrounds for Greg's Govee Pixel lamp (H6631, 52x32, via pixel2mqtt on the lab) so each message shows who sent it. Use on "animacja na pixel", "tło komunikatu", "govee pixel", "nowa animacja na lampę", "znajdź animację na pixel", ".anim", "PXA1", or when a new message source (device, service, agent) should get its own look on the lamp.
---

# Govee Pixel animations

The lamp shows notify messages as scrolling white text over an optional animation. The animation tells Greg the source ("po animacji wiem, że to Tina / pralka"). Design and map: `~/Code/personal/bazgroly/dotfiles/specs/2026-12-11-govee-pixel-animations-design.md`.

## Where things live (home-lab repo)

- Map source → look: `services/announce-agent/src/pixel.js` (`LOOKS`, `TRIGGER_SOURCE`). Unknown source = `Tina`. `POST /say` takes `"source": "agent"`.
- HA-side senders set `animation:` directly: `pixel_lab_status`, `pixel_doorbell` in `services/homeassistant/config/automations.yaml`. All go through `script.pixel_show`.
- Custom animations: `services/pixel2mqtt/anims/make_anims.py` (stdlib Python, procedural, plus "<stock> dim" copies). Upload: `sh /opt/homelab/services/pixel2mqtt/anims/upload.sh` **on the lab** (pixel2mqtt only accepts 127.0.0.1).
- Dry run of the map, sends nothing: `node tools/pixel-map.js "tekst"` in `services/announce-agent`.

## Limits

- 52x32 RGB. `.anim` = `PXA1`, u16 frame count, then per frame u16 delay ms (min 20) + 4992 bytes RGB row-major from top-left. Max 600 frames. pixel2mqtt's `POST /api/displays/<id>/upload?kind=anims&name=<n>` also converts GIF/PNG.
- Readability: the text scrolls through the middle rows. Keep custom backgrounds at max ~40 % brightness, prefer motion on the edges or sparse pixels. Bright stock animations get a 30 % "dim" copy.
- The name in `animation:` must match a file on the lamp exactly (`Tina`, `KO dim`). A missing name shows text only.
- A second notify replaces the first (no queue): priority guard in `input_text.pixel_busy`. HA drops messages at night and during a call (doorbell excepted). No Polish glyphs, HA folds them to ASCII.
- Lamp storage: `GET /api/status` → `displays[].storage` (udisk ~285 MB free in 2026-12).

## Sources (licence first)

1. Stock Govee on the lamp: ~61 named + ~51 "App …" files, list via `select.govee_pixel_animation` options or `GET /api/displays/<id>/files/anims`. Private use. Import more with pixel2mqtt's "Import built-in".
2. Own procedural (best fit, no licence question): add a function to `make_anims.py`, keep it looping (phase = 2π·i/n).
3. OpenGameArt, CC0 filter, 16–32 px sprites: check the licence per file, note the URL in the commit.
4. Kenney.nl (CC0): download, crop to 52x32, upload as GIF.

## Add a new source

1. Pick or make the animation; run `python3 -I make_anims.py <out> --preview <bazgroly specs>/…-preview.html` and show Greg the preview (plannotator) before anything reaches the lamp.
2. Add the entry to `LOOKS` / `TRIGGER_SOURCE` (announce-agent) or `animation:` (HA automation); extend `test/pixel.test.js`.
3. Run the tests and the dry run, commit, push.
4. Ask Greg (or the orchestrator) before: `upload.sh` on the lab, `lab-deploy announce-agent`, an HA automation reload, any test message to the lamp. Say what he will see on the lamp.
