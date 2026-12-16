/* The learning engine's pure parts, with no page code: the memory model (FSRS-4.5, kept separately for each
   way of knowing a word), the record of your answers, fitting the model to your own memory, judging typed
   answers, and today's number of new words. The app, its background fitting worker and the tests all load
   this same file. The iPhone app (HebrewCore) and the Rust engine implement the same rules and are tested
   on the same cases (web/test/cases.json). */
const CORE = (() => {
  const MIN = 6e4, DAY = 864e5;
  const DEFAULT_W = [0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, 0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755];
  const DECAY = -0.5, FACTOR = 19 / 81;
  // Learning steps. A word you meet comes back after 1 min, 10 min, 1 h and 4 h (its meaning). A way you're asked
  // for the first time once you know the meaning (in a sentence, producing it) needs fewer: 10 min, then 1 h.
  const OVERNIGHT = 480 * MIN;
  const LSTEPS = [MIN, 10 * MIN, 60 * MIN, 240 * MIN], WSTEPS = [10 * MIN, 60 * MIN], RSTEPS = [10 * MIN, 60 * MIN];
  // The three ways of knowing a word: m its meaning, c in a sentence (context), r producing it yourself.
  const WAYS = ['m', 'c', 'r'];
  // The way each question shows. r pick the meaning, f true or false, l listening, p pick the Hebrew, w the lock-screen
  // widget (knew it or not), c fill the gap, d read it in a sentence, b build it, t type it, s say it.
  // Recorded but not a test of memory: x your own sentence, u used in real life, k "I already knew it".
  const SIDE = { r: 'm', f: 'm', l: 'm', p: 'm', w: 'm', c: 'c', d: 'c', b: 'r', t: 'r', s: 'r' };
  const PH = ['new', 'learning', 'review', 'relearning'];
  const NEWCARD = () => ({ ph: 'new', st: 0, S: 0, D: 0, due: 0, last: 0, reps: 0, lapses: 0 });
  const NEWWAYS = () => ({ m: NEWCARD(), c: NEWCARD(), r: NEWCARD() });
  const inSteps = (c) => c.ph === 'learning' || c.ph === 'relearning';
  const copyWays = (k) => ({ m: { ...k.m }, c: { ...k.c }, r: { ...k.r } });

  // ---------- the memory model, for any set of weights ----------
  // P = { w: the 17 FSRS-4.5 weights, s0: { c: [4], r: [4] } }. s0 is how strong a way starts after its first answer
  // (Again, Hard, Good, Easy); the meaning uses w[0..3]. The defaults are the published FSRS-4.5 weights.
  const defaults = () => ({ w: DEFAULT_W.slice(), s0: { c: DEFAULT_W.slice(0, 4), r: DEFAULT_W.slice(0, 4) } });
  const Rof = (t, s) => (s > 0 ? Math.pow(1 + (FACTOR * Math.max(t, 0)) / s, DECAY) : 0);
  const clampD = (d) => Math.min(Math.max(d, 1), 10);
  const validP = (P) => !!(P && Array.isArray(P.w) && P.w.length === 17 && P.s0 && Array.isArray(P.s0.c) && P.s0.c.length === 4 && Array.isArray(P.s0.r) && P.s0.r.length === 4 && P.w.concat(P.s0.c, P.s0.r).every((v) => typeof v === 'number' && isFinite(v)));
  function model(P) {
    P = validP(P) ? P : defaults();
    const w = P.w, s0 = { m: w.slice(0, 4), c: P.s0.c, r: P.s0.r };
    const D0 = (g) => clampD(w[4] - w[5] * (g - 3));
    return {
      P,
      S0: (x, g) => Math.max(s0[x][g - 1], 0.1),
      D0,
      nextD: (d, g) => clampD(w[7] * D0(3) + (1 - w[7]) * (d - w[6] * (g - 3))),
      recallS: (d, s, r, g) => s * (1 + Math.exp(w[8]) * (11 - d) * Math.pow(s, -w[9]) * (Math.exp(w[10] * (1 - r)) - 1) * (g === 2 ? w[15] : 1) * (g === 4 ? w[16] : 1)),
      forgetS: (d, s, r) => Math.min(Math.max(w[11] * Math.pow(d, -w[12]) * (Math.pow(s + 1, w[13]) - 1) * Math.exp(w[14] * (1 - r)), 0.1), s),
    };
  }
  // Days until recall is expected to fall to `ret`, spread a little so words learned together don't stay together.
  function ivlDays(s, ret, seed) {
    let d = (s / FACTOR) * (Math.pow(ret, 1 / DECAY) - 1);
    d = Math.min(Math.max(Math.round(d), 1), 1095);
    if (d >= 3) { const sp = Math.max(1, Math.round(d * 0.05)); d = Math.min(Math.max(d + (seed % (2 * sp + 1)) - sp, 2), 1095); }
    return d;
  }
  const recallNow = (c, t) => (c.ph === 'new' || !c.last ? 0 : Rof(Math.max(0, (t - c.last) / DAY), Math.max(c.S, 0.1)));
  // One answer in one way, changing the card c. g: 1 Again (wrong), 2 Hard (right but slow, with a hint, or a typo),
  // 3 Good, 4 Easy. For the meaning this is exactly FSRS-4.5 with learning steps, as before the ways were separate.
  function stepIn(c, g, t, seed, x, M, ret) {
    const LS = x === 'm' ? LSTEPS : WSTEPS;
    const grad = () => { c.ph = 'review'; c.st = 0; c.due = t + ivlDays(c.S, ret, seed) * DAY; };
    const enter = (ph, st) => { const steps = ph === 'learning' ? LS : RSTEPS; if (st >= steps.length) grad(); else { c.ph = ph; c.st = st; c.due = t + steps[st]; } };
    const hard = (steps, st) => (st === 0 && steps.length > 1 ? (steps[0] + steps[1]) / 2 : steps[Math.min(st, steps.length - 1)]);
    if (c.ph === 'new') {
      c.S = M.S0(x, g); c.D = M.D0(g);
      if (g === 1) enter('learning', 0);
      else if (g === 2) { c.ph = 'learning'; c.st = 0; c.due = t + hard(LS, 0); }
      // A meaning you just met still needs its first-day steps; another way of a word you know is learned when it's right.
      else if (g === 3 && x === 'm') enter('learning', 1);
      else grad();
    } else if (inSteps(c)) {
      const steps = c.ph === 'learning' ? LS : RSTEPS; c.D = M.nextD(c.D, g);
      if (g === 1) { if (c.ph === 'learning') c.S = Math.min(c.S, M.S0(x, 1)); enter(c.ph, 0); }
      else if (g === 2) c.due = t + hard(steps, c.st);
      // Right after a night away (8 hours or more): it has already lasted longer than the steps were testing for.
      else if (g === 3) { if (c.last && t - c.last >= OVERNIGHT) grad(); else enter(c.ph, c.st + 1); }
      else { if (c.ph === 'learning') c.S = Math.max(c.S, M.S0(x, 4)); grad(); }
    } else {
      const r = Rof(c.last ? Math.max(0, (t - c.last) / DAY) : 0, Math.max(c.S, 0.1)), d0 = c.D;
      if (g === 1) { c.lapses++; c.S = M.forgetS(d0, Math.max(c.S, 0.1), r); c.D = M.nextD(d0, 1); enter('relearning', 0); }
      else { c.S = M.recallS(d0, Math.max(c.S, 0.1), r, g); c.D = M.nextD(d0, g); c.due = t + ivlDays(c.S, ret, seed) * DAY; }
    }
    c.reps++; c.last = t; return c;
  }
  const step = (card, g, t, seed, x, M, ret) => stepIn({ ...card }, g, t, seed, x, M, ret);
  // An answer in one way also says something about the others:
  // - right in a sentence or producing it: you knew its meaning too (a Good review of the meaning);
  // - the meaning forgotten: you couldn't have read it in a sentence or produced it either. Those ways lose
  //   strength and come back from tomorrow.
  function answerIn(k, x, g, t, seed, M, ret) {
    const wasReview = k[x].ph === 'review';
    stepIn(k[x], g, t, seed, x, M, ret);
    if (x !== 'm' && g >= 2 && k.m.ph === 'review') { const reps = k.m.reps; stepIn(k.m, 3, t, seed + 1, 'm', M, ret); k.m.reps = reps; }
    if (x === 'm' && g === 1 && wasReview) {
      for (const y of ['c', 'r']) {
        const c = k[y]; if (c.ph !== 'review') continue;
        const S = Math.max(c.S, 0.1), r = Rof(c.last ? Math.max(0, (t - c.last) / DAY) : 0, S);
        c.S = M.forgetS(c.D, S, r); c.D = M.nextD(c.D, 1); c.last = t; c.due = t + ivlDays(c.S, ret, seed + 2) * DAY;
      }
    }
    return k;
  }
  const answerWays = (k, x, g, t, seed, M, ret) => answerIn(copyWays(k), x, g, t, seed, M, ret);
  // "I already knew it": every way gets the same long first gap (`days`, chosen by the app).
  const knewCard = (days, t, D, reps) => ({ ph: 'review', st: 0, S: days, D: D || 3, due: t + days * DAY, last: t, reps: (reps || 0) + 1, lapses: 0 });
  const knewWays = (k, days, t) => ({ m: knewCard(days, t, k.m.D, k.m.reps), c: knewCard(days, t, k.c.D, k.c.reps), r: knewCard(days, t, k.r.D, k.r.reps) });
  // Cards for a word saved before the ways were separate: the meaning keeps the word's card. The other two take it as
  // well when the word is past its learning steps and you had shown that way, or said you knew the word.
  function waysFrom(c, shown, knew) {
    const k = NEWWAYS(); k.m = { ...c };
    if (c.ph === 'review') for (const x of ['c', 'r']) if (knew || (shown && shown.has(x))) k[x] = { ...c };
    return k;
  }
  const answeredToday = (k, sod) => k.m.last >= sod || k.c.last >= sod || k.r.last >= sod;
  // A word's single card, for everything that looks at the word as a whole (and for older versions of the app): its
  // meaning's strength and steps, and when the next way is due. Once any way was answered today, the others wait for
  // tomorrow (learning steps excepted): right after seeing the answer, a test of another way says little.
  function summary(k, sod) {
    const started = WAYS.filter((x) => k[x].ph !== 'new');
    if (!started.length) return NEWCARD();
    const m = k.m, c = { ph: 'review', st: 0, S: m.S, D: m.D, due: Infinity, last: 0, reps: 0, lapses: 0 };
    const today = answeredToday(k, sod);
    for (const x of started) {
      const y = k[x]; c.last = Math.max(c.last, y.last); c.reps += y.reps; c.lapses += y.lapses;
      let due = y.due;
      if (!inSteps(y) && today && due < sod + DAY) due = sod + DAY;
      c.due = Math.min(c.due, due);
    }
    if (inSteps(m)) { c.ph = m.ph; c.st = m.st; }
    else if (m.ph === 'new' || started.some((x) => inSteps(k[x]))) c.ph = 'learning';
    return c;
  }
  // The way that's due now, or '' when none is: learning steps first; nothing else on a day the word was already
  // answered; otherwise the due way you're most likely to have forgotten. Ties go to the harder way (producing it,
  // then in a sentence), since getting that right also shows the easier one.
  function dueWay(k, t, sod) {
    if (k.m.ph === 'new') return '';
    let best = '', bv = Infinity;
    for (const x of WAYS) { const c = k[x]; if (inSteps(c) && c.due <= t && c.due < bv) { best = x; bv = c.due; } }
    if (best || answeredToday(k, sod)) return best;
    for (const x of ['r', 'c', 'm']) {
      const c = k[x]; if (c.ph !== 'review' || c.due > t) continue;
      const r = recallNow(c, t);
      if (r < bv - 1e-9) { bv = r; best = x; }
    }
    return best;
  }
  // The started way with the lowest recall now (for extra practice).
  function weakestWay(k, t) {
    let best = 'm', lo = Infinity;
    for (const x of ['r', 'c', 'm']) { const c = k[x]; if (c.ph === 'new') continue; const r = recallNow(c, t); if (r < lo - 1e-9) { lo = r; best = x; } }
    return best;
  }
  const recallOf = (k, t) => { let lo = 1, any = false; for (const x of WAYS) { const c = k[x]; if (c.ph === 'new') continue; any = true; lo = Math.min(lo, recallNow(c, t)); } return any ? lo : 0; };

  // ---------- saving cards compactly ----------
  // A card as [phase, S, D, due, last, reps, lapses, step]; a way not started is left out.
  const r4 = (v) => Math.round(v * 1e4) / 1e4;
  const packCard = (c) => { const a = [PH.indexOf(c.ph), r4(c.S), r4(c.D), c.due, c.last, c.reps, c.lapses]; if (c.st) a.push(c.st); return a; };
  const num = (v, d) => (typeof v === 'number' && isFinite(v) ? v : d);
  function unpackCard(a) {
    const c = NEWCARD(); if (!Array.isArray(a)) return c;
    c.ph = PH[a[0]] || 'new'; if (c.ph === 'new') return NEWCARD();
    c.S = Math.max(0, num(a[1], 0)); c.D = num(a[2], 0); c.due = num(a[3], 0); c.last = num(a[4], 0);
    c.reps = Math.max(0, num(a[5], 0)); c.lapses = Math.max(0, num(a[6], 0)); c.st = Math.max(0, num(a[7], 0));
    return c;
  }
  const packWays = (k) => { const o = {}; for (const x of WAYS) if (k[x].ph !== 'new') o[x] = packCard(k[x]); return o; };
  const unpackWays = (o) => { const k = NEWWAYS(); if (o && typeof o === 'object') for (const x of WAYS) if (o[x]) k[x] = unpackCard(o[x]); return k; };

  // ---------- the record of your answers ----------
  // Each word keeps its answers as [time in seconds, question code, grade, extra]. Extra is the response time in tenths
  // of a second, or for "I knew it" (k) the first gap in days. When a word already had history before its answers were
  // recorded, or old answers were folded away to keep the record short, LB = { t, k } is the state it starts from.
  const LOGMAX = 80, LOGKEEP = 60;
  function replayWord(L, LB, M, cb, ret) {
    const k = LB && LB.k ? unpackWays(LB.k) : NEWWAYS(), from = LB && typeof LB.t === 'number' ? LB.t : -Infinity;
    for (let i = 0; i < L.length; i++) {
      const e = L[i]; if (e[0] < from) continue;
      const t = e[0] * 1000, code = e[1], g = e[2];
      if (code === 'k') { const d = e[3] > 0 ? e[3] : 180; for (const x of WAYS) k[x] = knewCard(d, t, k[x].D, k[x].reps); continue; }
      const x = SIDE[code]; if (!x || !(g >= 1 && g <= 4)) continue;
      const c = k[x];
      if (cb && c.ph === 'review' && c.last) { const el = (t - c.last) / DAY; if (el >= 0.5) cb(Rof(el, Math.max(c.S, 0.1)), g > 1 ? 1 : 0, x, el, t); }
      answerIn(k, x, g, t, 0, M, ret || 0.9);
    }
    return k;
  }
  // Adds an answer to a word's record. k0: the word's cards before the answer (kept as LB when the record starts now and
  // the word already had history). Long records keep their last LOGKEEP answers; the earlier ones fold into LB.
  function logAnswer(rec, entry, k0, M) {
    if (!rec.L) rec.L = [];
    if (!rec.L.length && !rec.LB && k0 && WAYS.some((x) => k0[x].ph !== 'new')) rec.LB = { t: entry[0], k: packWays(k0) };
    rec.L.push(entry);
    return capLog(rec, M);
  }
  function capLog(rec, M) {
    if (rec.L && rec.L.length > LOGMAX) {
      const L = rec.L, cut = L.length - LOGKEEP, k = replayWord(L.slice(0, cut), rec.LB, M);
      rec.LB = { t: L[cut][0], k: packWays(k) }; rec.L = L.slice(cut);
    }
    return rec;
  }
  // Starting over clears a word's record: a starting state marked r (reset) at that moment.
  const resetBase = (tSec) => ({ t: tSec, k: {}, r: 1 });
  // Two copies of a word's record (from two devices): every answer once, in time order.
  function mergeLogs(a, b) {
    if (!a || !a.length) return b ? b.slice() : [];
    if (!b || !b.length) return a.slice();
    const seen = new Set(), out = [];
    for (const e of a.concat(b)) { const key = e[0] + e[1] + e[2]; if (seen.has(key)) continue; seen.add(key); out.push(e); }
    return out.sort((x, y) => x[0] - y[0]);
  }
  // Of two starting states, the earlier one (it covers more of the record), unless the word was started over:
  // then the latest start-over.
  const mergeBase = (a, b) => (!a ? b || null : !b ? a : a.r || b.r ? (a.r && b.r ? (a.t >= b.t ? a : b) : a.r ? a : b) : a.t <= b.t ? a : b);
  const cleanLog = (L) => (Array.isArray(L) ? L.slice(-500).filter((e) => Array.isArray(e) && typeof e[0] === 'number' && isFinite(e[0]) && typeof e[1] === 'string' && e[1].length === 1 && typeof e[2] === 'number').map((e) => [Math.round(e[0]), e[1], e[2] | 0, typeof e[3] === 'number' && isFinite(e[3]) ? Math.round(e[3]) : 0]) : []);
  const cleanBase = (b) => (b && typeof b === 'object' && typeof b.t === 'number' && isFinite(b.t) && b.k && typeof b.k === 'object' ? Object.assign({ t: Math.round(b.t), k: packWays(unpackWays(b.k)) }, b.r ? { r: 1 } : {}) : null);

  // ---------- fitting the model to your own answers ----------
  // Each weight stays in the range the FSRS optimizer allows, and has a rough scale for the steps.
  const WB = [[0.01, 100], [0.01, 100], [0.01, 100], [0.01, 100], [1, 10], [0.001, 4], [0.001, 4], [0.001, 0.75], [0, 4.5], [0, 0.8], [0.001, 3.5], [0.001, 5], [0.001, 0.25], [0.001, 0.9], [0, 4], [0, 1], [1, 6]];
  const WS = [0.5, 1, 2, 5, 1, 0.5, 0.5, 0.05, 0.5, 0.05, 0.3, 0.5, 0.03, 0.1, 0.5, 0.1, 0.5];
  const toVec = (P) => P.w.concat(P.s0.c, P.s0.r);
  const fromVec = (v) => ({ w: v.slice(0, 17), s0: { c: v.slice(17, 21), r: v.slice(21, 25) } });
  const BOUNDS = WB.concat(WB.slice(0, 4), WB.slice(0, 4)), SCALE = WS.concat(WS.slice(0, 4), WS.slice(0, 4));
  function tidy(v) {
    for (let i = 0; i < v.length; i++) v[i] = Math.min(Math.max(v[i], BOUNDS[i][0]), BOUNDS[i][1]);
    // a better first answer never gives a weaker start
    for (const o of [0, 17, 21]) for (let i = 1; i < 4; i++) if (v[o + i] < v[o + i - 1]) v[o + i] = v[o + i - 1];
    return v;
  }
  const hashOf = (s) => { let h = 2166136261; for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); } return h >>> 0; };
  // How well a model predicts these answers: mean log-loss over every answer given half a day or more after the way's
  // last answer, while it was in long-term review (the answers a schedule is about).
  function lossOf(P, words) {
    const M = model(P); let sum = 0, n = 0, miss = 0;
    const cb = (R, y) => { const p = Math.min(Math.max(R, 1e-4), 1 - 1e-4); sum -= y ? Math.log(p) : Math.log(1 - p); n++; if (!y) miss++; };
    for (const wd of words) replayWord(wd.L, wd.LB, M, cb);
    return { loss: n ? sum / n : 0, n, miss };
  }
  const countReviews = (words) => lossOf(defaults(), words).n;
  // Fits the 25 weights by gradient descent (Adam on finite differences), pulled toward the defaults so a few hundred
  // answers can't send them anywhere strange. The new weights are used only if they predict answers they didn't learn
  // from better than the weights in use now.
  function fit(words, start, opts = {}) {
    start = validP(start) ? start : defaults();
    const iters = opts.iters || 80, minReviews = opts.minReviews || 150, maxWords = opts.maxWords || 1500;
    words = words.filter((wd) => wd.L && wd.L.length >= 2);
    if (words.length > maxWords) words = words.slice().sort((a, b) => hashOf(a.id + 's') - hashOf(b.id + 's')).slice(0, maxWords);
    // It also needs misses: answers that were all right say how long you remember at least, not when you forget.
    const { n: nAll, miss } = lossOf(defaults(), words);
    if (nAll < minReviews || miss < (opts.minMisses || 20)) return { ok: false, why: 'few', n: nAll, miss };
    const v0 = tidy(toVec(start)), prior = toVec(defaults());
    const objective = (v, set, N) => {
      const { loss } = lossOf(fromVec(v), set);
      let pen = 0; for (let i = 0; i < v.length; i++) { const z = (v[i] - prior[i]) / SCALE[i]; pen += z * z; }
      return loss + (opts.prior || 4) / Math.max(N, 1) * pen;
    };
    const FOLDS = 3, fi = Math.max(10, Math.round(iters / 2)), ff = Math.max(10, Math.round(iters / 3));
    let done = 0; const total = FOLDS * fi + ff;
    const run = (set, v, its) => {
      const N = lossOf(fromVec(v), set).n; if (!N) return v;
      v = v.slice(); const m = new Array(v.length).fill(0), s = new Array(v.length).fill(0), lr = opts.lr || 0.08, b1 = 0.9, b2 = 0.999;
      for (let it = 1; it <= its; it++) {
        const g = new Array(v.length);
        for (let i = 0; i < v.length; i++) {
          const h = 1e-3 * SCALE[i], up = v.slice(), dn = v.slice(); up[i] += h; dn[i] -= h;
          g[i] = ((objective(tidy(up), set, N) - objective(tidy(dn), set, N)) / (2 * h)) * SCALE[i];
        }
        for (let i = 0; i < v.length; i++) {
          m[i] = b1 * m[i] + (1 - b1) * g[i]; s[i] = b2 * s[i] + (1 - b2) * g[i] * g[i];
          const mh = m[i] / (1 - Math.pow(b1, it)), sh = s[i] / (1 - Math.pow(b2, it));
          v[i] -= lr * SCALE[i] * mh / (Math.sqrt(sh) + 1e-8);
        }
        tidy(v);
        if (opts.onIter) opts.onIter(++done, total);
      }
      return v;
    };
    // Three rounds: each learns from two thirds of your words and is tested on the other third, so every answer is
    // predicted once by weights that never saw it. One split alone is too noisy with a few thousand answers.
    let nB = 0, sB = 0, sA = 0; const avg = new Array(v0.length).fill(0);
    for (let f = 0; f < FOLDS; f++) {
      const train = [], test = [];
      for (const wd of words) (hashOf(wd.id || '') % FOLDS === f ? test : train).push(wd);
      const vt = run(train, v0, fi), b = lossOf(fromVec(v0), test), a = lossOf(fromVec(vt), test);
      nB += b.n; sB += b.loss * b.n; sA += a.loss * a.n;
      for (let i = 0; i < avg.length; i++) avg[i] += vt[i] / FOLDS;
    }
    const before = nB ? sB / nB : 0, after = nB ? sA / nB : 0;
    if (!(nB >= 20 && after < before * 0.995)) return { ok: false, why: 'no-gain', n: nAll, before, after, testN: nB };
    const vf = run(words, tidy(avg), ff);
    const all0 = lossOf(fromVec(v0), words), allF = lossOf(fromVec(vf), words);
    return { ok: true, P: fromVec(vf.map((x) => Math.round(x * 1e4) / 1e4)), n: nAll, before: all0.loss, after: allF.loss, testBefore: before, testAfter: after, testN: nB };
  }
  // How often you remembered, against how often the model expected you to, over answers since `since` (ms).
  function calibration(P, words, since) {
    const M = model(P); let n = 0, pred = 0, got = 0;
    for (const wd of words) replayWord(wd.L, wd.LB, M, (R, y, x, el, t) => { if (t >= since) { n++; pred += R; got += y; } });
    return { n, predicted: n ? pred / n : 0, actual: n ? got / n : 0 };
  }

  // ---------- judging typed Hebrew ----------
  const NIQ = /[֑-ׇ]/g;
  const FIN = { 'ך': 'כ', 'ם': 'מ', 'ן': 'נ', 'ף': 'פ', 'ץ': 'צ' };
  const normHe = (s) => String(s || '').normalize('NFD').replace(NIQ, '').replace(/[ךםןףץ]/g, (c) => FIN[c]).replace(/[\s\-־'"׳״.,!?;:()]/g, '');
  // Equal when they differ only in ו or י written as vowels (full and defective spelling), never as the first letter.
  function plene(a, b) {
    if (a === b) return true;
    if (!a || !b || a[0] !== b[0]) return false;
    const n = a.length, m = b.length; let prev = new Array(m + 1).fill(false);
    for (let i = 0; i <= n; i++) {
      const row = new Array(m + 1).fill(false);
      for (let j = 0; j <= m; j++) {
        if (i === 0 && j === 0) { row[0] = true; continue; }
        let ok = false;
        if (i > 0 && j > 0 && prev[j - 1] && a[i - 1] === b[j - 1]) ok = true;
        if (!ok && i > 1 && (a[i - 1] === 'ו' || a[i - 1] === 'י') && prev[j]) ok = true;
        if (!ok && j > 1 && (b[j - 1] === 'ו' || b[j - 1] === 'י') && row[j - 1]) ok = true;
        row[j] = ok;
      }
      prev = row;
    }
    return prev[m];
  }
  // Edits between two spellings; two neighbouring letters swapped count as one edit.
  function edits(a, b) {
    a = Array.from(a); b = Array.from(b);
    const n = a.length, m = b.length, d = [];
    for (let i = 0; i <= n; i++) { d.push(new Array(m + 1).fill(0)); d[i][0] = i; }
    for (let j = 0; j <= m; j++) d[0][j] = j;
    for (let i = 1; i <= n; i++) for (let j = 1; j <= m; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1);
    }
    return d[n][m];
  }
  const devowel = (s) => (s ? s[0] + s.slice(1).replace(/[וי]/g, '') : s);
  // A typed answer against the word's spellings. others: normalized spelling -> id of another word you might mean.
  // Right: exactly, or spelled with more or fewer of the vowel letters ו and י. Another real word: wrong, and a mix-up.
  // One letter off (missing, extra, wrong, or two swapped) in a word of 3+ letters: a slip, right but shaky.
  function judgeTyped(typed, spellings, others) {
    const a = normHe(typed); if (!a) return { ok: false };
    const T = [...new Set(spellings.map(normHe).filter(Boolean))];
    if (T.includes(a)) return { ok: true };
    for (const t of T) if (plene(a, t)) return { ok: true, variant: t };
    const o = others && others.get(a); if (o) return { ok: false, other: o };
    for (const t of T) {
      if (t.length < 3) continue;
      if (edits(a, t) <= 1 || (devowel(a).length >= 2 && edits(devowel(a), devowel(t)) <= 1)) return { ok: true, slip: true, close: t };
    }
    return { ok: false };
  }
  // Letter tiles placed against the word's letters (final forms folded): one wrong letter or two swapped is a slip.
  function judgeTiles(placed, target) {
    const a = placed.join(''), t = target.join('');
    if (a === t) return { ok: true };
    if (target.length >= 3 && placed.length === target.length && edits(a, t) <= 1) return { ok: true, slip: true };
    return { ok: false };
  }

  // ---------- how many new words today ----------
  // Your setting is the most. Fewer while reviews are waiting beyond what you usually do in a day, and fewer when you've
  // been getting recent words wrong: new words on top of a backlog are how reviews snowball.
  // capacity: answers on a usual practice day (null with too little history). young: { n, ok }, this week's answers on
  // recently learned words. A new word takes about 5 answers on its first day.
  function newToday(o) {
    const left = Math.max(0, o.setting - o.introduced);
    if (!left) return { n: 0, why: o.setting ? 'done' : 'off' };
    const cap = o.capacity || Math.max(40, o.setting * 6);
    let n = left, why = '';
    if (o.due > 0) {
      const room = Math.floor(Math.max(0, cap - o.answeredToday - o.due) / 5);
      if (room < n) { n = room; why = 'backlog'; }
    }
    if (o.young && o.young.n >= 20) {
      const acc = o.young.ok / o.young.n;
      if (acc < 0.6) { n = 0; why = 'accuracy'; }
      else if (acc < 0.75) { const h = Math.floor(left / 2); if (h < n) { n = h; why = 'accuracy'; } }
    }
    return { n: Math.max(0, n), why };
  }
  // A usual practice day: the middle count of answers over the last 14 days you practised.
  function capacityOf(counts) {
    const c = counts.filter((x) => x > 0).slice(-14).sort((a, b) => a - b);
    if (c.length < 3) return null;
    return c[Math.floor(c.length / 2)];
  }

  return { MIN, DAY, WAYS, SIDE, PH, NEWCARD, NEWWAYS, inSteps, copyWays, defaults, validP, model, Rof, ivlDays, recallNow, stepIn, step, answerIn, answerWays,
    knewCard, knewWays, waysFrom, answeredToday, summary, dueWay, weakestWay, recallOf, packCard, unpackCard, packWays, unpackWays,
    LOGMAX, LOGKEEP, replayWord, logAnswer, capLog, resetBase, mergeLogs, mergeBase, cleanLog, cleanBase, lossOf, countReviews, fit, calibration, toVec, fromVec, tidy, hashOf,
    normHe, plene, edits, judgeTyped, judgeTiles, newToday, capacityOf };
})();
if (typeof module !== 'undefined') module.exports = CORE;
