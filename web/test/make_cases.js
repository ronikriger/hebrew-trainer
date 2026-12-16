// Writes web/test/cases.json: answers run through the web engine (core.js) with what it got after each one.
// The iPhone engine (HebrewCore) and the Rust engine replay the same answers and must get the same results.
// Run: node web/test/make_cases.js
const fs = require('fs'), path = require('path');
const C = require('../src/core.js');
const { DAY, MIN } = C;
const rng = (seed) => { let s = seed >>> 0 || 1; return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; }; };
const sod = (t) => t - (t % DAY);
const fitted = { w: [0.3, 0.9, 2.5, 9, 5.4, 1.1, 0.95, 0.04, 1.8, 0.12, 1.1, 1.9, 0.09, 0.3, 1.5, 0.25, 2.6], s0: { c: [0.2, 0.6, 1.8, 6], r: [0.15, 0.5, 1.2, 4] } };
const T0 = Date.UTC(2026, 0, 5, 9);
const sequences = [];
for (let n = 0; n < 60; n++) {
  const r = rng(1000 + n), P = n % 2 ? fitted : C.defaults(), M = C.model(P), ret = n % 3 === 2 ? 0.85 : 0.9;
  let k = C.NEWWAYS(), t = T0 + Math.floor(r() * 5) * DAY + Math.floor(r() * 600) * MIN;
  const steps = [];
  if (n % 10 === 9) { k = C.knewWays(k, 30 + n, t); steps.push({ t, knew: 30 + n, after: C.packWays(k) }); t += (30 + n) * DAY; }
  for (let i = 0; i < 40; i++) {
    let x = k.m.ph === 'new' ? 'm' : C.dueWay(k, t, sod(t));
    // now and then a way that isn't due (extra practice), or one not started yet
    if (!x || r() < 0.25) x = C.WAYS[Math.floor(r() * 3)];
    if (k.m.ph === 'new') x = 'm';
    const g = r() < 0.18 ? 1 : r() < 0.15 ? 2 : r() < 0.9 ? 3 : 4, seed = Math.floor(r() * 1e6);
    k = C.answerWays(k, x, g, t, seed, M, ret);
    const s = C.summary(k, sod(t)), probe = t + Math.floor(r() * 3 * DAY);
    steps.push({ t, x, g, seed, after: C.packWays(k), summary: C.packCard(s), probe, dueWay: C.dueWay(k, probe, sod(probe)), recall: Math.round(C.recallOf(k, probe) * 1e6) / 1e6 });
    const next = Math.max(s.due, t + MIN);
    t = r() < 0.3 ? t + Math.floor(r() * 4 * DAY) + MIN : next + (r() < 0.3 ? Math.floor(r() * 2 * DAY) : 0);
  }
  sequences.push({ P, ret, steps });
}
// Records and the starting state they fold into once long.
const records = [];
for (let n = 0; n < 6; n++) {
  const r = rng(77 + n), M = C.model(C.defaults()); let k = C.NEWWAYS(), t = T0; const rec = {};
  for (let i = 0; i < 95; i++) {
    const x = k.m.ph === 'new' ? 'm' : C.WAYS[Math.floor(r() * 3)], g = r() < 0.2 ? 1 : 3, ts = Math.round(t / 1000);
    C.logAnswer(rec, [ts, { m: 'r', c: 'd', r: 't' }[x], g, 10], k, M);
    k = C.answerWays(k, x, g, ts * 1000, 0, M, 0.9);
    t = Math.max(C.summary(k, sod(ts * 1000)).due, ts * 1000 + MIN) + Math.floor(r() * DAY);
  }
  records.push({ L: rec.L, LB: rec.LB, replayed: C.packWays(C.replayWord(rec.L, rec.LB, M)), live: C.packWays(k) });
}
const others = new Map([['בית', 'house'], ['ספר', 'book'], ['שלום', 'peace']]);
const judge = [
  ['לחכות', ['לְחַכּוֹת', 'לחכות']], ['לחכת', ['לְחַכּוֹת']], ['לחשות', ['לְחַכּוֹת']], ['לכחות', ['לְחַכּוֹת']], ['בית', ['לְחַכּוֹת']],
  ['שלחן', ['שולחן']], ['שולחן', ['שֻׁלְחָן']], ['שֻׁלְחָן', ['שֻׁלְחָן']], ['גם', ['גַּם']], ['גן', ['גַּם']], ['ספרים', ['סֵפֶר']],
  ['  אִמָּא! ', ['אמא']], ['עכשו', ['עַכְשָׁיו']], ['מחשב', ['מַחְשֵׁב']], ['מחשבה', ['מַחְשֵׁב']], ['', ['מחשב']], ['מלך', ['מלכ']],
  ['יום הולדת', ['יוֹם הֻלֶּדֶת']], ['יוםהולדת', ['יוֹם הֻלֶּדֶת']], ['ספר', ['סַפָּר']], ['שלם', ['שָׁלוֹם']],
].map(([typed, sp]) => ({ typed, spellings: sp, out: C.judgeTyped(typed, sp, others) }));
const tiles = [[['ש', 'ל', 'ו', 'ם'], ['ש', 'ל', 'ו', 'ם']], [['ש', 'ו', 'ל', 'ם'], ['ש', 'ל', 'ו', 'ם']], [['ש', 'ל', 'ו', 'ן'], ['ש', 'ל', 'ו', 'ם']], [['ש', 'ש', 'ש', 'ם'], ['ש', 'ל', 'ו', 'ם']], [['ג', 'ן'], ['ג', 'ם']]]
  .map(([placed, target]) => ({ placed, target, out: C.judgeTiles(placed, target) }));
const nt = [];
for (let n = 0; n < 200; n++) {
  const r = rng(500 + n), i = { setting: [5, 10, 20][n % 3], introduced: Math.floor(r() * 12), due: Math.floor(r() * 150), answeredToday: Math.floor(r() * 120), capacity: r() < 0.2 ? null : 20 + Math.floor(r() * 200), young: { n: Math.floor(r() * 60), ok: 0 } };
  i.young.ok = Math.floor(i.young.n * (0.4 + r() * 0.6));
  nt.push({ in: i, out: C.newToday(i) });
}
const cap = [[0, 50, 0, 70, 30], [10, 20], [], [5, 5, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 90], [100, 200, 300, 400]].map((counts) => ({ counts, out: C.capacityOf(counts) }));
const out = { note: 'Made by web/test/make_cases.js from web/src/core.js. Cards: [phase 0 new 1 learning 2 review 3 relearning, S, D, due ms, last ms, reps, lapses, step?]; a way not started is left out.', defaults: C.defaults(), sequences, records, judge, tiles, newToday: nt, capacity: cap };
fs.writeFileSync(path.join(__dirname, 'cases.json'), JSON.stringify(out));
console.log('sequences', sequences.length, 'steps', sequences.reduce((a, s) => a + s.steps.length, 0), 'judge', judge.length, 'newToday', nt.length);
