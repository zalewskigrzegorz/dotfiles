// ==UserScript==
// @name         TikToki → album
// @namespace    zalewskigrzegorz
// @version      3
// @description  Adds TikTok downloads (file name "v" + 31 chars + ".mp4") and Google search hits for "tiktok" and "meme" to the album "tiktoki-podglad". Never deletes anything. Needs Google Photos Toolkit (GPTK).
// @match        https://photos.google.com/*
// @grant        unsafeWindow
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_info
// @run-at       document-idle
// @updateURL    https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// @downloadURL  https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// ==/UserScript==

const ALBUM = 'tiktoki-podglad';
const TIKTOK = /^v[0-9a-z]{31}\.mp4$/; // TikTok CDN video id, e.g. v26044gc0000d7stsg7og65v2ftve6jg.mp4
const SEARCHES = ['tiktok', 'meme'];
const EVERY_MS = 7 * 86400e3; // once a week, on the first Google Photos visit after that
const OVERLAP_MS = 2 * 86400e3; // look two days back: uploads from the phone land late

// Greg has no console in Vimma: every run says what it did on the page for 8 s.
const notice = (text) => {
  const el = Object.assign(document.createElement('div'), { textContent: text });
  el.style.cssText = 'position:fixed;bottom:16px;right:16px;z-index:99999;padding:10px 14px;border-radius:8px;background:#1E1E2E;color:#F0F0FF;font:14px system-ui';
  document.body.append(el);
  setTimeout(() => el.remove(), 8000);
};

(async () => {
  const last = GM_getValue('lastRun', 0);
  const updated = GM_getValue('version') !== GM_info.script.version; // a new version runs at once
  if (!updated && Date.now() - last < EVERY_MS) return;

  let api;
  for (let i = 0; i < 60 && !(api = unsafeWindow.gptkApi); i++) await new Promise((r) => setTimeout(r, 1000));
  const utils = unsafeWindow.gptkApiUtils;
  if (!api || !utils) return notice('TikToki → album: brak GPTK, pominięte');

  // newest uploads first; the first run scans the whole library
  const since = last ? last - OVERLAP_MS : 0;
  const videos = [];
  let page = null;
  do {
    const p = await api.getItemsByUploadedDate(page);
    const items = p.items ?? [];
    videos.push(...items.filter((it) => it.duration && it.creationTimestamp >= since));
    if (items.length && items[items.length - 1].creationTimestamp < since) break;
    page = p.nextPageId;
  } while (page);

  const found = [];
  if (videos.length) {
    const info = await utils.getBatchMediaInfoChunked(videos);
    const names = new Map(info.map((i) => [i.mediaKey, i.fileName ?? '']));
    found.push(...videos.filter((v) => TIKTOK.test(names.get(v.mediaKey) ?? '')));
  }
  // Google's own search reads logos and captions: TikTok watermarks and memes the file name misses
  for (const q of SEARCHES) found.push(...(await utils.getAllSearchItems(q)));

  // remembered, so anything you took out of the album to keep is never added again
  const added = new Set(GM_getValue('added', []));
  const hits = [...new Map(found.map((f) => [f.mediaKey, f])).values()].filter((f) => !added.has(f.mediaKey));
  if (hits.length) {
    let album = (await utils.getAllAlbums()).find((a) => a.title === ALBUM);
    if (!album) album = { title: ALBUM, isShared: false, itemCount: 0, mediaKey: await api.createAlbum(ALBUM) };
    await utils.addToExistingAlbum(hits, album);
    hits.forEach((h) => added.add(h.mediaKey));
    GM_setValue('added', [...added]);
  }
  GM_setValue('lastRun', Date.now());
  GM_setValue('version', GM_info.script.version);
  notice(`TikToki → album: ${videos.length} nowych filmów sprawdzonych, ${hits.length} dodanych do „${ALBUM}”`);
})().catch((e) => notice(`TikToki → album: błąd, ${e.message ?? e}`));
