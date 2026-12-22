#!/usr/bin/env node
// Self-check for userscripts/tiktok-to-album.user.js: runs it against a fake Google Photos and the real
// bin/photos-judge (scratch state, no model), and checks that every run fills one review album and that
// a photo flagged once never comes back. No network, no browser.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const code = readFileSync(new URL('../userscripts/tiktok-to-album.user.js', import.meta.url), 'utf8');

const state = mkdtempSync(join(tmpdir(), 'photos-judge-'));
const judge = spawn('python3', ['-B', '-c', `
import importlib.machinery, importlib.util, pathlib, sys
loader = importlib.machinery.SourceFileLoader("judge", sys.argv[1])
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("judge", loader))
loader.exec_module(m)
m.STATE, m.judge = pathlib.Path(sys.argv[2]), lambda data: ("trash", "test")
s = m.http.server.ThreadingHTTPServer(("127.0.0.1", 0), m.H)
print(s.server_address[1], flush=True)
s.serve_forever()`, fileURLToPath(new URL('../bin/photos-judge', import.meta.url)), state], { stdio: ['ignore', 'pipe', 'inherit'] });
process.on('exit', () => { judge.kill(); rmSync(state, { recursive: true }); });
const port = Number((await once(judge.stdout, 'data'))[0]);
const ask = (url, body, headers) => fetch(url.replace(':47812', `:${port}`), { method: 'POST', body, headers });
const remembered = async () => (await (await ask('http://127.0.0.1:47812/v2/flagged', '[]')).json()).sort();

// One visit to Photos. GPTK's getAll* helpers answer [] while no GPTK task runs, as the real ones do.
const visit = async (store, photos, api, judgeDown = () => false) => {
  const notes = [];
  const sandbox = {
    setTimeout, setInterval, clearInterval, console,
    location: { pathname: '/' },
    window: { addEventListener() {} },
    document: { createElement: () => ({ style: {} }), body: { append: (box) => notes.push(box.textContent) } },
    GM_getValue: (key, fallback) => (key in store ? JSON.parse(store[key]) : fallback),
    GM_setValue: (key, value) => (store[key] = JSON.stringify(value)),
    GM_registerMenuCommand() {},
    GM_xmlhttpRequest: async ({ url, data, headers, onload, onerror }) => {
      if (!url.includes(':47812')) return onload?.({ status: 200, responseText: '', response: 'jpg' });
      if (judgeDown(url, data)) return onerror({});
      const r = await ask(url, data, headers);
      onload({ status: r.status, statusText: r.statusText, responseText: await r.text() });
    },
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

// thrown out of the album, then a reinstall or a second copy with an empty memory: they stay out
const album = review()[0];
album.items = [];
assert.match(await visit({}, [photo('a'), photo('b')], google), /dodano 0/);
assert.deepEqual(album.items, []);

// an add Google did not confirm is not remembered, so the next run flags the photo
for (const addItemsToAlbum of [async () => null, async () => { throw new Error('x'); }]) {
  assert.match(await visit({}, [photo('d')], { ...google, addItemsToAlbum }), /błąd/);
}
assert.deepEqual(await remembered(), ['a', 'b']);
assert.match(await visit({}, [photo('d')], google), /dodano 1/);

// added, but the judge died before it heard: the copy tells it on the next run
const lost = {};
assert.match(await visit(lost, [photo('e')], google, (url, data) => url.endsWith('/flagged') && data !== '[]'), /błąd/);
assert.deepEqual(await remembered(), ['a', 'b', 'd']);
delete lost.lock; // the tab was closed
assert.match(await visit(lost, [], google), /dodano 0/);
assert.deepEqual(await remembered(), ['a', 'b', 'd', 'e']);

// a script from before the memory cannot report what it adds, so it gets no verdicts
assert.equal((await ask('http://127.0.0.1:47812/judge', 'jpg')).status, 426);
console.log('ok');
process.exit(0); // the failed run leaves its lock heartbeat ticking
