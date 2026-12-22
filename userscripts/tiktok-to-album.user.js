// ==UserScript==
// @name         TikToki → album
// @namespace    zalewskigrzegorz
// @version      24
// @description  Every photo and video the local AI judge (bin/photos-judge on the Mac) calls junk goes to the album "do-usuniecia"; after 30 days there it moves to the Photos bin (60 more days to restore). Take a photo out of the album to keep it. Needs Google Photos Toolkit (GPTK).
// @match        https://photos.google.com/*
// @grant        unsafeWindow
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_info
// @grant        GM_xmlhttpRequest
// @grant        GM_registerMenuCommand
// @connect      127.0.0.1
// @connect      lh3.googleusercontent.com
// @connect      googleusercontent.com
// @connect      usercontent.google.com
// @run-at       document-idle
// @updateURL    https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// @downloadURL  https://raw.githubusercontent.com/zalewskigrzegorz/dotfiles/master/userscripts/tiktok-to-album.user.js
// ==/UserScript==

const ALBUM = 'do-usuniecia';
const SEARCHES = ['tiktok', 'meme'];
const EVERY_MS = 6 * 3600e3;
const OVERLAP_MS = 2 * 86400e3; // look two days back: uploads from the phone land late
const SCAN = 6; // bump to rescan the whole library once
const PARALLEL = 3; // judge calls at once
const WAIT_MS = 30 * 86400e3; // days a photo waits in the album before it goes to the bin

// Greg has no console in Vimma: the run reports on the page and the note stays until clicked.
let box;
// Status for the agent debugging this: a local listener on the Mac (not running = ignored).
const diag = (data) => {
  try {
    GM_xmlhttpRequest({ method: 'POST', url: 'http://127.0.0.1:47811/', data: JSON.stringify({ tab: TAB, path: location.pathname, ...data }), onerror() {}, ontimeout() {} });
  } catch {}
};
const TAB = Math.random().toString(36).slice(2, 6);
const notice = (text) => {
  diag({ note: text });
  box ??= Object.assign(document.createElement('div'), { title: 'kliknij, żeby zamknąć', onclick: () => box.remove() });
  box.textContent = text;
  box.style.cssText = 'position:fixed;bottom:16px;right:16px;z-index:99999;padding:10px 14px;border-radius:8px;background:#1E1E2E;color:#F0F0FF;font:14px system-ui;cursor:pointer';
  document.body.append(box);
};
const day = (ms) => new Date(ms).toLocaleDateString('pl-PL');

// GM_xmlhttpRequest as a promise: arraybuffer in, the response out.
// Tampermonkey rejects with a response object, not an Error: turn it into words.
const gm = (opts) => new Promise((ok, fail) => {
  const why = (kind) => (r) => fail(new Error(`${opts.method} ${String(opts.url).slice(0, 80)}: ${kind} ${r?.status ?? ''} ${r?.error ?? r?.statusText ?? ''}`));
  GM_xmlhttpRequest({ timeout: 150e3, ...opts, onload: (r) => (r.status >= 400 ? why('http')(r) : ok(r)), onerror: why('error'), ontimeout: why('timeout') });
});

// The local AI judge (bin/photos-judge). Unreachable = stop, so nothing is flagged on the camera
// rule alone or without its memory.
const askJudge = async (path, data, headers) => {
  try {
    return JSON.parse((await gm({ method: 'POST', url: `http://127.0.0.1:47812/v2/${path}`, data, headers })).responseText);
  } catch (e) {
    throw new Error(`sędzia AI na Macu nie odpowiada (photos-judge): ${e.message}`);
  }
};
// Its memory of every photo that was ever in the album, shared by all copies and reinstalls of this
// script: adds these keys, answers with all of them.
const remember = async (keys) => new Set(await askJudge('flagged', JSON.stringify(keys)));
// A thumbnail in, trash or keep out.
const isJunk = async (it) => {
  const img = await gm({ method: 'GET', url: `${it.thumb}=w512-h512`, responseType: 'arraybuffer' }).catch((e) => {
    diag({ thumb: String(it.thumb).slice(0, 120) });
    throw e;
  });
  return (await askJudge('judge', img.response, { 'X-Key': it.mediaKey })).action === 'trash';
};

// The review album, or null when there is none. GPTK's getAll* helpers answer [] while no GPTK task
// runs, so asking them made a new album on every run: page through the raw api instead.
const findAlbum = async (api) => {
  let page = null;
  do {
    const p = await api.getAlbums(page);
    if (!p) throw new Error('Google nie oddał listy albumów');
    const hit = p.items?.find((a) => a.title === ALBUM);
    if (hit) return hit.mediaKey;
    page = p.nextPageId;
  } while (page);
  return null;
};

// shortcut: getAllAlbums answers [] here (see findAlbum), so this has never binned anything. Switch it
// to raw api reads only when Greg says so: it starts the 30 day clock for the whole album.
// The album is a waiting room: an item in it for WAIT_MS goes to the Photos bin. Album items
// carry their own mediaKey, so items are matched by dedupKey, first seen = when the clock starts.
// One that left the album early was kept by Greg (or deleted by hand): logged for the judge.
const purge = async (api, utils) => {
  const albumKey = (await utils.getAllAlbums()).find((a) => a.title === ALBUM)?.mediaKey;
  if (!albumKey) return;
  const items = await utils.getAllMediaInAlbum(albumKey);
  const since = GM_getValue('since', {});
  const now = Date.now();
  const inAlbum = new Set();
  const due = [];
  for (const it of items) {
    inAlbum.add(it.dedupKey);
    since[it.dedupKey] ??= now;
    if (now - since[it.dedupKey] >= WAIT_MS) due.push(it.dedupKey);
  }
  const left = Object.keys(since).filter((k) => !inAlbum.has(k));
  if (left.length) diag({ leftAlbum: left });
  left.forEach((k) => delete since[k]);
  for (let i = 0; i < due.length; i += 200) {
    const keys = unsafeWindow.JSON.parse(JSON.stringify(due.slice(i, i + 200)));
    await api.moveItemsToTrash(keys);
    keys.forEach((k) => delete since[k]);
  }
  GM_setValue('since', since);
  diag({ purge: { inAlbum: items.length, toBin: due.length, left: left.length } });
  if (due.length) notice(`Do usunięcia: ${due.length} po trzydziestu dniach w albumie poszło do kosza`);
};

const run = async (force) => {
  // Greg's personal library is account /u/0/ (maksim009); /u/1/ is the work account (the @match keeps it out too).
  // Personal account is at root /, work account at /u/1/
  if (location.pathname.startsWith('/u/1/')) return;
  // A full scan takes longer than a visit lasts: it saves where it got to after every page
  // (scanAt, a taken-date cursor) and the next visit goes on from there.
  if (GM_getValue('scan') !== SCAN) GM_setValue('scanAt', null), GM_setValue('scan', SCAN), GM_setValue('scanDone', false);
  const scanDone = GM_getValue('scanDone', false);
  const last = GM_getValue('lastRun', 0);
  if (!force && scanDone && Date.now() - last < EVERY_MS) return;
  // one tab at a time: every open Photos tab runs this, and two scans would fight over scanAt
  const lock = GM_getValue('lock', { tab: '', at: 0 });
  if (lock.tab && Date.now() - lock.at < 60e3) return notice(lock.tab === TAB ? 'Do usunięcia: już działa w tej karcie' : 'Do usunięcia: działa już w innej karcie Zdjęć');
  const beat = () => GM_setValue('lock', { tab: TAB, at: Date.now() });
  beat();
  const beating = setInterval(beat, 20e3);
  window.addEventListener('pagehide', () => GM_setValue('lock', { tab: '', at: 0 }));

  notice('Do usunięcia: start, czekam na GPTK');
  let api;
  for (let i = 0; i < 60 && !(api = unsafeWindow.gptkApi); i++) await new Promise((r) => setTimeout(r, 1000));
  const utils = unsafeWindow.gptkApiUtils;
  if (!api || !utils) return notice('Do usunięcia: brak GPTK, pominięte');
  await purge(api, utils);
  notice('Do usunięcia: GPTK gotowe, pobieram pierwszą porcję');

  // remembered, so anything you took out of the album to keep is never added again. This copy's own
  // list goes along: it holds what was added when the judge did not hear about it.
  let added = await remember(GM_getValue('added', []));
  const kept = new Set(GM_getValue('kept', [])); // the judge said keep: never asked again
  let album = null;
  let total = 0;
  const flag = async (items) => {
    const todo = items.filter((it) => it.thumb && !added.has(it.mediaKey) && !kept.has(it.mediaKey));
    const found = [];
    for (let i = 0; i < todo.length; i += PARALLEL) {
      const chunk = todo.slice(i, i + PARALLEL);
      const junk = await Promise.all(chunk.map(isJunk));
      chunk.forEach((it, j) => (junk[j] ? found.push(it) : kept.add(it.mediaKey)));
      GM_setValue('kept', [...kept]);
      if (i % 30 === 0) notice(`Do usunięcia: AI ocenia porcję, ${i} z ${todo.length}, śmieci ${found.length}`);
    }
    if (!found.length) return;
    // judging a page takes minutes: another copy may have flagged some of these meanwhile
    added = await remember([]);
    const fresh = found.map((it) => it.mediaKey).filter((key) => !added.has(key));
    if (!fresh.length) return;
    album ??= (await findAlbum(api)) ?? (await api.createAlbum(ALBUM));
    // Arrays made here live in Tampermonkey's sandbox; the page cannot read them and GPTK swallows
    // that error, so the album stayed empty. Build the key list in the page's own realm instead.
    for (let i = 0; i < fresh.length; i += 200) {
      const batch = fresh.slice(i, i + 200);
      const keys = unsafeWindow.JSON.parse(JSON.stringify(batch));
      const res = await api.addItemsToAlbum(keys, album);
      diag({ add: keys.length, album, ok: res != null });
      if (res == null) throw new Error('Google nie potwierdził dodania do albumu');
      batch.forEach((key) => added.add(key));
      GM_setValue('added', [...added]);
      await remember(batch);
      total += batch.length;
    }
  };

  if (!scanDone) {
    // the whole library by taken date, newest first, 500 a page; paged by the last item's
    // time minus 1 ms, as GPTK's own filter does, so a cursor saved now works on the next visit
    let at = GM_getValue('scanAt', null);
    let page = null;
    for (;;) {
      const p = await api.getItemsByTakenDate(at, null, page);
      const items = p?.items ?? [];
      const lastTs = Number.isFinite(p?.lastItemTimestamp) ? p.lastItemTimestamp : items.at(-1)?.timestamp;
      diag({ page: items.length, at, lastTs, next: !!p?.nextPageId });
      if (!items.length && !p?.nextPageId) break;
      await flag(items);
      page = p?.nextPageId ?? null;
      if (!lastTs) { if (!page) break; continue; }
      GM_setValue('scanAt', (at = lastTs - 1));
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
  clearInterval(beating);
  GM_setValue('lock', { tab: '', at: 0 });
  GM_setValue('lastRun', Date.now());
  notice(`Do usunięcia: gotowe, dodano ${total} do albumu „${ALBUM}”`);
};
const start = (force) => run(force).catch((e) => {
  GM_setValue('lock', { tab: '', at: 0 });
  diag({ error: String(e?.stack ?? e) });
  notice(`Do usunięcia: błąd, ${e.message ?? e}`);
});
// Tampermonkey menu: run now, past the six hour wait
GM_registerMenuCommand('Do usunięcia: skanuj teraz', () => start(true));
start(false);
