#!/usr/bin/env node
// Self-check for userscripts/tiktok-to-album.user.js: runs it against a fake Google Photos and
// checks that every run fills one review album. No network, no browser.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const code = readFileSync(new URL('../userscripts/tiktok-to-album.user.js', import.meta.url), 'utf8');

// One visit to Photos. GPTK's getAll* helpers answer [] while no GPTK task runs, as the real ones do.
const visit = async (store, photos, api) => {
  const notes = [];
  const sandbox = {
    setTimeout, setInterval, clearInterval, console,
    location: { pathname: '/' },
    window: { addEventListener() {} },
    document: { createElement: () => ({ style: {} }), body: { append: (box) => notes.push(box.textContent) } },
    GM_getValue: (key, fallback) => (key in store ? JSON.parse(store[key]) : fallback),
    GM_setValue: (key, value) => (store[key] = JSON.stringify(value)),
    GM_registerMenuCommand() {},
    GM_xmlhttpRequest: ({ url, onload }) => onload?.({ status: 200, responseText: url.endsWith('/judge') ? '{"action":"trash"}' : '' }),
    unsafeWindow: {
      JSON,
      gptkApi: { getItemsByTakenDate: async (at) => ({ items: at ? [] : photos }), getItemsByUploadedDate: async () => ({ items: photos }), ...api },
      gptkApiUtils: { getAllAlbums: async () => [], getAllSearchItems: async () => [], getAllMediaInAlbum: async () => [] },
    },
  };
  vm.runInNewContext(code, sandbox);
  for (let i = 0; i < 200 && !/gotowe, dodano|błąd/.test(notes.at(-1)); i++) await new Promise((r) => setTimeout(r, 5));
  return notes.at(-1);
};

const photo = (id) => ({ mediaKey: id, thumb: 'https://lh3.googleusercontent.com/x', timestamp: 1000, creationTimestamp: Date.now() });
const albums = [{ title: 'Wakacje', mediaKey: 'other', items: [] }];
const google = {
  // one album a page, then the empty page Google can end the list with
  getAlbums: async (page) => ({ items: albums.slice(page ?? 0, (page ?? 0) + 1), nextPageId: (page ?? 0) < albums.length ? (page ?? 0) + 1 : undefined }),
  createAlbum: async (title) => albums.push({ title, mediaKey: `album${albums.length}`, items: [] }) && albums.at(-1).mediaKey,
  addItemsToAlbum: async (keys, album) => albums.find((a) => a.mediaKey === album).items.push(...keys),
};
const review = () => albums.filter((a) => a.title === 'do-usuniecia');

const store = {};
assert.match(await visit(store, [photo('a')], google), /dodano 1/);
store.lastRun = '0'; // past the six hour wait
assert.match(await visit(store, [photo('a'), photo('b')], google), /dodano 1/); // 'a' was flagged once: never again
assert.deepEqual(review().map((a) => [...a.items]), [['a', 'b']]);

// a failed album list is not "no album yet"
store.lastRun = '0';
assert.match(await visit(store, [photo('c')], { ...google, getAlbums: async () => null }), /błąd/);
assert.equal(review().length, 1);
console.log('ok');
process.exit(0); // the failed run leaves its lock heartbeat ticking
