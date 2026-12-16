//! The three ways of knowing a word, each with its own memory. Mirrors `Ways.swift` and the web
//! app's `web/src/core.js`; `tests/web_cases.rs` replays the web engine's cases against it.
//!
//! - `m`: its meaning (you see or hear the Hebrew and pick what it means);
//! - `c`: understanding it inside a sentence;
//! - `r`: producing it yourself (building, typing or saying the Hebrew).
//!
//! Each way is an ordinary FSRS card. An answer in one way also says something about the others:
//! right in a sentence or producing it means you knew the meaning too, and forgetting the meaning
//! means you couldn't have used it in a sentence either.

use serde::{Deserialize, Serialize};

use crate::fsrs;
use crate::mastery::Side;
use crate::scheduler::{Scheduler, DAY};
use crate::word::{CardState, Grade, Phase};

/// A word's three cards (Swift: `struct Ways`).
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Ways {
    pub m: CardState,
    pub c: CardState,
    pub r: CardState,
}

/// Swift has `subscript(_ way: Side)`; Rust spells it as the `Index` and `IndexMut` traits, so
/// `k[Side::Context]` reads and writes a card the same way.
impl std::ops::Index<Side> for Ways {
    type Output = CardState;
    fn index(&self, way: Side) -> &CardState {
        match way {
            Side::Meaning => &self.m,
            Side::Context => &self.c,
            Side::Produce => &self.r,
        }
    }
}

impl std::ops::IndexMut<Side> for Ways {
    fn index_mut(&mut self, way: Side) -> &mut CardState {
        match way {
            Side::Meaning => &mut self.m,
            Side::Context => &mut self.c,
            Side::Produce => &mut self.r,
        }
    }
}

impl Ways {
    pub fn is_empty(&self) -> bool {
        self.started().is_empty()
    }

    pub fn started(&self) -> Vec<Side> {
        Side::ALL.into_iter().filter(|&x| self[x].phase != Phase::New).collect()
    }

    /// "I already knew it": every way gets the same long first gap.
    pub fn knew(k: &Ways, days: f64, now: f64) -> Ways {
        let card = |old: &CardState| CardState {
            phase: Phase::Review,
            step: 0,
            stability: days,
            difficulty: if old.difficulty == 0.0 { 3.0 } else { old.difficulty },
            due: now + days * DAY,
            last_review: Some(now),
            reps: old.reps + 1,
            lapses: 0,
        };
        Ways { m: card(&k.m), c: card(&k.c), r: card(&k.r) }
    }

    /// Cards for a word saved before the ways were separate (Swift: `Ways.from(card:shown:knew:)`).
    pub fn from_card(card: &CardState, shown: &[Side], knew: bool) -> Ways {
        let mut k = Ways { m: card.clone(), ..Ways::default() };
        if card.phase == Phase::Review {
            for x in [Side::Context, Side::Produce] {
                if knew || shown.contains(&x) {
                    k[x] = card.clone();
                }
            }
        }
        k
    }

    pub fn answered_since(&self, start_of_day: f64) -> bool {
        Side::ALL.iter().any(|&x| self[x].last_review.unwrap_or(f64::NEG_INFINITY) >= start_of_day)
    }
}

fn in_steps(c: &CardState) -> bool {
    matches!(c.phase, Phase::Learning | Phase::Relearning)
}

/// Learning steps for a way other than the meaning: 10 min, then 1 h.
pub const WAY_STEPS: [f64; 2] = [600.0, 3_600.0];
/// A right answer this long after the last one ends the learning steps.
pub const OVERNIGHT: f64 = 8.0 * 3_600.0;

impl Scheduler {
    /// One answer in one way (Swift: `Scheduler.answer(_:way:grade:at:seed:)`).
    pub fn answer(&self, ways: &Ways, way: Side, grade: Grade, now: f64, seed: u64) -> Ways {
        let mut k = ways.clone();
        let was_review = k[way].phase == Phase::Review;
        k[way] = self.step(&k[way], grade, now, seed, way);
        if way != Side::Meaning && grade != Grade::Again && k.m.phase == Phase::Review {
            let reps = k.m.reps;
            k.m = self.step(&k.m, Grade::Good, now, seed.wrapping_add(1), Side::Meaning);
            k.m.reps = reps;
        }
        if way == Side::Meaning && grade == Grade::Again && was_review {
            for y in [Side::Context, Side::Produce] {
                if k[y].phase != Phase::Review {
                    continue;
                }
                let c = &mut k[y];
                let s = c.stability.max(0.1);
                let elapsed = c.last_review.map(|l| ((now - l) / DAY).max(0.0)).unwrap_or(0.0);
                let r = fsrs::retrievability(elapsed, s);
                c.stability = fsrs::forget_stability(c.difficulty, s, r, &self.parameters);
                c.difficulty = fsrs::next_difficulty(c.difficulty, Grade::Again, &self.parameters);
                c.last_review = Some(now);
                c.due = now + self.interval_days(c.stability, seed.wrapping_add(2)) * DAY;
            }
        }
        k
    }

    /// One answer in one way's card. For the meaning this is the same as `review`.
    pub fn step(&self, card: &CardState, grade: Grade, now: f64, seed: u64, way: Side) -> CardState {
        let mut c = card.clone();
        let p = &self.parameters;
        let ls: &[f64] = if way == Side::Meaning { &self.learning_steps } else { &WAY_STEPS };
        let rs: &[f64] = &self.relearning_steps;

        // Swift's nested functions capture `c` by reference; in Rust, closures that both read
        // and change `c` fight the borrow checker, so these take it as an argument instead.
        let graduate = |c: &mut CardState| {
            c.phase = Phase::Review;
            c.step = 0;
            c.due = now + self.interval_days(c.stability, seed) * DAY;
        };
        let enter = |c: &mut CardState, phase: Phase, step: u32| {
            let steps = if phase == Phase::Learning { ls } else { rs };
            if step as usize >= steps.len() {
                graduate(c);
            } else {
                c.phase = phase;
                c.step = step;
                c.due = now + steps[step as usize];
            }
        };
        let hard = |steps: &[f64], st: usize| -> f64 {
            if steps.is_empty() {
                600.0
            } else if st == 0 && steps.len() > 1 {
                (steps[0] + steps[1]) / 2.0
            } else {
                steps[st.min(steps.len() - 1)]
            }
        };

        match c.phase {
            Phase::New => {
                c.stability = p.initial_stability_for(grade, way);
                c.difficulty = fsrs::initial_difficulty(grade, p);
                match grade {
                    Grade::Again => enter(&mut c, Phase::Learning, 0),
                    Grade::Hard => {
                        c.phase = Phase::Learning;
                        c.step = 0;
                        c.due = now + hard(ls, 0);
                    }
                    // A meaning just met still needs its first-day steps; another way of a word you
                    // know is learned when it's right.
                    Grade::Good if way == Side::Meaning => enter(&mut c, Phase::Learning, 1),
                    Grade::Good | Grade::Easy => graduate(&mut c),
                }
            }
            Phase::Learning | Phase::Relearning => {
                let steps = if c.phase == Phase::Learning { ls } else { rs };
                c.difficulty = fsrs::next_difficulty(c.difficulty, grade, p);
                match grade {
                    Grade::Again => {
                        if c.phase == Phase::Learning {
                            c.stability = c.stability.min(p.initial_stability_for(Grade::Again, way));
                        }
                        let phase = c.phase;
                        enter(&mut c, phase, 0);
                    }
                    Grade::Hard => c.due = now + hard(steps, c.step as usize),
                    Grade::Good => {
                        if c.last_review.is_some_and(|l| now - l >= OVERNIGHT) {
                            graduate(&mut c);
                        } else {
                            let (phase, step) = (c.phase, c.step + 1);
                            enter(&mut c, phase, step);
                        }
                    }
                    Grade::Easy => {
                        if c.phase == Phase::Learning {
                            c.stability = c.stability.max(p.initial_stability_for(Grade::Easy, way));
                        }
                        graduate(&mut c);
                    }
                }
            }
            Phase::Review => {
                let elapsed = c.last_review.map(|l| ((now - l) / DAY).max(0.0)).unwrap_or(0.0);
                let r = fsrs::retrievability(elapsed, c.stability.max(0.1));
                let old_d = c.difficulty;
                if grade == Grade::Again {
                    c.lapses += 1;
                    c.stability = fsrs::forget_stability(old_d, c.stability.max(0.1), r, p);
                    c.difficulty = fsrs::next_difficulty(old_d, grade, p);
                    enter(&mut c, Phase::Relearning, 0);
                } else {
                    c.stability = fsrs::recall_stability(old_d, c.stability.max(0.1), r, grade, p);
                    c.difficulty = fsrs::next_difficulty(old_d, grade, p);
                    c.due = now + self.interval_days(c.stability, seed) * DAY;
                }
            }
        }
        c.reps += 1;
        c.last_review = Some(now);
        c
    }

    /// The word's single card: its meaning's strength and steps, and when the next way is due.
    /// Once any way was answered today, the others wait for tomorrow (learning steps excepted).
    pub fn summary(&self, k: &Ways, start_of_day: f64) -> CardState {
        let started = k.started();
        if started.is_empty() {
            return CardState::default();
        }
        let today = k.answered_since(start_of_day);
        let tomorrow = start_of_day + DAY;
        let mut c = CardState {
            phase: Phase::Review,
            stability: k.m.stability,
            difficulty: k.m.difficulty,
            due: f64::INFINITY,
            ..CardState::default()
        };
        for &x in &started {
            let y = &k[x];
            if let Some(l) = y.last_review {
                c.last_review = Some(c.last_review.map_or(l, |m: f64| m.max(l)));
            }
            c.reps += y.reps;
            c.lapses += y.lapses;
            let mut due = y.due;
            if !in_steps(y) && today && due < tomorrow {
                due = tomorrow;
            }
            c.due = c.due.min(due);
        }
        if in_steps(&k.m) {
            c.phase = k.m.phase;
            c.step = k.m.step;
        } else if k.m.phase == Phase::New || started.iter().any(|&x| in_steps(&k[x])) {
            c.phase = Phase::Learning;
        }
        c
    }

    /// The way that's due now, or `None`: learning steps first; nothing else on a day the word
    /// was already answered; otherwise the due way you're most likely to have forgotten.
    pub fn due_way(&self, k: &Ways, now: f64, start_of_day: f64) -> Option<Side> {
        if k.m.phase == Phase::New {
            return None;
        }
        let mut best = None;
        let mut best_due = f64::INFINITY;
        for x in Side::ALL {
            let c = &k[x];
            if in_steps(c) && c.due <= now && c.due < best_due {
                best = Some(x);
                best_due = c.due;
            }
        }
        if best.is_some() || k.answered_since(start_of_day) {
            return best;
        }
        let mut lo = f64::INFINITY;
        for x in [Side::Produce, Side::Context, Side::Meaning] {
            let c = &k[x];
            if c.phase != Phase::Review || c.due > now {
                continue;
            }
            let r = self.retrievability(c, now);
            if r < lo - 1e-9 {
                lo = r;
                best = Some(x);
            }
        }
        best
    }

    /// The lowest recall of the started ways.
    pub fn recall(&self, k: &Ways, now: f64) -> f64 {
        k.started().into_iter().map(|x| self.retrievability(&k[x], now)).fold(None, |m: Option<f64>, r| Some(m.map_or(r, |m| m.min(r)))).unwrap_or(0.0)
    }
}

// MARK: the web app's compact card form

const PHASES: [Phase; 4] = [Phase::New, Phase::Learning, Phase::Review, Phase::Relearning];

fn ms(t: Option<f64>) -> f64 {
    t.map(|s| (s * 1000.0).round()).unwrap_or(0.0)
}

fn r4(v: f64) -> f64 {
    (v * 1e4).round() / 1e4
}

/// `[phase, S, D, due ms, last ms, reps, lapses, step?]`
pub fn pack(c: &CardState) -> Vec<f64> {
    let p = PHASES.iter().position(|&x| x == c.phase).unwrap_or(0) as f64;
    let mut a = vec![p, r4(c.stability), r4(c.difficulty), ms(Some(c.due)), ms(c.last_review), c.reps as f64, c.lapses as f64];
    if c.step != 0 {
        a.push(c.step as f64);
    }
    a
}

pub fn unpack(a: &[f64]) -> CardState {
    let n = |i: usize| a.get(i).copied().unwrap_or(0.0);
    let p = n(0) as usize;
    if p == 0 || p >= PHASES.len() {
        return CardState::default();
    }
    CardState {
        phase: PHASES[p],
        stability: n(1).max(0.0),
        difficulty: n(2),
        due: n(3) / 1000.0,
        last_review: if n(4) > 0.0 { Some(n(4) / 1000.0) } else { None },
        reps: n(5).max(0.0) as u32,
        lapses: n(6).max(0.0) as u32,
        step: n(7).max(0.0) as u32,
    }
}

// MARK: the record of answers

/// One answer: when (seconds), the kind of question as one letter, the grade (1..=4) and the answer
/// time in tenths of a second (for "I knew it", code `k`: the first gap in days). Saved as
/// `[t, code, g, x]`, as in the web app.
#[derive(Clone, Debug, PartialEq)]
pub struct RecordEntry {
    pub t: i64,
    pub code: char,
    pub g: u8,
    pub x: i64,
}

/// Which way a question letter tested (Swift: `RecordEntry.side(of:)`).
pub fn side_of_code(code: char) -> Option<Side> {
    match code {
        'r' | 'f' | 'l' | 'p' | 'w' => Some(Side::Meaning),
        'c' | 'd' => Some(Side::Context),
        'b' | 't' | 's' => Some(Side::Produce),
        _ => None,
    }
}

/// The cards a record leads to, from `base` (the cards just before its first kept answer, at time
/// `base_t`). `on_review` gets every answer given half a day or more after that way's last answer
/// while in long-term review: predicted recall, and whether it was right. These pairs are what the
/// web app fits your own memory weights to.
pub fn replay(record: &[RecordEntry], base: Option<(i64, &Ways)>, scheduler: &Scheduler, mut on_review: impl FnMut(f64, bool)) -> Ways {
    let mut k = base.map(|(_, w)| w.clone()).unwrap_or_default();
    let from = base.map_or(i64::MIN, |(t, _)| t);
    for e in record.iter().filter(|e| e.t >= from) {
        let t = e.t as f64;
        if e.code == 'k' {
            let d = if e.x > 0 { e.x as f64 } else { 180.0 };
            k = Ways::knew(&k, d, t);
            continue;
        }
        let Some(x) = side_of_code(e.code) else { continue };
        if !(1..=4).contains(&e.g) {
            continue;
        }
        let g = Grade::from_number(e.g);
        let c = &k[x];
        if let (Phase::Review, Some(last)) = (c.phase, c.last_review) {
            let el = (t - last) / DAY;
            if el >= 0.5 {
                on_review(fsrs::retrievability(el, c.stability.max(0.1)), g != Grade::Again);
            }
        }
        k = scheduler.answer(&k, x, g, t, 0);
    }
    k
}
