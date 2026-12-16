//! When each word comes back. Mirrors `Scheduler.swift`.
//!
//! New words go through short learning steps on day one (1 min, 10 min, 1 h, 4 h), then FSRS
//! spaces them out so each review lands when predicted recall falls to the target (90%).
//! Missed review words go through relearning steps (10 min, 1 h) and lose stability.

use crate::fsrs::{self, Parameters};
use crate::word::{CardState, Grade, Phase};

pub const DAY: f64 = 86_400.0;

#[derive(Clone, Debug)]
pub struct Scheduler {
    pub parameters: Parameters,
    pub retention: f64,
    pub learning_steps: Vec<f64>,
    pub relearning_steps: Vec<f64>,
    pub maximum_interval_days: f64,
    pub fuzz: bool,
}

impl Default for Scheduler {
    fn default() -> Self {
        Scheduler {
            parameters: Parameters::default(),
            retention: 0.9,
            learning_steps: vec![60.0, 600.0, 3_600.0, 4.0 * 3_600.0],
            relearning_steps: vec![600.0, 3_600.0],
            maximum_interval_days: 3.0 * 365.0,
            fuzz: true,
        }
    }
}

impl Scheduler {
    /// Predicted chance of recalling the word right now.
    pub fn retrievability(&self, card: &CardState, now: f64) -> f64 {
        match (card.phase, card.last_review) {
            (Phase::New, _) | (_, None) => 0.0,
            (_, Some(last)) if card.stability > 0.0 => fsrs::retrievability((now - last) / DAY, card.stability),
            _ => 0.0,
        }
    }

    /// Applies one review and returns the new card. Rust passes the card by reference and returns
    /// a new value, just like Swift's value types: nothing is changed behind your back.
    pub fn review(&self, card: &CardState, grade: Grade, now: f64, seed: u64) -> CardState {
        self.step(card, grade, now, seed, crate::mastery::Side::Meaning)
    }

    /// The single-card rules from before each way had its own memory, kept to show the shape of
    /// a `match` on two levels. `step` (in `ways.rs`) is what the app uses.
    pub fn review_single(&self, card: &CardState, grade: Grade, now: f64, seed: u64) -> CardState {
        let mut c = card.clone();
        let p = &self.parameters;

        match c.phase {
            Phase::New => {
                c.stability = fsrs::initial_stability(grade, p);
                c.difficulty = fsrs::initial_difficulty(grade, p);
                match grade {
                    Grade::Again => self.enter_steps(&mut c, Phase::Learning, 0, now),
                    Grade::Hard => {
                        c.phase = Phase::Learning;
                        c.step = 0;
                        c.due = now + hard_delay(&self.learning_steps, 0);
                    }
                    Grade::Good => self.enter_steps(&mut c, Phase::Learning, 1, now),
                    Grade::Easy => self.graduate(&mut c, now, seed),
                }
            }
            Phase::Learning | Phase::Relearning => {
                let steps = if c.phase == Phase::Learning { &self.learning_steps } else { &self.relearning_steps };
                c.difficulty = fsrs::next_difficulty(c.difficulty, grade, p);
                match grade {
                    Grade::Again => {
                        if c.phase == Phase::Learning {
                            c.stability = c.stability.min(fsrs::initial_stability(Grade::Again, p));
                        }
                        let phase = c.phase;
                        self.enter_steps(&mut c, phase, 0, now);
                    }
                    Grade::Hard => c.due = now + hard_delay(steps, c.step as usize),
                    Grade::Good => {
                        let (phase, step) = (c.phase, c.step + 1);
                        self.enter_steps(&mut c, phase, step, now);
                    }
                    Grade::Easy => {
                        if c.phase == Phase::Learning {
                            c.stability = c.stability.max(fsrs::initial_stability(Grade::Easy, p));
                        }
                        self.graduate(&mut c, now, seed);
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
                    if self.relearning_steps.is_empty() {
                        self.graduate(&mut c, now, seed);
                    } else {
                        self.enter_steps(&mut c, Phase::Relearning, 0, now);
                    }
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

    fn enter_steps(&self, c: &mut CardState, phase: Phase, step: u32, now: f64) {
        let steps = if phase == Phase::Learning { &self.learning_steps } else { &self.relearning_steps };
        if step as usize >= steps.len() {
            self.graduate(c, now, 0);
        } else {
            c.phase = phase;
            c.step = step;
            c.due = now + steps[step as usize];
        }
    }

    fn graduate(&self, c: &mut CardState, now: f64, seed: u64) {
        c.phase = Phase::Review;
        c.step = 0;
        c.due = now + self.interval_days(c.stability, seed) * DAY;
    }

    /// Whole days, at least 1, with a little deterministic fuzz so reviews don't bunch up.
    pub fn interval_days(&self, stability: f64, seed: u64) -> f64 {
        let mut days = fsrs::interval(stability, self.retention);
        days = days.round().max(1.0).min(self.maximum_interval_days);
        if self.fuzz && days >= 3.0 {
            // The same spread as the web app: up to 5% either way, picked by the seed.
            let spread = (days * 0.05).round().max(1.0);
            let offset = (seed % (2 * spread as u64 + 1)) as f64 - spread;
            days = (days + offset).max(2.0).min(self.maximum_interval_days);
        }
        days
    }
}

fn hard_delay(steps: &[f64], step: usize) -> f64 {
    if steps.is_empty() {
        return 600.0;
    }
    let current = steps[step.min(steps.len() - 1)];
    if step == 0 && steps.len() > 1 {
        return (steps[0] + steps[1]) / 2.0;
    }
    current
}

/// Small, fast, seedable random generator (Swift: `SplitMix64`), so scheduling and tests repeat.
#[derive(Clone, Debug)]
pub struct SplitMix64 {
    state: u64,
}

impl SplitMix64 {
    pub fn new(seed: u64) -> SplitMix64 {
        SplitMix64 { state: seed }
    }

    pub fn next_u64(&mut self) -> u64 {
        self.state = self.state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    /// A number below `upper`, the way Swift's `next(upperBound:)` does it (Lemire's method),
    /// so the same seed gives the same number in both languages.
    pub fn below(&mut self, upper: u64) -> u64 {
        let mut m = (self.next_u64() as u128) * (upper as u128);
        if (m as u64) < upper {
            let t = upper.wrapping_neg() % upper;
            while (m as u64) < t {
                m = (self.next_u64() as u128) * (upper as u128);
            }
        }
        (m >> 64) as u64
    }

    /// Like Swift's `Int.random(in: lo...hi, using:)`.
    pub fn int_in(&mut self, lo: i64, hi: i64) -> i64 {
        lo + self.below((hi - lo + 1) as u64) as i64
    }
}

/// A stable 64-bit seed from a string (FNV-1a), for per-word randomness (Swift: `stableSeed`).
pub fn stable_seed(s: &str) -> u64 {
    let mut h: u64 = 0xCBF2_9CE4_8422_2325;
    for b in s.bytes() {
        h = (h ^ b as u64).wrapping_mul(0x100_0000_01B3);
    }
    h
}
