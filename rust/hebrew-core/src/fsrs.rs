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
    /// First-answer stabilities for understanding it in a sentence and producing it (Swift:
    /// `s0c`, `s0r`). The meaning uses `w[0..4]`. Fitted to your answers by the web app.
    pub s0c: [f64; 4],
    pub s0r: [f64; 4],
}

impl Default for Parameters {
    fn default() -> Self {
        let s0 = [DEFAULT_WEIGHTS[0], DEFAULT_WEIGHTS[1], DEFAULT_WEIGHTS[2], DEFAULT_WEIGHTS[3]];
        Parameters { w: DEFAULT_WEIGHTS, s0c: s0, s0r: s0 }
    }
}

impl Parameters {
    /// Weights fitted by the web app (its `META.fit.P`: `{ w: [17], s0: { c: [4], r: [4] } }`).
    pub fn from_web_fit(v: &serde_json::Value) -> Option<Parameters> {
        fn arr<const N: usize>(v: &serde_json::Value) -> Option<[f64; N]> {
            let a = v.as_array()?;
            if a.len() != N {
                return None;
            }
            let mut out = [0.0; N];
            for (o, x) in out.iter_mut().zip(a) {
                *o = x.as_f64()?;
            }
            Some(out)
        }
        let w: [f64; 17] = arr(&v["w"])?;
        let s0 = [w[0], w[1], w[2], w[3]];
        Some(Parameters { w, s0c: arr(&v["s0"]["c"]).unwrap_or(s0), s0r: arr(&v["s0"]["r"]).unwrap_or(s0) })
    }

    /// Stability after a way's first answer.
    pub fn initial_stability_for(&self, g: Grade, way: crate::mastery::Side) -> f64 {
        let i = g as usize - 1;
        let v = match way {
            crate::mastery::Side::Meaning => self.w[i],
            crate::mastery::Side::Context => self.s0c[i],
            crate::mastery::Side::Produce => self.s0r[i],
        };
        v.max(0.1)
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
