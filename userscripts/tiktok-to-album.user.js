// ==UserScript==
// @name         TikToki → album
// @namespace    zalewskigrzegorz
// @version      6
// @description  Every photo or video that no camera took (downloaded TikToks, memes, screenshots) goes to the album "do-usuniecia" for review, plus Google search hits for "tiktok" and "meme". Never deletes anything. Needs Google Photos Toolkit (GPTK).
// @match        https://photos.google.com/*
// @grant        unsafeWindow
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_info
// @run-at       document-idle
// @updateURL    https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// @downloadURL  https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// ==/UserScript==

const ALBUM = 'do-usuniecia';
const SEARCHES = ['tiktok', 'meme'];
const EVERY_MS = 6 * 3600e3;
const OVERLAP_MS = 2 * 86400e3; // look two days back: uploads from the phone land late
const SCAN = 2; // bump to rescan the whole library once
const PARALLEL = 8;

// Greg has no console in Vimma: the run reports on the page and the note stays until clicked.
let box;
const notice = (text) => {
  box ??= Object.assign(document.createElement('div'), { title: 'kliknij, żeby zamknąć', onclick: () => box.remove() });
  box.textContent = text;
  box.style.cssText = 'position:fixed;bottom:16px;right:16px;z-index:99999;padding:10px 14px;border-radius:8px;background:#1E1E2E;color:#F0F0FF;font:14px system-ui;cursor:pointer';
  document.body.append(box);
};

// A camera writes its make and model; a download, a meme or a screenshot has none.
const noCamera = (info) => !(Array.isArray(info?.cameraInfo) && info.cameraInfo.some((v) => v != null && v !== ''));

(async () => {
  const last = GM_getValue('lastRun', 0);
  const fullScan = GM_getValue('scan') !== SCAN;
  const updated = GM_getValue('version') !== GM_info.script.version; // a new version runs at once
  if (!updated && !fullScan && Date.now() - last < EVERY_MS) return;

  notice('Do usunięcia: start, czekam na GPTK');
  let api;
  for (let i = 0; i < 60 && !(api = unsafeWindow.gptkApi); i++) await new Promise((r) => setTimeout(r, 1000));
  const utils = unsafeWindow.gptkApiUtils;
  if (!api || !utils) return notice('Do usunięcia: brak GPTK, pominięte');

  // newest uploads first; a full scan reads the whole library
  const since = fullScan || !last ? 0 : last - OVERLAP_MS;
  const items = [];
  let page = null;
  do {
    const p = await api.getItemsByUploadedDate(page);
    const got = p.items ?? [];
    items.push(...got.filter((it) => it.creationTimestamp >= since));
    if (got.length && got[got.length - 1].creationTimestamp < since) break;
    page = p.nextPageId;
    notice(`Do usunięcia: czytam bibliotekę, ${items.length} pozycji`);
  } while (page);

  // remembered, so anything you took out of the album to keep is never added again
  const added = new Set(GM_getValue('added', []));
  const todo = items.filter((it) => !added.has(it.mediaKey));
  const found = [];
  for (let i = 0; i < todo.length; i += PARALLEL) {
    const chunk = todo.slice(i, i + PARALLEL);
    const infos = await Promise.all(chunk.map((it) => api.getItemInfoExt(it.mediaKey).catch(() => null)));
    chunk.forEach((it, j) => infos[j] && noCamera(infos[j]) && found.push(it));
    if (i % 400 === 0) notice(`Do usunięcia: sprawdzono ${i} z ${todo.length}, bez aparatu ${found.length}`);
  }
  // Google's own search reads logos and captions: TikTok watermarks and memes
  for (const q of SEARCHES) found.push(...(await utils.getAllSearchItems(q)));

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
  GM_setValue('scan', SCAN);
  notice(`Do usunięcia: sprawdzono ${todo.length}, dodano ${hits.length} do albumu „${ALBUM}”`);
})().catch((e) => notice(`Do usunięcia: błąd, ${e.message ?? e}`));
