// ==UserScript==
// @name         TikToki → album
// @namespace    zalewskigrzegorz
// @version      9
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
const SCAN = 3; // bump to rescan the whole library once
const PARALLEL = 8;

// Greg has no console in Vimma: the run reports on the page and the note stays until clicked.
let box;
const notice = (text) => {
  box ??= Object.assign(document.createElement('div'), { title: 'kliknij, żeby zamknąć', onclick: () => box.remove() });
  box.textContent = text;
  box.style.cssText = 'position:fixed;bottom:16px;right:16px;z-index:99999;padding:10px 14px;border-radius:8px;background:#1E1E2E;color:#F0F0FF;font:14px system-ui;cursor:pointer';
  document.body.append(box);
};
const day = (ms) => new Date(ms).toLocaleDateString('pl-PL');

// A camera writes its make and model; a download, a meme or a screenshot has none.
const noCamera = (info) => !(Array.isArray(info?.cameraInfo) && info.cameraInfo.some((v) => v != null && v !== ''));

(async () => {
  // A full scan takes longer than a visit lasts: it saves where it got to after every page
  // (scanAt, a taken-date cursor) and the next visit goes on from there.
  if (GM_getValue('scan') !== SCAN) GM_setValue('scanAt', null), GM_setValue('scan', SCAN), GM_setValue('scanDone', false);
  const scanDone = GM_getValue('scanDone', false);
  const last = GM_getValue('lastRun', 0);
  if (scanDone && Date.now() - last < EVERY_MS) return;

  notice('Do usunięcia: start, czekam na GPTK');
  let api;
  for (let i = 0; i < 60 && !(api = unsafeWindow.gptkApi); i++) await new Promise((r) => setTimeout(r, 1000));
  const utils = unsafeWindow.gptkApiUtils;
  if (!api || !utils) return notice('Do usunięcia: brak GPTK, pominięte');
  notice('Do usunięcia: GPTK gotowe, pobieram pierwszą porcję');

  // remembered, so anything you took out of the album to keep is never added again
  const added = new Set(GM_getValue('added', []));
  let album = null;
  let total = 0;
  const flag = async (items) => {
    const todo = items.filter((it) => !added.has(it.mediaKey));
    const found = [];
    for (let i = 0; i < todo.length; i += PARALLEL) {
      const chunk = todo.slice(i, i + PARALLEL);
      const infos = await Promise.all(chunk.map((it) => api.getItemInfoExt(it.mediaKey).catch(() => null)));
      chunk.forEach((it, j) => infos[j] && noCamera(infos[j]) && found.push(it));
      if (i % 80 === 0) notice(`Do usunięcia: sprawdzam porcję, \${i} z \${todo.length}, bez aparatu \${found.length}`);
    }
    if (!found.length) return;
    album ??= (await utils.getAllAlbums()).find((a) => a.title === ALBUM) ?? { title: ALBUM, isShared: false, itemCount: 0, mediaKey: await api.createAlbum(ALBUM) };
    await utils.addToExistingAlbum(found, album);
    found.forEach((f) => added.add(f.mediaKey));
    GM_setValue('added', [...added]);
    total += found.length;
  };

  if (!scanDone) {
    // the whole library by taken date, newest first, 500 a page; paged by the last item's
    // time minus 1 ms, as GPTK's own filter does, so a cursor saved now works on the next visit
    let at = GM_getValue('scanAt', null);
    for (;;) {
      const p = await api.getItemsByTakenDate(at, null, null);
      const items = p?.items ?? [];
      if (!items.length || !p.lastItemTimestamp) break;
      await flag(items);
      GM_setValue('scanAt', (at = p.lastItemTimestamp - 1));
      notice(`Do usunięcia: przejrzane do ${day(at)}, dodano w tej wizycie ${total}. Postęp zapisany, możesz zamknąć kartę.`);
    }
    for (const q of SEARCHES) await flag(await utils.getAllSearchItems(q));
    GM_setValue('scanDone', true);
  } else {
    // later runs: only uploads since the last run
    const since = last - OVERLAP_MS;
    let page = null;
    do {
      const p = await api.getItemsByUploadedDate(page);
      const items = p.items ?? [];
      await flag(items.filter((it) => it.creationTimestamp >= since));
      if (items.length && items[items.length - 1].creationTimestamp < since) break;
      page = p.nextPageId;
    } while (page);
    for (const q of SEARCHES) await flag(await utils.getAllSearchItems(q));
  }
  GM_setValue('lastRun', Date.now());
  notice(`Do usunięcia: gotowe, dodano ${total} do albumu „${ALBUM}”`);
})().catch((e) => notice(`Do usunięcia: błąd, ${e.message ?? e}`));
