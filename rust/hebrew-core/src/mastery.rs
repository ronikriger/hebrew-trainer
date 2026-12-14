//! The mastery rule. Mirrors `Mastery.swift`.
//!
//! A word is mastered when either:
//! - you say you already knew it, or
//! - you showed you understand it three ways (its meaning, inside a sentence, and producing it
//!   yourself), each on a different day, still right a week or more after the first time, and
//!   you used it in a sentence of your own (or a real-life mission).
//!
//! Answers on the day you meet a word don't count. A miss in one way wipes that way's earlier right
//! answers, and more right answers in it that day don't count.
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
pub const CHECK_KINDS: [QuestionKind; 9] = [
    QuestionKind::Recognize,
    QuestionKind::TrueFalse,
    QuestionKind::Listen,
    QuestionKind::PickHebrew,
    QuestionKind::Context,
    QuestionKind::Read,
    QuestionKind::Build,
    QuestionKind::Type,
    QuestionKind::Speak,
];

/// The three ways of knowing a word (Swift: `enum Side: String`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Side {
    Meaning,
    Context,
    Produce,
}

impl Side {
    pub const ALL: [Side; 3] = [Side::Meaning, Side::Context, Side::Produce];

    /// The letter saved for it.
    pub fn letter(self) -> char {
        match self {
            Side::Meaning => 'm',
            Side::Context => 'c',
            Side::Produce => 'r',
        }
    }
}

/// Which way of knowing a kind of question shows. A `match` with several patterns per arm, where
/// Swift has `case .a, .b: return`.
pub fn side_of(kind: QuestionKind) -> Option<Side> {
    match kind {
        QuestionKind::Recognize | QuestionKind::TrueFalse | QuestionKind::Listen | QuestionKind::PickHebrew => Some(Side::Meaning),
        QuestionKind::Context | QuestionKind::Read => Some(Side::Context),
        QuestionKind::Build | QuestionKind::Type | QuestionKind::Speak => Some(Side::Produce),
        QuestionKind::Meet | QuestionKind::Sentence => None,
    }
}

/// How hard each kind is: recognising (0), hearing, picking or reading it (1), producing it (2).
pub fn tier(kind: QuestionKind) -> usize {
    match kind {
        QuestionKind::Recognize | QuestionKind::TrueFalse => 0,
        QuestionKind::Listen | QuestionKind::PickHebrew | QuestionKind::Context | QuestionKind::Read => 1,
        _ => 2,
    }
}

pub const MAX_CHECKS: usize = 40;

/// Days between the first right answer and a later one that shows it lasted.
pub const WEEK: i32 = 7;

/// Ways that don't count for the rest of a day: missed that day, or every way on the day you met the word.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BlockedSides {
    #[serde(rename = "d")]
    pub day: i32,
    /// Side letters, like "mc".
    #[serde(rename = "s")]
    pub sides: String,
}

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
    /// Ways that don't count for the rest of a day.
    pub blocked: Option<BlockedSides>,
    /// Words you mixed this one up with, newest first (at most 4).
    pub confused_with: Vec<String>,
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

    /// One right answer for each way, all on different days: as many ways as possible.
    ///
    /// A small depth-first search over the three ways, like Swift's: for each way, try each of its
    /// days, then try skipping the way. The nested function borrows the lists instead of capturing them.
    pub fn best_checks(&self) -> Vec<MasteryCheck> {
        let mut by: [Vec<MasteryCheck>; 3] = [Vec::new(), Vec::new(), Vec::new()];
        for c in &self.checks {
            let Some(s) = side_of(c.kind) else { continue };
            let list = &mut by[Side::ALL.iter().position(|x| *x == s).unwrap()];
            if !list.iter().any(|x| x.day == c.day) {
                list.push(*c);
            }
        }
        fn go(by: &[Vec<MasteryCheck>; 3], i: usize, path: &mut Vec<MasteryCheck>, best: &mut Vec<MasteryCheck>) {
            if path.len() > best.len() {
                *best = path.clone();
            }
            if i == 3 || best.len() == 3 {
                return;
            }
            for c in &by[i] {
                if !path.iter().any(|p| p.day == c.day) {
                    path.push(*c);
                    go(by, i + 1, path, best);
                    path.pop();
                }
            }
            go(by, i + 1, path, best);
        }
        let mut best = Vec::new();
        go(&by, 0, &mut Vec::new(), &mut best);
        best.sort_by_key(|c| c.day);
        best
    }

    /// How many of the three ways it has shown, each on its own day.
    pub fn check_count(&self) -> usize {
        self.best_checks().len()
    }

    /// The ways it has shown.
    pub fn sides(&self) -> Vec<Side> {
        let set: Vec<Side> = self.best_checks().iter().filter_map(|c| side_of(c.kind)).collect();
        Side::ALL.into_iter().filter(|s| set.contains(s)).collect()
    }

    /// Still right a week or more after the first time.
    pub fn spans_week(&self) -> bool {
        let lo = self.checks.iter().map(|c| c.day).min();
        let hi = self.checks.iter().map(|c| c.day).max();
        matches!((lo, hi), (Some(lo), Some(hi)) if hi - lo >= WEEK)
    }

    /// All three ways, a week apart, and used in your own sentence.
    pub fn meets_rule(&self) -> bool {
        self.check_count() >= 3 && self.spans_week() && self.used_on.is_some()
    }

    pub fn is_blocked(&self, side: Side, day: i32) -> bool {
        matches!(&self.blocked, Some(b) if b.day == day && b.sides.contains(side.letter()))
    }

    pub(crate) fn block(&mut self, sides: &str, day: i32) {
        let have = match &self.blocked {
            Some(b) if b.day == day => b.sides.clone(),
            _ => String::new(),
        };
        let mut out = String::new();
        for ch in have.chars().chain(sides.chars()) {
            if !out.contains(ch) {
                out.push(ch);
            }
        }
        self.blocked = Some(BlockedSides { day, sides: out });
    }

    /// Still learning and not yet used in a sentence of your own.
    pub fn needs_use(&self) -> bool {
        self.used_on.is_none() && !self.knew() && self.mastered_at.is_none()
    }

    /// Time to ask for your own sentence: two ways shown (or one, when there's no sentence to
    /// practise it in), and not asked today.
    pub fn wants_sentence(&self, today: i32, has_context: bool) -> bool {
        if !self.needs_use() || self.sentence_asked_on == Some(today) {
            return false;
        }
        let n = self.check_count();
        n >= 2 || (n >= 1 && !has_context)
    }

    /// Sets the mastered date when the rule is met. Returns true when it just became mastered.
    pub fn update(&mut self, now: f64) -> bool {
        if self.mastered_at.is_some() {
            return false;
        }
        if self.knew() || self.meets_rule() {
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
        QuestionKind::Read => 'd',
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
        'd' => QuestionKind::Read,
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
    #[serde(default, skip_serializing_if = "Option::is_none")]
    x: Option<BlockedSides>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    f: Vec<String>,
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
            x: self.blocked.clone(),
            f: self.confused_with.clone(),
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
            blocked: w.x,
            confused_with: w.f,
        })
    }
}
