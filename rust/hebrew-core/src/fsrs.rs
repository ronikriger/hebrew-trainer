//! FSRS-4.5 memory model (Free Spaced Repetition Scheduler). Mirrors `FSRS.swift`.
//!
//! - Stability S: days until predicted recall drops to 90%.
//! - Difficulty D: 1..=10, how hard the word is for this learner.
//! - Retrievability R: predicted chance of recall right now.

use crate::word::Grade;

/// The published default weights (Swift: `FSRSParameters.defaultWeights`).
pub const DEFAULT_WEIGHTS: [f64; 17] = [
    0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, 0.1367, 1.0461,
    2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755,
];

pub const DECAY: f64 = -0.5;

/// Chosen so that R = 90% exactly when elapsed time equals stability (19/81).
/// Swift computes this with `pow` at start-up; Rust can't call `powf` in a `const`, so it's
/// written out and checked in the tests.
pub const FACTOR: f64 = 19.0 / 81.0;

#[derive(Clone, Debug, PartialEq)]
pub struct Parameters {
    pub w: [f64; 17],
}

impl Default for Parameters {
    fn default() -> Self {
        Parameters { w: DEFAULT_WEIGHTS }
    }
}

pub fn retrievability(elapsed_days: f64, stability: f64) -> f64 {
    if stability <= 0.0 {
        return 0.0;
    }
    (1.0 + FACTOR * elapsed_days.max(0.0) / stability).powf(DECAY)
}

/// Days until recall drops to `retention`.
pub fn interval(stability: f64, retention: f64) -> f64 {
    stability / FACTOR * (retention.powf(1.0 / DECAY) - 1.0)
}

pub fn initial_stability(g: Grade, p: &Parameters) -> f64 {
    p.w[g as usize - 1].max(0.1)
}

pub fn initial_difficulty(g: Grade, p: &Parameters) -> f64 {
    clamp(p.w[4] - p.w[5] * (g as i32 - 3) as f64)
}

pub fn next_difficulty(d: f64, g: Grade, p: &Parameters) -> f64 {
    let next = d - p.w[6] * (g as i32 - 3) as f64;
    // Mean reversion towards the difficulty of a first "good".
    clamp(p.w[7] * initial_difficulty(Grade::Good, p) + (1.0 - p.w[7]) * next)
}

/// Stability after a successful recall.
pub fn recall_stability(d: f64, s: f64, r: f64, g: Grade, p: &Parameters) -> f64 {
    let hard_penalty = if g == Grade::Hard { p.w[15] } else { 1.0 };
    let easy_bonus = if g == Grade::Easy { p.w[16] } else { 1.0 };
    let growth = p.w[8].exp()
        * (11.0 - d)
        * s.powf(-p.w[9])
        * ((p.w[10] * (1.0 - r)).exp() - 1.0)
        * hard_penalty
        * easy_bonus;
    s * (1.0 + growth)
}

/// Stability after forgetting. Never above the old stability.
pub fn forget_stability(d: f64, s: f64, r: f64, p: &Parameters) -> f64 {
    let next = p.w[11] * d.powf(-p.w[12]) * ((s + 1.0).powf(p.w[13]) - 1.0) * (p.w[14] * (1.0 - r)).exp();
    next.max(0.1).min(s)
}

fn clamp(d: f64) -> f64 {
    d.clamp(1.0, 10.0)
}
