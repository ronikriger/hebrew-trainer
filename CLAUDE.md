# Hebrew Trainer — working rules

Personal Hebrew vocabulary trainer. Three engines share one set of learning rules: web (`web/`), iPhone (`App/`, `Packages/HebrewCore`, `Shared/`, `Widgets/`), Rust (`rust/`, `bridge/`). Live web app: https://ronikriger.github.io/hebrew-trainer/ (public repo: never commit a sync token or anyone's exported progress).

## Layout (web)
- `web/src/app.html` — **source of truth** for all UI, CSS and app JS (one file, ~3280 lines). Never hand-edit the built files below.
- `web/src/core.js` — learning engine (mirrored in Swift and Rust; rule changes must stay identical in all three). `web/src/packs.js`, `top4000.json`, `sents.json` — data.
- `web/index.html`, `web/words.js`, `web/examples.js`, `web/sents.js` — **build output, committed**. `web/sw.js` and `web/manifest.webmanifest` are hand-written. `web/icons/` and `web/fonts/` (self-hosted Frank Ruhl Libre + Rubik, hebrew/latin woff2, OFL) are copied whole to the site; a new top-level file must be added to the `cp` line in `web.yml`.
- `.github/workflows/web.yml` — on push to `main` touching `web/**`, `scripts/build_web.py` or the workflow: runs tests, builds, then force-pushes `site/` to the `gh-pages` branch (GitHub Pages serves that). `ios.yml` builds the iPhone app and ignores `web/**`.
- Branches: `main` (deploys) and `claude/interactive-sorting` (kept equal to `main`).

## Commands
- Build: `python3 scripts/build_web.py` (inlines core and packs into `web/index.html`, writes `words.js` (sync, first screen), `examples.js` (after first paint) and `sents.js` (idle or first need), each with its own content hash, hashes the font URLs, stamps the build version). Data stays plain JS-literal scripts: measured faster than `JSON.parse` strings or `fetch().json()`.
- Test: `node --test web/test/core.test.js` (15 tests; cases from `web/test/cases.json`).
- Offline smoke test (after a build; needs Playwright + Chromium, not run in CI): `node web/test/smoke.mjs --same-data`. Serves `web/` like GitHub Pages, visits once, then reopens in Airplane Mode: 4,000 words, examples, sentences, both fonts, `icons/reset.html`, Settings build stamp, zero console errors. `--same-data` (default ref `origin/main`, or `--same-data=REF`) also fails if the cache name or any data/font URL hash changed; drop it for a deploy that changes word or sentence data on purpose.
- Ship: commit source and rebuilt `web/index.html`, then `git push origin HEAD:main`. Live about a minute later. Check with `gh run list --repo ronikriger/hebrew-trainer --workflow web.yml --limit 1`, then fetch `https://ronikriger.github.io/hebrew-trainer/` and confirm the new build stamp.

## Saved data (never break, never wipe)
- localStorage `hebtrainer.v2` (progress; `hebtrainer.v1` is read once for migration), `hebtrainer.v2.ui` (per-device UI choices), `hebtrainer.v2.gh` (sync token: private), `hebtrainer.v2.hide.<name>` (dismissed hints), `hebtrainer.v2.pv` (words seen in Preview, per device, deliberately not synced: the iPhone app rebuilds word bodies from a fixed field list, so new per-word fields would be dropped).
- IndexedDB database `hebtrainer`, object store `kv`, key `state` (mirror copy of progress).
- Sync: a private GitHub gist file `hebrew-trainer-progress.json`; the iPhone app reads the same format.
- Changes must be 100% backward compatible: add fields only, migrate idempotently, older copies must still read the saved format. Never ask the user to clear site data or reinstall unless progress is synced or exported first.

## Process rules
- **Plan before editing** for any UI, multi-file or Service Worker change: under 15 lines, then wait for approval.
- **Diagnose first, read-only,** for live, deployment or caching bugs: check workflow runs, live headers and the served files, and reproduce before changing anything. Never push speculative patch loops.
- Do not rename the cache `hebrew-trainer-v4` casually: it holds the saved word list. Hosting stays on GitHub Pages (not Cloudflare). Spot-check rules (`spotChance`, `wordDifficulty`) are mirrored in Swift and Rust; do not change them in one place only.

## Service Worker / PWA rules (`web/sw.js`, registration near the end of `app.html`)
- HTML navigation (`index.html`) is **network-first**: ask GitHub with `cache: 'no-cache'` (Pages sends `max-age=600`), and fall back to the saved copy after a 3-second timeout or when offline. Keep fetching in the background and save the result for next time.
- Register with `navigator.serviceWorker.register('sw.js', { updateViaCache: 'none' })`.
- Never block install, activation, first paint or page load on fonts or any external asset: fonts are self-hosted with `font-display:swap` and system fallbacks, and are never fetched or awaited in `install`/`activate`.
- Data and fonts are saved **after** activation (`saveAll`, also on the app's `precache` message) in priority order: words.js + fonts, examples.js, sents.js. Only complete 200 responses; failures are silent. Content-hashed URLs mean a UI-only deploy re-downloads none of them. This is what makes Airplane Mode work after one visit.
- Guard `skipWaiting()` / `clients.claim()` and any forced reload against deadlocks and loops: at most one clean reload per update, never while the user is mid-session, activation must finish quickly.
- How open pages update: after taking over, the worker asks each page its build (`hello` → `{v:2, build}`). Same build: left alone. Older build: sent `{type:'updated', v:2}`, and the page reloads once only if untouched within 15 s of opening or returning, else on the next return. No answer (pages built before 16 Dec 2026): reopened once with `client.navigate`. Pages ignore `updated` without `v`. Returning to the app posts `check` so a resumed Home Screen app finds updates.
- Keep `web/icons/reset.html` (a plain redirect to `../#today`) and the worker's offline answer for it: the user's Home Screen icon was added while the old reset page was open, so it starts there.
- Clean up old caches only in `activate`, and never delete the saved word list while a newer one is not stored.
- Settings (route `#setup`; views are `today`, `words`, `add`, `progress`, `setup`) shows the git commit hash and build timestamp (`BUILD`, stamped by `scripts/build_web.py`).

## Performance rules
- Full-list scans (`active`, `dueWords`, `weakest`, `newWords`, `goalStats`, `bandStats`) are memoized behind `GEN` (bumped by `saveLocal`, `applyBody`, merges, `linkTop`). Any code that changes a word must save it (`saveWord`) or bump `GEN`.
- Launch must not rewrite progress when nothing changed: the IndexedDB merge only redraws/saves on body changes (`mergeIn.body`); `refreshMissions` saves only when missions change.

## UI rules
- Learning loop: Sort (cards or 24-word grid) → Preview (no answers, marks words previewed) → Recall (5–8 word untimed rounds; misses come back 2 questions later). Lessons only take new words already previewed.
- Mobile-first for the iOS Safari Home Screen PWA (standalone): respect `env(safe-area-inset-*)`, keep primary controls in the bottom thumb zone, 44px minimum targets, no hover-only actions.
- Hebrew is RTL with the `.he` class (`direction:rtl; unicode-bidi:isolate`, font `var(--he)`, Frank Ruhl Libre with system fallback). Nikud (vowel marks) is toggleable and must not shift layout (reserve line height).
- Light and dark mode both must work. Respect `prefers-reduced-motion`.
- Phone layout limits to keep: on Today the main button (`.dock`) is fixed above the tab bar, and the Quick check card must sit clear of it before scrolling at iPhone 13/15 Safari sizes (390×664, 393×659), pop quiz included; on iPhone SE it only has to scroll clear. The sort grid (24 tiles + Know all/Next) must fit without scrolling down to 375×548 (compact rules under `max-height:760px` and `600px`; tiles stay 44px).

## Verification (before every push)
1. Run the build and the 15 tests; fix any failure.
2. Open the page in Playwright (desktop and an iPhone viewport): no console or page errors, no overflow or clipped controls, existing progress loads.
3. For any Service Worker or data-loading change: also run `node web/test/smoke.mjs` (with `--same-data` unless the data changed on purpose) and Airplane Mode after one visit with the browser cache cleared (4,000 words, examples, sentences, fonts). For any Service Worker change: seed an **older cached build** (`git show <old-commit>:web/index.html` and `sw.js` served from a local server with GitHub's `Cache-Control: max-age=600`), upgrade it under throttled 3G with Google Fonts unreachable, and confirm it ends on the new version in one clean reload with saved progress intact. Also test a first visit, offline launch, and coming back to a backgrounded app.
4. After deploy: confirm the workflow passed, the live `sw.js` and `index.html` match, and Settings shows the new build.
