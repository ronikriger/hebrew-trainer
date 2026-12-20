// Offline smoke test for the built web app (web/index.html, sw.js and the data files), in Chromium.
//
//   node web/test/smoke.mjs                 visit once, go offline (Airplane Mode), reopen, check everything
//   node web/test/smoke.mjs --same-data     also check this build keeps the saved data valid: the same
//                                           words/examples/sents/font URLs and cache name as origin/main
//   node web/test/smoke.mjs --same-data=REF the same against another git ref (a commit, branch or tag)
//
// Run it after `python3 scripts/build_web.py`. It needs Playwright with Chromium (`npm i -g playwright`, or
// any copy Node can require). Leave --same-data off for a deploy that changes word or sentence data on purpose.
// Not part of CI: the workflow runs only core.test.js.
//
// Checks, in a fresh browser profile (no saved cache), served like GitHub Pages (max-age=600, under /hebrew-trainer/):
//  1. First visit: the Service Worker takes over and saves words.js, examples.js, sents.js and the 4 fonts.
//  2. Offline: the app reopens from the saved copy with 4,000 words, the examples, the sentences and both fonts
//     (Hebrew and Latin of Frank Ruhl Libre and Rubik), and icons/reset.html still opens the app.
//  3. No console errors or page errors at any point.
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { dirname, join, extname, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const WEB = join(dirname(fileURLToPath(import.meta.url)), '..');
const ROOT = join(WEB, '..');
const BASE = '/hebrew-trainer/';
const arg = process.argv.find((a) => a === '--same-data' || a.startsWith('--same-data='));
const sameRef = arg ? (arg.split('=')[1] || 'origin/main') : null;

const fails = [];
const check = (ok, what) => { console.log(`${ok ? 'ok  ' : 'FAIL'}  ${what}`); if (!ok) fails.push(what); };

// The content-hashed URLs the Service Worker keys its saved data on, and its cache name.
const NEEDS = /(?:words|examples|sents)\.js\?v=[0-9a-f]+|fonts\/[\w.-]+\.woff2\?v=[0-9a-f]+/g;
const dataUrls = (html) => [...new Set(html.match(NEEDS) || [])].sort();
const cacheName = (sw) => (sw.match(/const CACHE = '([^']+)'/) || [])[1];
const html = readFileSync(join(WEB, 'index.html'), 'utf8');
const sw = readFileSync(join(WEB, 'sw.js'), 'utf8');
const urls = dataUrls(html), CACHE = cacheName(sw);

if (sameRef) {
  const show = (p) => execFileSync('git', ['show', `${sameRef}:${p}`], { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 26 });
  const old = dataUrls(show('web/index.html')), oldCache = cacheName(show('web/sw.js'));
  check(CACHE === oldCache, `cache name unchanged vs ${sameRef} (${CACHE})`);
  check(JSON.stringify(urls) === JSON.stringify(old),
    `data and font URLs unchanged vs ${sameRef} (${urls.length})` + (JSON.stringify(urls) === JSON.stringify(old) ? ''
      : `\n      now:    ${urls.join(' ')}\n      before: ${old.join(' ')}`));
}
check(urls.filter((u) => /\.js\?/.test(u)).length === 3 && urls.filter((u) => /woff2/.test(u)).length === 4,
  'index.html links 3 data files and 4 fonts by content hash');

// A static server like GitHub Pages: everything under /hebrew-trainer/, Cache-Control: max-age=600.
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.json': 'application/json',
  '.webmanifest': 'application/manifest+json', '.png': 'image/png', '.woff2': 'font/woff2', '.txt': 'text/plain' };
const server = createServer((req, res) => {
  const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (!path.startsWith(BASE)) { res.writeHead(404).end(); return; }
  let file = normalize(join(WEB, path.slice(BASE.length) || 'index.html'));
  if (!file.startsWith(WEB) || /[\\/](src|test)[\\/]/.test(file.slice(WEB.length))) { res.writeHead(404).end(); return; }
  if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
  if (!existsSync(file)) { res.writeHead(404).end(); return; }
  res.writeHead(200, { 'Content-Type': TYPES[extname(file)] || 'application/octet-stream', 'Cache-Control': 'max-age=600' });
  res.end(readFileSync(file));
});
await new Promise((r) => server.listen(0, 'localhost', r));
// localhost: the app registers its Service Worker only on https or localhost.
const origin = `http://localhost:${server.address().port}`;

const browser = await chromium.launch();
const errors = [];
try {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  ctx.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });
  ctx.on('weberror', (e) => errors.push(String(e.error())));
  const page = await ctx.newPage();

  // 1. First visit, online.
  await page.goto(origin + BASE + '#today');
  await page.waitForFunction(() => !document.getElementById('boot'), null, { timeout: 30000 });
  const ready = await page.evaluate(() => Promise.race([navigator.serviceWorker.ready.then(() => true), new Promise((r) => setTimeout(() => r(false), 20000))]));
  check(ready, 'Service Worker registers and activates');
  const want = urls.map((u) => new URL(u, origin + BASE).href);
  const saved = await page.waitForFunction(async ([name, list]) => {
    const c = await caches.open(name), keys = new Set((await c.keys()).map((r) => r.url));
    return list.every((u) => keys.has(u)) && keys.size;
  }, [CACHE, want], { timeout: 90000, polling: 500 }).then(() => true, () => false);
  check(saved, `first visit saves ${want.length} data files and fonts in "${CACHE}"`);
  check(await page.evaluate(() => !!navigator.serviceWorker.controller), 'Service Worker controls the page');

  // 2. Airplane Mode: reopen from the saved copy.
  await ctx.setOffline(true);
  await page.reload();
  await page.waitForFunction(() => !document.getElementById('boot'), null, { timeout: 30000 });
  const words = await page.evaluate(() => (typeof TOP !== 'undefined' ? TOP.length : 0));
  check(words === 4000, `offline: 4,000 words (${words})`);
  const ex = await page.waitForFunction(() => Array.isArray(self.EXS) && self.EXS.length === 4000, null, { timeout: 20000 }).then(() => true, () => false);
  check(ex, 'offline: examples loaded (4,000 rows)');
  // Sentences load when the app is idle or first needs them; Preview's "More examples" needs them.
  let sents = await page.waitForFunction(() => self.SENTS && Array.isArray(self.SENTS.s) && self.SENTS.s.length > 1000, null, { timeout: 20000 }).then(() => true, () => false);
  check(sents, 'offline: sentences loaded' + (sents ? ` (${await page.evaluate(() => self.SENTS.s.length)})` : ''));
  const fonts = await page.evaluate(async () => {
    const tries = [['Frank Ruhl Libre', 'שלום'], ['Frank Ruhl Libre', 'Hello'], ['Rubik', 'שלום'], ['Rubik', 'Hello']];
    const out = [];
    for (const [f, t] of tries) { const got = await document.fonts.load(`700 20px "${f}"`, t).catch(() => []); out.push(`${f}/${/[א-ת]/.test(t) ? 'he' : 'latin'}:${got.length}`); }
    return out;
  });
  check(fonts.every((f) => f.endsWith(':1')), `offline: fonts load from the saved copy (${fonts.join(', ')})`);
  for (const v of ['words', 'progress', 'setup']) {
    await page.evaluate((h) => { location.hash = '#' + h; }, v);
    await page.waitForTimeout(300);
  }
  const stamp = html.match(/const BUILD=("[^"]*")/), build = stamp ? JSON.parse(stamp[1]) : '';
  const shown = await page.locator('#v-setup').innerText().catch(() => '');
  check(!!build && shown.includes('App version ' + build), `offline: Settings (#setup) shows the build (${build})`);

  // The old Home Screen start page still opens the app offline.
  await page.goto(origin + BASE + 'icons/reset.html');
  await page.waitForURL(/\/hebrew-trainer\/(index\.html)?#today$/, { timeout: 15000 }).catch(() => {});
  await page.waitForFunction(() => typeof TOP !== 'undefined' && !document.getElementById('boot'), null, { timeout: 15000 }).catch(() => {});
  check(await page.evaluate(() => typeof TOP !== 'undefined' && TOP.length === 4000), 'offline: icons/reset.html opens the app');
  await ctx.close();
} finally {
  await browser.close();
  server.close();
}
check(errors.length === 0, `no console or page errors${errors.length ? ':\n      ' + errors.join('\n      ') : ''}`);
console.log(fails.length ? `\n${fails.length} failed` : '\nall passed');
process.exit(fails.length ? 1 : 0);
