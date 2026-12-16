// Offline support for the Hebrew trainer.
// The app opens from its saved copy at once, every time, so a slow or flaky connection never shows a blank screen.
// Meanwhile the newest version downloads in the background, word list and sentences first, then the page.
// When it differs from the saved copy, the open app is told, and it switches the next time you leave it.
// Everything else (icons, fonts) comes from the cache and refreshes in the background.
const CACHE = 'hebrew-trainer-v4';
const CORE = ['./', './index.html', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './icons/apple-touch-icon.png'];
const FONTS = 'https://fonts.googleapis.com/css2?family=Frank+Ruhl+Libre:wght@500;700&family=Rubik:wght@400;500;600;700&display=swap';

// The first visit loads the fonts before this worker is running, so save them now as well:
// the stylesheet plus its Hebrew and Latin font files. If this fails, the app still works offline.
async function saveFonts(c) {
  try {
    const res = await fetch(FONTS, { mode: 'cors' });
    if (!res.ok) return;
    const css = await res.clone().text();
    await c.put(FONTS, res);
    const urls = [];
    for (const block of css.split('/* ').slice(1)) {
      if (!/^(hebrew|latin) \*\//.test(block)) continue;
      const m = block.match(/url\((https:[^)]+)\)/);
      if (m) urls.push(m[1]);
    }
    await Promise.all(urls.map((u) => fetch(u, { mode: 'cors' }).then((r) => r.ok && c.put(u, r)).catch(() => {})));
  } catch (e) { /* offline or blocked: fonts are cached on the next visit instead */ }
}

// Keeps one copy of the word list and of the sentences: the newest.
async function keepNewest(c, req, res) {
  const file = new URL(req.url || req).pathname.split('/').pop();
  for (const k of await c.keys()) if (new URL(k.url).pathname.endsWith('/' + file) && k.url !== (req.url || req)) await c.delete(k);
  await c.put(req, res);
}

// The word list and sentences a newly downloaded page asks for, fetched now so its first launch is instant.
async function prefetchData(c, html) {
  for (const m of html.matchAll(/(?:words|sents)\.js\?v=[0-9a-f]+/g)) {
    const url = new URL(m[0], self.registration.scope).href;
    if (await c.match(url)) continue;
    try {
      const res = await fetch(url);
      if (res.ok) await keepNewest(c, url, res);
    } catch (e) { /* offline: fetched when the page asks for it */ }
  }
}

// Saves a newly downloaded page: its word list and sentences first, so the saved page never points at data
// that isn't here yet, then the page. If it changed, the open app is told a new version is ready.
let storing = Promise.resolve();
function store(res) {
  storing = (async () => {
    const html = await res.text();
    const c = await caches.open(CACHE);
    const old = await c.match('./index.html');
    const before = old ? await old.text() : null;
    if (before === html) return;
    await prefetchData(c, html);
    await c.put('./index.html', new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8' } }));
    if (before !== null) {
      for (const cl of await self.clients.matchAll({ type: 'window', includeUncontrolled: true })) cl.postMessage({ type: 'updated' });
    }
  })().catch(() => {});
}

let hadOld = false, fontsSaved = false;
self.addEventListener('install', (event) => {
  hadOld = !!self.registration.active;
  // The page is downloaded once and saved under both of its addresses; fonts are saved after taking over,
  // so on a slow connection the new version is ready as soon as possible.
  event.waitUntil(caches.open(CACHE).then(async (c) => {
    const res = await fetch('./index.html', { cache: 'no-cache', credentials: 'same-origin' });
    if (!res.ok) throw new Error('page ' + res.status);
    const html = await res.text();
    const page = () => new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
    await c.addAll(CORE.filter((u) => u !== './' && u !== './index.html').map((u) => new Request(u, { cache: 'no-cache' })));
    await prefetchData(c, html);
    await c.put('./index.html', page());
    await c.put('./', page());
  }).then(() => self.skipWaiting()));
});

// Asks a page whether it can switch to a new version by itself. Pages from before this existed don't answer.
function canSwitch(cl) {
  return new Promise((resolve) => {
    const ch = new MessageChannel();
    const t = setTimeout(() => resolve(false), 600);
    ch.port1.onmessage = () => { clearTimeout(t); resolve(true); };
    try { cl.postMessage({ type: 'hello' }, [ch.port2]); } catch (e) { clearTimeout(t); resolve(false); }
  });
}

self.addEventListener('activate', (event) => {
  const updating = hadOld;
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
      .then(async () => {
        // This worker saved the newest page while installing. Open pages that know how are told a new version
        // is ready (when this replaced an older worker); pages from before this existed can't be told, and would
        // stay old, so they're reopened now.
        const open = await self.clients.matchAll({ type: 'window' });
        await Promise.all(open.map(async (cl) => {
          if (await canSwitch(cl)) { if (updating) cl.postMessage({ type: 'updated' }); }
          // Not awaited: the reopened page is served by this worker, which can't serve it until it finishes taking over.
          else if (cl.navigate) cl.navigate(cl.url).catch(() => {});
        }));
      })
      .catch(() => {})
  );
});

// The open app asks for this when you come back to it, so a new version is found without relaunching it.
self.addEventListener('message', (event) => {
  if (!(event.data && event.data.type === 'check')) return;
  const check = fetch('./', { cache: 'no-cache', credentials: 'same-origin' })
    .then((res) => { if (res && res.ok && !res.redirected) { store(res); return storing; } })
    .catch(() => {});
  event.waitUntil(check);
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  const sameOrigin = url.origin === self.location.origin;
  const isFont = url.hostname === 'fonts.googleapis.com' || url.hostname === 'fonts.gstatic.com';
  if (!sameOrigin && !isFont) return;

  if (req.mode === 'navigate') {
    // Only the app itself is opened from the saved copy; any other page (like the reset page) loads normally.
    const scope = new URL(self.registration.scope).pathname;
    if (url.pathname !== scope && url.pathname !== scope + 'index.html') return;
    // Fonts are saved in the background the first time the app opens, never while this worker is taking over
    // (nothing can load until that finishes).
    if (!fontsSaved) { fontsSaved = true; event.waitUntil(caches.open(CACHE).then(saveFonts).catch(() => {})); }
    const saved = caches.match('./index.html');
    // GitHub Pages lets browsers reuse a page for 10 minutes; ask it each time instead (a quick "not changed" if not).
    const net = fetch(req.url, { cache: 'no-cache', credentials: 'same-origin' }).catch(() => fetch(req)).then((res) => {
      // Copy it now, before the page reads the body; the copy is saved in the background.
      if (res && res.ok && !res.redirected) store(res.clone());
      return res;
    });
    event.waitUntil(net.then(() => storing).catch(() => {}));
    event.respondWith(saved.then((hit) => hit || net).catch(() => net).catch(() => Response.error()));
    return;
  }
  // The word list and the example sentences: their URLs carry a content hash, so a cached copy is always the
  // right one. Keep only the newest copy of each.
  const file = url.pathname.split('/').pop();
  if (sameOrigin && (file === 'words.js' || file === 'sents.js')) {
    event.respondWith(
      caches.match(req).then((hit) => hit || fetch(req).then((res) => {
        if (res && res.ok) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => keepNewest(c, req, copy));
        }
        return res;
      }))
    );
    return;
  }

  event.respondWith(
    caches.match(req, { ignoreVary: isFont }).then((hit) => {
      const fresh = fetch(req)
        .then((res) => {
          if (res && (res.ok || res.type === 'opaque')) {
            const copy = res.clone();
            caches.open(CACHE).then((c) => c.put(req, copy));
          }
          return res;
        })
        .catch(() => hit);
      return hit || fresh;
    })
  );
});
