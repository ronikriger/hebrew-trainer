// Tests for the learning engine (web/src/core.js). Run: node --test web/test
const test = require('node:test');
const assert = require('node:assert/strict');
const C = require('../src/core.js');
const { DAY, MIN } = C;
const M = C.model(C.defaults());
const T0 = Date.UTC(2026, 0, 5, 9); // a Monday, 09:00 UTC
const sod = (t) => t - (t % DAY);

// The single-card scheduler the app used before the ways were separate (copied from app.html at that version),
// plus one later change: a right answer in the steps after 8 hours or more away moves straight to review.
function oldReview(card, g, t, seed, ret) {
  const FW = C.defaults().w, DECAY = -0.5, FACTOR = 19 / 81, LSTEPS = [MIN, 10 * MIN, 60 * MIN, 240 * MIN], RSTEPS = [10 * MIN, 60 * MIN];
  const Rof = (t, s) => (s > 0 ? Math.pow(1 + FACTOR * Math.max(t, 0) / s, DECAY) : 0);
  const clampD = (d) => Math.min(Math.max(d, 1), 10);
  const S0 = (g) => Math.max(FW[g - 1], 0.1), D0 = (g) => clampD(FW[4] - FW[5] * (g - 3));
  const nextD = (d, g) => clampD(FW[7] * D0(3) + (1 - FW[7]) * (d - FW[6] * (g - 3)));
  const recallS = (d, s, r, g) => s * (1 + Math.exp(FW[8]) * (11 - d) * Math.pow(s, -FW[9]) * (Math.exp(FW[10] * (1 - r)) - 1) * (g === 2 ? FW[15] : 1) * (g === 4 ? FW[16] : 1));
  const forgetS = (d, s, r) => Math.min(Math.max(FW[11] * Math.pow(d, -FW[12]) * (Math.pow(s + 1, FW[13]) - 1) * Math.exp(FW[14] * (1 - r)), 0.1), s);
  const ivlDays = (s, seed) => { let d = s / FACTOR * (Math.pow(ret, 1 / DECAY) - 1); d = Math.min(Math.max(Math.round(d), 1), 1095); if (d >= 3) { const sp = Math.max(1, Math.round(d * 0.05)); d = Math.min(Math.max(d + (seed % (2 * sp + 1)) - sp, 2), 1095); } return d; };
  const c = { ...card };
  const grad = () => { c.ph = 'review'; c.st = 0; c.due = t + ivlDays(c.S, seed) * DAY; };
  const enter = (ph, st) => { const steps = ph === 'learning' ? LSTEPS : RSTEPS; if (st >= steps.length) grad(); else { c.ph = ph; c.st = st; c.due = t + steps[st]; } };
  const hard = (steps, st) => (st === 0 && steps.length > 1 ? (steps[0] + steps[1]) / 2 : steps[Math.min(st, steps.length - 1)]);
  if (c.ph === 'new') { c.S = S0(g); c.D = D0(g); if (g === 1) enter('learning', 0); else if (g === 2) { c.ph = 'learning'; c.st = 0; c.due = t + hard(LSTEPS, 0); } else if (g === 3) enter('learning', 1); else grad(); }
  else if (c.ph === 'learning' || c.ph === 'relearning') {
    const steps = c.ph === 'learning' ? LSTEPS : RSTEPS; c.D = nextD(c.D, g);
    if (g === 1) { if (c.ph === 'learning') c.S = Math.min(c.S, S0(1)); enter(c.ph, 0); } else if (g === 2) c.due = t + hard(steps, c.st); else if (g === 3) { if (c.last && t - c.last >= 480 * MIN) grad(); else enter(c.ph, c.st + 1); } else { if (c.ph === 'learning') c.S = Math.max(c.S, S0(4)); grad(); }
  } else {
    const r = Rof(c.last ? Math.max(0, (t - c.last) / DAY) : 0, Math.max(c.S, 0.1)), d0 = c.D;
    if (g === 1) { c.lapses++; c.S = forgetS(d0, Math.max(c.S, 0.1), r); c.D = nextD(d0, 1); enter('relearning', 0); }
    else { c.S = recallS(d0, Math.max(c.S, 0.1), r, g); c.D = nextD(d0, g); c.due = t + ivlDays(c.S, seed) * DAY; }
  }
  c.reps++; c.last = t; return c;
}
function rng(seed) { let s = seed >>> 0 || 1; return () => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s / 4294967296; }; }

test('the meaning way schedules exactly as the old single card did', () => {
  const r = rng(7);
  for (let run = 0; run < 200; run++) {
    let a = C.NEWCARD(), b = C.NEWCARD(), t = T0 + run * 3 * DAY;
    for (let i = 0; i < 25; i++) {
      const g = 1 + Math.floor(r() * 4), seed = Math.floor(r() * 1000), ret = [0.85, 0.9, 0.95][run % 3];
      a = oldReview(a, g, t, seed, ret);
      b = C.step(b, g, t, seed, 'm', M, ret);
      assert.deepEqual(b, a);
      t = Math.max(a.due, t + MIN) + Math.floor(r() * 3) * DAY;
    }
  }
});

test('another way of a known word is learned on its first right answer', () => {
  let c = C.step(C.NEWCARD(), 3, T0, 0, 'c', M, 0.9);
  assert.equal(c.ph, 'review'); assert.equal(c.S, M.S0('c', 3)); assert.ok(c.due >= T0 + DAY);
  c = C.step(C.NEWCARD(), 1, T0, 0, 'r', M, 0.9);
  assert.equal(c.ph, 'learning'); assert.equal(c.due, T0 + 10 * MIN);
  c = C.step(c, 3, T0 + 10 * MIN, 0, 'r', M, 0.9);
  assert.equal(c.ph, 'learning'); assert.equal(c.st, 1); assert.equal(c.due, T0 + 70 * MIN);
  c = C.step(c, 3, T0 + 70 * MIN, 0, 'r', M, 0.9);
  assert.equal(c.ph, 'review');
});

function learnedWord(t) {
  // met, through its steps, then two days later a first review
  let k = C.NEWWAYS();
  for (const dt of [0, MIN, 11 * MIN, 71 * MIN, 311 * MIN]) k = C.answerWays(k, 'm', 3, t + dt, 0, M, 0.9);
  assert.equal(k.m.ph, 'review');
  return k;
}

test('right in a sentence or producing it also reviews the meaning', () => {
  const k0 = learnedWord(T0), t = T0 + 3 * DAY;
  const k = C.answerWays(k0, 'r', 3, t, 0, M, 0.9);
  assert.equal(k.r.ph, 'review');
  assert.equal(k.m.last, t); assert.equal(k.m.reps, k0.m.reps, 'an implied review is not counted as a rep');
  assert.ok(k.m.S > k0.m.S);
  const k2 = C.answerWays(k0, 'c', 1, t, 0, M, 0.9);
  assert.deepEqual(k2.m, k0.m, 'a miss in another way leaves the meaning alone');
});

test('forgetting the meaning also weakens the other ways', () => {
  let k = learnedWord(T0);
  k = C.answerWays(k, 'c', 3, T0 + 3 * DAY, 0, M, 0.9);
  k = C.answerWays(k, 'r', 3, T0 + 5 * DAY, 0, M, 0.9);
  const before = C.copyWays(k), t = T0 + 9 * DAY;
  k = C.answerWays(k, 'm', 1, t, 0, M, 0.9);
  assert.equal(k.m.ph, 'relearning');
  for (const x of ['c', 'r']) {
    assert.equal(k[x].ph, 'review'); assert.ok(k[x].S < before[x].S); assert.equal(k[x].last, t);
    assert.ok(k[x].due >= t + DAY); assert.equal(k[x].lapses, before[x].lapses); assert.equal(k[x].reps, before[x].reps);
  }
});

test('once a word was answered today its other ways wait for tomorrow, steps excepted', () => {
  let k = learnedWord(T0);
  k = C.answerWays(k, 'c', 3, T0 + 3 * DAY, 0, M, 0.9);
  k = C.answerWays(k, 'r', 3, T0 + 3 * DAY + 2 * MIN, 0, M, 0.9);
  // make everything due again, then answer the meaning wrong
  const t = T0 + 40 * DAY;
  assert.ok(['m', 'c', 'r'].includes(C.dueWay(k, t, sod(t))));
  const kn = C.knewWays(C.NEWWAYS(), 30, T0);
  assert.equal(C.dueWay(kn, T0 + 31 * DAY, sod(T0 + 31 * DAY)), 'r', 'the hardest of equally weak ways goes first');
  assert.equal(C.dueWay(kn, T0 + 29 * DAY, sod(T0 + 29 * DAY)), '', 'not due yet');
  k = C.answerWays(k, 'm', 1, t, 0, M, 0.9);
  assert.equal(C.dueWay(k, t + 5 * MIN, sod(t)), '', 'nothing before the relearning step is due');
  assert.equal(C.dueWay(k, t + 11 * MIN, sod(t)), 'm', 'the relearning step');
  const s = C.summary(k, sod(t));
  assert.equal(s.ph, 'relearning'); assert.equal(s.due, k.m.due);
  k = C.answerWays(k, 'm', 3, t + 11 * MIN, 0, M, 0.9);
  k = C.answerWays(k, 'm', 3, t + 72 * MIN, 0, M, 0.9);
  assert.equal(k.m.ph, 'review');
  const s2 = C.summary(k, sod(t));
  assert.ok(s2.due >= sod(t) + DAY, 'nothing more today');
  assert.equal(C.dueWay(k, t + 5 * 60 * MIN, sod(t)), '');
});

test('the summary card stands for the word', () => {
  const k = C.NEWWAYS();
  assert.equal(C.summary(k, sod(T0)).ph, 'new');
  const k1 = C.answerWays(k, 'm', 3, T0, 0, M, 0.9);
  const s = C.summary(k1, sod(T0));
  assert.equal(s.ph, 'learning'); assert.equal(s.st, 1); assert.equal(s.due, T0 + 10 * MIN); assert.equal(s.S, k1.m.S);
  const k2 = learnedWord(T0); const k3 = C.answerWays(k2, 'c', 1, T0 + 3 * DAY, 0, M, 0.9);
  assert.equal(C.summary(k3, sod(T0 + 3 * DAY)).ph, 'learning', 'a way in its steps makes the word a learning word');
});

test('cards pack and unpack without loss', () => {
  let k = learnedWord(T0);
  k = C.answerWays(k, 'c', 1, T0 + 3 * DAY, 3, M, 0.95);
  const back = C.unpackWays(JSON.parse(JSON.stringify(C.packWays(k))));
  for (const x of C.WAYS) for (const f of ['ph', 'st', 'due', 'last', 'reps', 'lapses']) assert.equal(back[x][f], k[x][f]);
  for (const x of C.WAYS) assert.ok(Math.abs(back[x].S - k[x].S) < 1e-4 && Math.abs(back[x].D - k[x].D) < 1e-4);
  assert.deepEqual(C.unpackWays({}), C.NEWWAYS());
  assert.deepEqual(C.unpackWays({ m: 'junk', c: [9] }), C.NEWWAYS());
});

test('old saved words get sensible cards for each way', () => {
  const c = { ph: 'review', st: 0, S: 40, D: 3, due: T0 + 40 * DAY, last: T0, reps: 1, lapses: 0 };
  const known = C.waysFrom(c, new Set(), true);
  for (const x of C.WAYS) assert.equal(known[x].S, 40);
  const shown = C.waysFrom(c, new Set(['m', 'c']), false);
  assert.equal(shown.c.ph, 'review'); assert.equal(shown.r.ph, 'new');
  const learning = C.waysFrom({ ...c, ph: 'learning', st: 1 }, new Set(['c']), true);
  assert.equal(learning.c.ph, 'new');
});

test('the answer record replays to the same memory', () => {
  const r = rng(3);
  for (let run = 0; run < 50; run++) {
    let k = C.NEWWAYS(), t = T0 + run * DAY; const rec = {};
    for (let i = 0; i < 30; i++) {
      let x = 'm';
      if (k.m.ph === 'review') x = ['m', 'c', 'r'][Math.floor(r() * 3)];
      const g = r() < 0.15 ? 1 : r() < 0.2 ? 2 : r() < 0.9 ? 3 : 4, code = { m: 'r', c: 'd', r: 't' }[x];
      const ts = Math.round(t / 1000);
      C.logAnswer(rec, [ts, code, g, 40], k, M);
      k = C.answerWays(k, x, g, ts * 1000, 0, M, 0.9);
      t = ts * 1000 + (r() < 0.5 ? 10 * MIN : Math.floor(1 + r() * 9) * DAY);
    }
    const back = C.replayWord(rec.L, rec.LB, M);
    for (const x of C.WAYS) for (const f of ['ph', 'st', 'last', 'reps', 'lapses', 'due']) assert.equal(back[x][f], k[x][f], `${x}.${f}`);
    for (const x of C.WAYS) assert.ok(Math.abs(back[x].S - k[x].S) < 1e-9);
  }
});

test('a word with history starts its record from that state, and long records fold', () => {
  const k = C.knewWays(C.NEWWAYS(), 120, T0), rec = {};
  C.logAnswer(rec, [Math.round((T0 + 120 * DAY) / 1000), 't', 3, 50], k, M);
  assert.ok(rec.LB && rec.LB.k.m && rec.LB.k.r);
  let kk = C.NEWWAYS(); const rec2 = {}; let t = T0;
  for (let i = 0; i < C.LOGMAX + 5; i++) { const ts = Math.round(t / 1000); C.logAnswer(rec2, [ts, 'r', 3, 30], kk, M); kk = C.answerWays(kk, 'm', 3, ts * 1000, 0, M, 0.9); t = Math.max(kk.m.due, t + MIN); }
  assert.ok(rec2.L.length <= C.LOGMAX); assert.ok(rec2.LB);
  const back = C.replayWord(rec2.L, rec2.LB, M);
  assert.equal(back.m.reps, kk.m.reps); assert.ok(Math.abs(back.m.S - kk.m.S) / kk.m.S < 1e-3);
});

test('records from two devices merge into one', () => {
  const a = [[100, 'r', 3, 20], [200, 'p', 1, 30]], b = [[150, 't', 3, 50], [200, 'p', 1, 30], [300, 'w', 3, 0]];
  assert.deepEqual(C.mergeLogs(a, b), [[100, 'r', 3, 20], [150, 't', 3, 50], [200, 'p', 1, 30], [300, 'w', 3, 0]]);
  assert.deepEqual(C.mergeLogs([], b), b); assert.deepEqual(C.mergeLogs(a, null), a);
  assert.deepEqual(C.cleanLog([[1, 'r', 3], ['x'], [2, 'toolong', 3], [3.4, 'p', 2, 7.6]]), [[1, 'r', 3, 0], [3, 'p', 2, 8]]);
  assert.equal(C.mergeBase({ t: 5, k: {} }, { t: 3, k: {} }).t, 3, 'the earlier starting state');
  assert.equal(C.mergeBase({ t: 5, k: {} }, C.resetBase(9)).t, 9, 'a start-over wins');
  assert.equal(C.mergeBase(C.resetBase(4), C.resetBase(9)).t, 9, 'the latest start-over');
  assert.deepEqual(C.cleanBase(C.resetBase(4)), { t: 4, k: {}, r: 1 });
  const back = C.replayWord([[1, 'r', 3, 0], [2, 'r', 3, 0], [10, 'r', 3, 0]], C.resetBase(5), M);
  assert.equal(back.m.reps, 1, 'answers before a start-over are left out');
  const big = { L: Array.from({ length: 120 }, (_, i) => [1000 + i * 700, 'r', 3, 10]) };
  C.capLog(big, M); assert.equal(big.L.length, C.LOGKEEP); assert.ok(big.LB);
});

test('typed answers: spelling variants are right, one slip is shaky, another word is a mix-up', () => {
  const sp = ['שֻׁלְחָן', 'שולחן'];
  const others = new Map([[C.normHe('שלח'), 't2'], [C.normHe('לחם'), 't9']]);
  const j = (s, spl = sp) => C.judgeTyped(s, spl, others);
  assert.deepEqual(j('שולחן'), { ok: true });
  assert.deepEqual(j(' שֻׁלְחָן '), { ok: true });
  assert.deepEqual(j('שולחנ'), { ok: true }, 'final letters fold');
  assert.equal(j('שלחן').ok, true);
  assert.equal(j('שלחן', ['שולחן']).variant, C.normHe('שולחן'), 'without the vowel letter');
  assert.equal(j('שולחן', ['שֻׁלְחָן']).variant, C.normHe('שלחן'), 'with the vowel letter');
  assert.equal(j('שולחאן').slip, true);
  assert.equal(j('שולחם').slip, true, 'one wrong letter');
  assert.equal(j('שלוחן').ok, true, 'vowel letter in another place');
  assert.equal(j('שוחלן').slip, true, 'two letters swapped');
  assert.deepEqual(j('שלח'), { ok: false, other: 't2' });
  assert.deepEqual(j('כיסא'), { ok: false });
  assert.deepEqual(j(''), { ok: false });
  assert.equal(j('גם', ['גַּם']).ok, true);
  assert.equal(j('גן', ['גַּם']).ok, false, 'no slips in two-letter words');
  assert.equal(j('מדברת', ['מְדַבֶּרֶת']).ok, true);
  assert.equal(j('ומדברת', ['מְדַבֶּרֶת']).slip, true);
  assert.equal(C.plene('כיסא', 'כסא'), true); assert.equal(C.plene('יכול', 'כול'), false, 'never the first letter');
  assert.deepEqual(C.judgeTiles(['ב', 'י', 'ת'], ['ב', 'י', 'ת']), { ok: true });
  assert.deepEqual(C.judgeTiles(['ב', 'ת', 'י'], ['ב', 'י', 'ת']), { ok: true, slip: true });
  assert.deepEqual(C.judgeTiles(['ב', 'ת'], ['ב', 'י', 'ת']), { ok: false });
  assert.deepEqual(C.judgeTiles(['ת', 'י'], ['א', 'י']), { ok: false });
});

test('new words per day follow your workload', () => {
  const base = { setting: 10, introduced: 0, due: 0, answeredToday: 0, capacity: 60, young: { n: 30, ok: 28 } };
  assert.deepEqual(C.newToday(base), { n: 10, why: '' });
  assert.deepEqual(C.newToday({ ...base, introduced: 10 }), { n: 0, why: 'done' });
  assert.deepEqual(C.newToday({ ...base, setting: 0 }), { n: 0, why: 'off' });
  assert.deepEqual(C.newToday({ ...base, due: 30 }), { n: 6, why: 'backlog' });
  assert.deepEqual(C.newToday({ ...base, due: 80 }), { n: 0, why: 'backlog' });
  assert.deepEqual(C.newToday({ ...base, due: 5, answeredToday: 50 }), { n: 1, why: 'backlog' });
  assert.deepEqual(C.newToday({ ...base, young: { n: 30, ok: 21 } }), { n: 5, why: 'accuracy' });
  assert.deepEqual(C.newToday({ ...base, young: { n: 30, ok: 15 } }), { n: 0, why: 'accuracy' });
  assert.deepEqual(C.newToday({ ...base, young: { n: 10, ok: 0 } }), { n: 10, why: '' }, 'too few answers to judge');
  assert.deepEqual(C.newToday({ ...base, capacity: null, due: 20 }), { n: 8, why: 'backlog' }, 'without history: 60 a day');
  assert.equal(C.capacityOf([0, 50, 0, 70, 30]), 50);
  assert.equal(C.capacityOf([10, 20]), null);
});

// A simulated learner whose memory works differently from the default model: it forgets new words faster but
// strengthens more with each review. Practice follows the app's schedule with the default model.
function simulate(nWords, Ptrue, seed, days = 150) {
  const r = rng(seed), Mt = C.model(Ptrue), words = [];
  for (let i = 0; i < nWords; i++) {
    let kS = C.NEWWAYS(), kT = C.NEWWAYS(); const rec = { id: 'w' + i }; let t = T0 + Math.floor(r() * 30) * DAY + 9 * 3600e3;
    const end = T0 + days * DAY;
    while (t < end) {
      let x = C.dueWay(kS, t, sod(t));
      if (kS.m.ph === 'new') x = 'm';
      if (!x) { t = Math.max(C.summary(kS, sod(t)).due, t + MIN); continue; }
      if (kS.m.ph === 'review') for (const y of ['c', 'r']) if (kS[y].ph === 'new') { x = y; break; }
      const c = kT[x], R = c.ph === 'new' ? 0.6 : c.ph === 'review' ? C.recallNow(c, t) : 0.9;
      const ok = r() < R, g = !ok ? 1 : r() < 0.1 ? 2 : r() < 0.93 ? 3 : 4, ts = Math.round(t / 1000);
      C.logAnswer(rec, [ts, { m: 'r', c: 'd', r: 't' }[x], g, 30], kS, M);
      kS = C.answerWays(kS, x, g, ts * 1000, 0, M, 0.9);
      kT = C.answerWays(kT, x, g, ts * 1000, 0, Mt, 0.9);
      const due = C.summary(kS, sod(ts * 1000)).due;
      t = Math.max(due, ts * 1000 + MIN) + (r() < 0.3 ? Math.floor(r() * 3) * DAY : 0);
    }
    words.push(rec);
  }
  return words;
}

test('fitting to your answers finds a model that predicts them better', { timeout: 300000 }, () => {
  const Ptrue = C.defaults();
  Ptrue.w[0] = 0.2; Ptrue.w[1] = 0.6; Ptrue.w[2] = 1.5; Ptrue.w[3] = 6; Ptrue.w[8] = 1.9; Ptrue.w[11] = 1.2;
  Ptrue.s0.c = [0.3, 0.8, 1.6, 5]; Ptrue.s0.r = [0.2, 0.5, 1.0, 3];
  const words = simulate(400, Ptrue, 11);
  const n = C.countReviews(words);
  assert.ok(n > 1000, 'enough reviews: ' + n);
  const res = C.fit(words, null, { iters: 60 });
  assert.equal(res.ok, true, JSON.stringify(res));
  assert.ok(res.testAfter < res.testBefore * 0.995, `held-out loss ${res.testBefore} -> ${res.testAfter}`);
  // on fresh answers from the same learner, the fitted model is better calibrated than the defaults
  const fresh = simulate(200, Ptrue, 99);
  const cd = C.calibration(C.defaults(), fresh, 0), cf = C.calibration(res.P, fresh, 0);
  const gapD = Math.abs(cd.predicted - cd.actual), gapF = Math.abs(cf.predicted - cf.actual);
  assert.ok(gapF < gapD, `calibration gap ${gapD.toFixed(3)} -> ${gapF.toFixed(3)}`);
  assert.ok(C.lossOf(res.P, fresh).loss < C.lossOf(C.defaults(), fresh).loss);
  console.log(`  ${n} reviews; held-out loss ${res.testBefore.toFixed(4)} -> ${res.testAfter.toFixed(4)}; fresh learner: predicted ${(cd.predicted * 100).toFixed(1)}% vs actual ${(cd.actual * 100).toFixed(1)}% with defaults, ${(cf.predicted * 100).toFixed(1)}% vs ${(cf.actual * 100).toFixed(1)}% fitted`);
});

test('fitting leaves the model alone when your memory matches it', { timeout: 300000 }, () => {
  const words = simulate(300, C.defaults(), 5);
  const res = C.fit(words, null, { iters: 40 });
  if (res.ok) {
    // allowed only if it is genuinely no worse on fresh answers
    const fresh = simulate(150, C.defaults(), 77);
    assert.ok(C.lossOf(res.P, fresh).loss <= C.lossOf(C.defaults(), fresh).loss * 1.01);
  } else assert.equal(res.why, 'no-gain');
  assert.equal(C.fit(words.slice(0, 5), null).why, 'few');
});
