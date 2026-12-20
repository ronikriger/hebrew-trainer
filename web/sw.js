// Offline support for the Hebrew trainer.
//
// Opening the app (navigation) is network-first: GitHub is asked for the newest page, and if it hasn't answered
// within 3 seconds, or you're offline, the saved copy opens instead. The download carries on in the background
// and is saved for next time; if it turned out to be a newer version, the open app is told (see app.html).
//
// Everything else the app needs (word list, fonts, examples, sentences) is saved in the background once the new
// helper is running, never during install or activation, so the app also opens in Airplane Mode after one visit.
//
// Rules (see CLAUDE.md): nothing here ever waits on an outside server; install and activation only touch this
// site and never fail on a bad connection; no page is ever reloaded from here.
const CACHE = 'hebrew-trainer-v4'; // also holds the saved word list: keep this name
const WAIT_MS = 3000;
const PAGE = './index.html';
const EXTRAS = ['./manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './icons/apple-touch-icon.png'];

// The files a page needs, from its HTML. Each has its own content hash (scripts/build_web.py), so an update that
// changes only the app downloads none of them again. In the order they're saved: what opening the app needs (the
// word list, the fonts), then the examples, then the sentences (the largest file).
const NEEDS = /(?:words|examples|sents)\.js\?v=[0-9a-f]+|fonts\/[\w.-]+\.woff2\?v=[0-9a-f]+/g;
const order = (u) => (/words|fonts/.test(u) ? 0 : /examples/.test(u) ? 1 : 2);
const isData = (path) => /\/(?:words|examples|sents)\.js$/.test(path) || /\/fonts\/[\w.-]+\.woff2$/.test(path);

// Keeps one copy of each file (the word list, a font...): the newest.
async function keepNewest(c, req, res) {
  const file = new URL(req.url || req).pathname.split('/').pop();
  for (const k of await c.keys()) if (new URL(k.url).pathname.endsWith('/' + file) && k.url !== (req.url || req)) await c.delete(k);
  await c.put(req, res);
}

// Saves the files a page needs that aren't saved yet, one at a time in the order above. Only complete 200
// answers are kept (a download cut off halfway makes put() fail); any failure is skipped silently and tried again
// next time. `only`: limit to the files matching it.
async function saveNeeds(html, only) {
  const c = await caches.open(CACHE);
  const urls = [...new Set(html.match(NEEDS) || [])].filter((u) => !only || only.test(u)).sort((a, b) => order(a) - order(b));
  for (const u of urls) {
    const url = new URL(u, self.registration.scope).href;
    try {
      if (await c.match(url)) continue;
      const res = await fetch(url);
      if (res.status === 200 && res.type === 'basic') await keepNewest(c, url, res);
    } catch (e) { /* offline or cut off: next time */ }
  }
}
// One run at a time, for the newest saved page.
let saving = null;
function saveAll() {
  if (!saving) {
    saving = caches.match(PAGE).then((r) => (r ? r.text() : '')).then((html) => html && saveNeeds(html))
      .catch(() => {}).then(() => { saving = null; });
  }
  return saving;
}

const asPage = (html) => new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });

// `v: 2` marks messages from this worker; the app ignores the plain 'updated' older workers sent, which could
// otherwise reload a page that's already new.
// Saves a downloaded page as the copy to open next time. `background`: the open app is showing the older saved
// copy, so also fetch the data the new page needs, and tell the app a new version is ready.
let storing = Promise.resolve();
function store(res, background) {
  storing = storing.then(async () => {
    const html = await res.text();
    const c = await caches.open(CACHE);
    const old = await c.match(PAGE);
    const before = old ? await old.text() : null;
    if (before === html) return;
    // The new page can't open without its word list: saved first, so the update also works offline later.
    if (background) await saveNeeds(html, /words/);
    await c.put(PAGE, asPage(html));
    if (background && before !== null) {
      for (const cl of await self.clients.matchAll({ type: 'window' })) cl.postMessage({ type: 'updated', v: 2 });
    }
  }).catch(() => {}).then(() => saveAll());
  return storing;
}

const fresh = (url) => fetch(url, { cache: 'no-cache', credentials: 'same-origin' });

let hadOld = false;
self.addEventListener('install', (event) => {
  hadOld = !!self.registration.active;
  // Best effort only: a failed or slow download never stops the new worker from taking over; the page is
  // network-first anyway. Only the page and icons here: the data and fonts are saved after activation.
  event.waitUntil((async () => {
    const c = await caches.open(CACHE);
    await Promise.all([
      fresh(PAGE).then((res) => (res.ok && !res.redirected ? res.text().then((h) => c.put(PAGE, asPage(h))) : null)),
      ...EXTRAS.map((u) => fresh(u).then((res) => (res.ok ? c.put(u, res) : null))),
    ].map((p) => p.catch(() => {})));
  })().then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  const updating = hadOld;
  event.waitUntil((async () => {
    for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k);
    // Fonts were saved by earlier versions; they now always come from Google (or system fonts when it's slow).
    const c = await caches.open(CACHE);
    for (const k of await c.keys()) if (/^https:\/\/fonts\.(googleapis|gstatic)\.com\//.test(k.url) || new URL(k.url).pathname === new URL('./', self.registration.scope).pathname) await c.delete(k);
    await self.clients.claim();
  })().catch(() => {}).then(() => {
    // Not part of activation (nothing waits on it): pages that are open now are brought to the new version, and
    // the word list, fonts, examples and sentences are saved in the background (the open app also asks for this).
    if (updating) bringOpenPagesUpToDate();
    saveAll();
  }));
});

// Asks an open page which build it runs. New pages answer {v: 2, build}; pages from before mid-December 2026
// answer 'ok' or nothing at all.
function ask(cl) {
  return new Promise((resolve) => {
    const ch = new MessageChannel();
    const t = setTimeout(() => resolve(null), 2000);
    ch.port1.onmessage = (e) => { clearTimeout(t); resolve(e.data || 'ok'); };
    try { cl.postMessage({ type: 'hello' }, [ch.port2]); } catch (e) { clearTimeout(t); resolve(null); }
  });
}

async function bringOpenPagesUpToDate() {
  try {
    const saved = await caches.match(PAGE);
    const m = saved && (await saved.text()).match(/const BUILD="([^"]*)"/);
    let newest = null;
    try { newest = m ? JSON.parse('"' + m[1] + '"') : null; } catch (e) { /* unreadable: treat pages as older */ }
    for (const cl of await self.clients.matchAll({ type: 'window' })) {
      const reply = await ask(cl);
      if (reply && reply.v >= 2 && newest && reply.build === newest) continue; // already the newest
      if (reply) cl.postMessage({ type: 'updated', v: 2 }); // switches once, only if not in use (app.html)
      // Can't be told: reopen it once, so an app resumed from the background doesn't stay old indefinitely.
      else if (cl.navigate) cl.navigate(cl.url).catch(() => {});
    }
  } catch (e) { /* best effort */ }
}

// 'check': the open app asks for this when you come back to it (a Home Screen app is resumed, not reopened).
// 'precache': sent by the app a few seconds after it opens; saves whatever is still missing.
self.addEventListener('message', (event) => {
  const type = event.data && event.data.type;
  if (type === 'check') event.waitUntil(fresh(PAGE).then((res) => (res.ok && !res.redirected ? store(res, true) : null)).catch(() => {}));
  else if (type === 'precache') event.waitUntil(saveAll());
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return; // fonts and everything else outside: straight to the browser

  if (req.mode === 'navigate') {
    const scope = new URL(self.registration.scope).pathname;
    // Home Screen icons added while the old reset page was open start at icons/reset.html. Answered here, so
    // they open the app offline too: a tiny page that goes straight to the app (nothing is cleared).
    if (url.pathname === scope + 'icons/reset.html') {
      const app = new URL('./#today', self.registration.scope).href;
      event.respondWith(new Response(`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Hebrew trainer</title><meta http-equiv="refresh" content="0;url=${app}"><script>location.replace(${JSON.stringify(app)})</script><a href="${app}">Open the Hebrew trainer</a>`, { headers: { 'Content-Type': 'text/html; charset=utf-8' } }));
      return;
    }
    // Only the app itself; any other page here loads normally.
    if (url.pathname !== scope && url.pathname !== scope + 'index.html') return;
    let servedSaved = false;
    const net = fresh(req.url);
    // Saved in the background whichever copy opens; it only counts as an update if the saved one opened.
    event.waitUntil(net.then((res) => (res.ok && !res.redirected ? store(res.clone(), servedSaved) : null)).catch(() => {}));
    event.respondWith((async () => {
      const timeout = new Promise((resolve) => setTimeout(() => resolve(null), WAIT_MS));
      const first = await Promise.race([net.then((r) => r.clone()).catch(() => null), timeout]);
      if (first && first.ok) return first;
      const saved = await caches.match(PAGE);
      if (saved) { servedSaved = true; return saved; }
      return first || net.then((r) => r.clone()).catch(() => Response.error());
    })());
    return;
  }

  // The word list, examples, sentences and fonts: their URLs carry a content hash, so a saved copy is always the
  // right one. Keep only the newest copy of each.
  if (isData(url.pathname)) {
    event.respondWith(
      caches.match(req).then((hit) => hit || fetch(req).then((res) => {
        if (res && res.status === 200 && res.type === 'basic' && url.search) {
          const copy = res.clone();
          event.waitUntil(caches.open(CACHE).then((c) => keepNewest(c, req, copy)).catch(() => {}));
        }
        return res;
      }))
    );
    return;
  }

  // Icons and the manifest: the saved copy at once, refreshed in the background.
  event.respondWith(
    caches.match(req).then((hit) => {
      const update = fetch(req)
        .then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            event.waitUntil(caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {}));
          }
          return res;
        })
        .catch(() => hit || Response.error());
      return hit || update;
    })
  );
});
