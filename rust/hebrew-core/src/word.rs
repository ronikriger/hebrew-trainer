//! Words, memory cards and answers. Mirrors `Models.swift`.
//!
//! The JSON field names match what the Swift app writes, so this crate can open the iPhone
//! app's `library.json` and `logs.jsonl`, and the other way round.

use serde::{Deserialize, Serialize};

use crate::mastery::Mastery;
use crate::ways::Ways;

/// How well a recall went (Swift: `enum Grade: Int`). The numbers follow FSRS.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Grade {
    Again = 1,
    Hard = 2,
    Good = 3,
    Easy = 4,
}

impl Grade {
    pub fn from_number(n: u8) -> Grade {
        match n {
            1 => Grade::Again,
            2 => Grade::Hard,
            4 => Grade::Easy,
            _ => Grade::Good,
        }
    }
}

/// Swift: `enum CardPhase: String`. `rename_all` makes the JSON "new", "learning"… like Swift.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum Phase {
    /// Never answered.
    #[default]
    New,
    /// Day-one steps (1 min, 10 min, 1 h, 4 h).
    Learning,
    /// Spaced out by FSRS.
    Review,
    /// Missed during review: short steps, then back to review.
    Relearning,
}

/// The question ladder (Swift: `enum QuestionKind: String`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum QuestionKind {
    Meet,
    Recognize,
    Listen,
    TrueFalse,
    PickHebrew,
    Context,
    Read,
    Build,
    Type,
    Speak,
    Sentence,
}

/// Before 1 Jan 0001, like Swift's `Date.distantPast`: "never".
pub const DISTANT_PAST: f64 = -63_114_076_800.0;

fn distant_past() -> f64 {
    DISTANT_PAST
}

/// Swift: `struct CardState`. Field names are camelCase in JSON, like Swift's.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct CardState {
    pub phase: Phase,
    pub step: u32,
    pub stability: f64,
    pub difficulty: f64,
    #[serde(default = "distant_past")]
    pub due: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_review: Option<f64>,
    pub reps: u32,
    pub lapses: u32,
}

impl Default for CardState {
    fn default() -> Self {
        CardState { phase: Phase::New, step: 0, stability: 0.0, difficulty: 0.0, due: DISTANT_PAST, last_review: None, reps: 0, lapses: 0 }
    }
}

impl CardState {
    pub fn is_due(&self, now: f64) -> bool {
        self.phase != Phase::New && self.due <= now
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Example {
    pub hebrew: String,
    pub english: String,
    /// The word as it appears in this sentence, when inflected ("הלכתי" for "ללכת").
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub form: Option<String>,
}

/// Swift: `enum WordSource: String`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum Source {
    Starter,
    Imported,
    #[default]
    Manual,
    /// The 4,000 most common words: their text ships with the app.
    List,
}

fn is_false(b: &bool) -> bool {
    !*b
}
fn is_zero_u32(n: &u32) -> bool {
    *n == 0
}
fn is_zero_f64(n: &f64) -> bool {
    *n == 0.0
}
fn is_default_card(c: &CardState) -> bool {
    *c == CardState::default()
}

/// Swift: `struct Word`. Empty fields are left out of the JSON, as in Swift's `encode(to:)`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Word {
    pub id: String,
    /// The word as taught, usually with niqqud.
    pub hebrew: String,
    /// Everyday spelling without niqqud, when stripping the niqqud wouldn't give it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub plain: Option<String>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub transliteration: String,
    pub meaning: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub notes: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub examples: Vec<Example>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub tags: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pack: Option<String>,
    #[serde(default)]
    pub source: Source,
    #[serde(default, skip_serializing_if = "is_zero_f64")]
    pub added_at: f64,
    #[serde(default, skip_serializing_if = "is_false")]
    pub suspended: bool,
    #[serde(default, skip_serializing_if = "is_default_card")]
    pub card: CardState,
    #[serde(default, skip_serializing_if = "is_zero_u32")]
    pub real_life_uses: u32,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub personal_sentences: Vec<String>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub memory_hook: String,
    /// Place in the 4,000 (1 = most common).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rank: Option<u32>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub pos: String,
    #[serde(default, skip_serializing_if = "Mastery::is_empty")]
    pub mastery: Mastery,
    /// A memory for each way of knowing it (Swift: `ways`).
    #[serde(default, skip_serializing_if = "Ways::is_empty")]
    pub ways: Ways,
    /// Its Hebrew root, letters separated by dots ("כ.ת.ב").
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub root: String,
}

impl Word {
    /// Its ways, worked out from its single card when it was saved before each way had its own
    /// memory (Swift does this while decoding; serde's derive can't look at other fields, so Rust
    /// does it on first use).
    pub fn current_ways(&self) -> Ways {
        if !self.ways.is_empty() || self.card.phase == crate::word::Phase::New {
            return self.ways.clone();
        }
        let shown: Vec<crate::mastery::Side> = self.mastery.checks.iter().filter_map(|c| crate::mastery::side_of(c.kind)).collect();
        Ways::from_card(&self.card, &shown, self.mastery.knew() || self.mastery.mastered_at.is_some())
    }

    pub fn new(id: impl Into<String>, hebrew: impl Into<String>, meaning: impl Into<String>) -> Word {
        Word {
            id: id.into(),
            hebrew: hebrew.into(),
            plain: None,
            transliteration: String::new(),
            meaning: meaning.into(),
            notes: String::new(),
            examples: Vec::new(),
            tags: Vec::new(),
            pack: None,
            source: Source::Manual,
            added_at: 0.0,
            suspended: false,
            card: CardState::default(),
            real_life_uses: 0,
            personal_sentences: Vec::new(),
            memory_hook: String::new(),
            rank: None,
            pos: String::new(),
            mastery: Mastery::default(),
            ways: Ways::default(),
            root: String::new(),
        }
    }

    /// Words you added yourself. They're taught before the list.
    pub fn is_own(&self) -> bool {
        matches!(self.source, Source::Imported | Source::Manual)
    }

    /// The word as Israelis write it: no niqqud.
    pub fn unvocalized(&self) -> String {
        match &self.plain {
            Some(p) if !p.is_empty() => p.clone(),
            _ => strip_niqqud(&self.hebrew),
        }
    }

    /// Key for duplicate checks (Swift: `HebrewText.key`).
    pub fn key(&self) -> String {
        key(&self.unvocalized())
    }
}

/// Niqqud and cantillation marks, leaving maqaf (U+05BE), paseq and sof pasuq alone
/// (Swift: `HebrewText.isMark`).
pub fn is_mark(c: char) -> bool {
    matches!(c as u32, 0x0591..=0x05BD | 0x05BF | 0x05C1 | 0x05C2 | 0x05C4 | 0x05C5 | 0x05C7)
}

/// Hebrew letters, finals included (Swift: `HebrewText.isLetter`).
pub fn is_letter(c: char) -> bool {
    matches!(c as u32, 0x05D0..=0x05EA)
}

pub fn strip_niqqud(s: &str) -> String {
    s.chars().filter(|&c| !is_mark(c)).collect()
}

/// A comparison key: no niqqud, no punctuation, maqaf as space, single spaces, lowercased
/// (Swift: `HebrewText.key`).
pub fn key(s: &str) -> String {
    let mut kept = String::with_capacity(s.len());
    for c in s.chars().filter(|&c| !is_mark(c)) {
        if c == '\u{05BE}' || c == '-' || c == '\u{2010}' {
            kept.push(' ');
        } else if is_letter(c) || c.is_alphanumeric() || c == ' ' {
            kept.push(c);
        } else if c.is_whitespace() {
            kept.push(' ');
        }
    }
    kept.split(' ').filter(|p| !p.is_empty()).collect::<Vec<_>>().join(" ").to_lowercase()
}

/// Where an answer came from (Swift: `enum Surface`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Surface {
    Session,
    Situation,
    Extra,
    Widget,
    Notification,
    Mission,
    Shortcut,
}

/// One answer (Swift: `struct ReviewLog`). Saved with short keys, one per line in `logs.jsonl`:
/// `{"w":"t12","t":1800000000.5,"g":3,"c":1,"k":"recognize","s":"session","d":2.1,"p":"learning"}`
#[derive(Clone, Debug, PartialEq)]
pub struct ReviewLog {
    pub word_id: String,
    pub date: f64,
    pub grade: Grade,
    pub correct: bool,
    pub kind: Option<QuestionKind>,
    pub surface: Surface,
    pub seconds: Option<f64>,
    pub phase_before: Phase,
}

/// The JSON shape of a log line. Kept separate so the Rust type stays tidy.
#[derive(Serialize, Deserialize)]
struct LogWire {
    w: String,
    t: f64,
    g: u8,
    c: u8,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    k: Option<QuestionKind>,
    s: Surface,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    d: Option<f64>,
    p: Phase,
}

impl Serialize for ReviewLog {
    fn serialize<S: serde::Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        LogWire {
            w: self.word_id.clone(),
            t: (self.date * 10.0).round() / 10.0,
            g: self.grade as u8,
            c: self.correct as u8,
            k: self.kind,
            s: self.surface,
            d: self.seconds.map(|x| (x * 10.0).round() / 10.0),
            p: self.phase_before,
        }
        .serialize(s)
    }
}

impl<'de> Deserialize<'de> for ReviewLog {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let w = LogWire::deserialize(d)?;
        Ok(ReviewLog {
            word_id: w.w,
            date: w.t,
            grade: Grade::from_number(w.g),
            correct: w.c != 0,
            kind: w.k,
            surface: w.s,
            seconds: w.d,
            phase_before: w.p,
        })
    }
}
