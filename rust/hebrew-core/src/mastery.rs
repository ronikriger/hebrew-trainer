//! The mastery rule. Mirrors `Mastery.swift`.
//!
//! A word is mastered when either:
//! - you say you already knew it, or
//! - you got it right in 3 different kinds of question, on 3 different days, and used it
//!   correctly in context (a gap in a real sentence, your own sentence, or a real-life mission).
//!
//! A mastered word you then miss is "slipped" until you get it right again on a later day.

use serde::{Deserialize, Serialize};

use crate::word::QuestionKind;

/// 1 Jan 2024 is day 19,723 after 1 Jan 1970.
pub const EPOCH_DAY: i64 = 19_723;

/// Whole days since 1 Jan 2024 in the learner's time zone. `tz_offset` is the zone's offset from
/// UTC in seconds at that moment (Israel: 7200 in winter, 10800 in summer).
pub fn day_number(t: f64, tz_offset: i32) -> i32 {
    (((t + tz_offset as f64) / 86_400.0).floor() as i64 - EPOCH_DAY) as i32
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct MasteryCheck {
    pub day: i32,
    pub kind: QuestionKind,
}

/// Kinds of question that count as a check.
pub const CHECK_KINDS: [QuestionKind; 7] = [
    QuestionKind::Recognize,
    QuestionKind::TrueFalse,
    QuestionKind::Listen,
    QuestionKind::PickHebrew,
    QuestionKind::Build,
    QuestionKind::Type,
    QuestionKind::Speak,
];

/// How hard each kind is: recognising (0), hearing or choosing the Hebrew (1), producing it (2).
pub fn tier(kind: QuestionKind) -> usize {
    match kind {
        QuestionKind::Recognize | QuestionKind::TrueFalse => 0,
        QuestionKind::Listen | QuestionKind::PickHebrew => 1,
        _ => 2,
    }
}

pub const MAX_CHECKS: usize = 40;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Mastery {
    /// Right answers without a hint, at most one per kind per day.
    pub checks: Vec<MasteryCheck>,
    /// Day the word was first used correctly in context.
    pub used_on: Option<i32>,
    /// When you said you already knew it.
    pub knew_at: Option<f64>,
    /// When it first became mastered.
    pub mastered_at: Option<f64>,
    /// Day a mastered word was missed. Cleared by a right answer on a later day.
    pub slipped_on: Option<i32>,
    /// Marked "don't know" while sorting.
    pub sorted_unknown: bool,
    /// Day you were last asked to write a sentence (at most once a day).
    pub sentence_asked_on: Option<i32>,
    /// How the quick check went when you sorted it as known: right, missed, or none.
    pub spot_check: Option<bool>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MasteryState {
    New,
    Learning,
    Mastered,
    Knew,
}

impl Mastery {
    pub fn is_empty(&self) -> bool {
        *self == Mastery::default()
    }

    pub fn knew(&self) -> bool {
        self.knew_at.is_some()
    }

    pub fn is_mastered(&self) -> bool {
        self.mastered_at.is_some() && self.slipped_on.is_none()
    }

    pub fn checked_on(&self, day: i32) -> bool {
        self.checks.iter().any(|c| c.day == day)
    }

    /// The largest set of right answers with all-different days and all-different kinds, up to 3.
    ///
    /// A small depth-first search. With at most 40 checks and a target of 3 it's instant; Rust
    /// writes it the same way as Swift, with a nested function that borrows the list.
    pub fn best_checks(&self) -> Vec<MasteryCheck> {
        fn go(checks: &[MasteryCheck], i: usize, path: &mut Vec<MasteryCheck>, best: &mut Vec<MasteryCheck>) {
            if path.len() > best.len() {
                *best = path.clone();
            }
            let mut j = i;
            while j < checks.len() && best.len() < 3 {
                let c = checks[j];
                if !path.iter().any(|p| p.day == c.day || p.kind == c.kind) {
                    path.push(c);
                    go(checks, j + 1, path, best);
                    path.pop();
                }
                j += 1;
            }
        }
        let mut best = Vec::new();
        go(&self.checks, 0, &mut Vec::new(), &mut best);
        best.truncate(3);
        best.sort_by_key(|c| c.day);
        best
    }

    pub fn check_count(&self) -> usize {
        self.best_checks().len()
    }

    /// Right on an earlier day but not used in context yet.
    pub fn needs_use(&self, today: i32) -> bool {
        self.used_on.is_none() && !self.knew() && self.mastered_at.is_none() && self.checks.iter().any(|c| c.day < today)
    }

    /// Sets the mastered date when the rule is met. Returns true when it just became mastered.
    pub fn update(&mut self, now: f64) -> bool {
        if self.mastered_at.is_some() {
            return false;
        }
        if self.knew() || (self.check_count() >= 3 && self.used_on.is_some()) {
            self.mastered_at = Some(now);
            return true;
        }
        false
    }
}

// MARK: saving, in the same compact form as Swift: checks as "1023p" (day + a letter).

fn letter(kind: QuestionKind) -> char {
    match kind {
        QuestionKind::Recognize => 'r',
        QuestionKind::TrueFalse => 'f',
        QuestionKind::Listen => 'l',
        QuestionKind::PickHebrew => 'p',
        QuestionKind::Build => 'b',
        QuestionKind::Type => 't',
        QuestionKind::Speak => 's',
        QuestionKind::Context => 'c',
        QuestionKind::Sentence => 'x',
        QuestionKind::Meet => 'r',
    }
}

fn kind_of(letter: char) -> Option<QuestionKind> {
    Some(match letter {
        'r' => QuestionKind::Recognize,
        'f' => QuestionKind::TrueFalse,
        'l' => QuestionKind::Listen,
        'p' => QuestionKind::PickHebrew,
        'b' => QuestionKind::Build,
        't' => QuestionKind::Type,
        's' => QuestionKind::Speak,
        'c' => QuestionKind::Context,
        'x' => QuestionKind::Sentence,
        _ => return None,
    })
}

#[derive(Serialize, Deserialize, Default)]
struct MasteryWire {
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    c: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    u: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    k: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    m: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    s: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    n: Option<u8>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    a: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    q: Option<u8>,
}

impl Serialize for Mastery {
    fn serialize<S: serde::Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        MasteryWire {
            c: self.checks.iter().map(|c| format!("{}{}", c.day, letter(c.kind))).collect(),
            u: self.used_on,
            k: self.knew_at.map(f64::round),
            m: self.mastered_at.map(f64::round),
            s: self.slipped_on,
            n: if self.sorted_unknown { Some(1) } else { None },
            a: self.sentence_asked_on,
            q: self.spot_check.map(u8::from),
        }
        .serialize(s)
    }
}

impl<'de> Deserialize<'de> for Mastery {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let w = MasteryWire::deserialize(d)?;
        Ok(Mastery {
            checks: w
                .c
                .iter()
                .filter_map(|s| {
                    let last = s.chars().last()?;
                    let kind = kind_of(last)?;
                    let day = s[..s.len() - last.len_utf8()].parse().ok()?;
                    Some(MasteryCheck { day, kind })
                })
                .collect(),
            used_on: w.u,
            knew_at: w.k,
            mastered_at: w.m,
            slipped_on: w.s,
            sorted_unknown: w.n.unwrap_or(0) != 0,
            sentence_asked_on: w.a,
            spot_check: w.q.map(|q| q != 0),
        })
    }
}
