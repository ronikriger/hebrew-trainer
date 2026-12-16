//! The 4,000 most common words. Mirrors `WordList.swift`.
//!
//! The list is compiled into the program (`include_str!`), like a resource in the iPhone app,
//! and parsed once, the first time it's needed (`OnceLock` is Rust's "lazy static").

use std::sync::OnceLock;

use serde::Deserialize;

use crate::word::{key, Example, Source, Word};

const TOP4000: &str = include_str!("../../../Packages/HebrewCore/Sources/HebrewCore/Resources/top4000.json");

/// One row: [hebrew, plain or "", transliteration, meaning, notes, part of speech, [[sentence, translation, form?]]].
/// A tuple struct reads a JSON array straight into typed fields, with no intermediate values.
#[derive(Deserialize)]
struct Row(String, String, String, String, String, String, #[serde(default)] Vec<Vec<String>>, #[serde(default)] String);

pub struct WordList {
    /// Index `rank - 1`.
    pub words: Vec<Word>,
    /// Spelling keys, worked out once (index `rank - 1`).
    pub keys: Vec<String>,
}

static LIST: OnceLock<WordList> = OnceLock::new();

pub fn list() -> &'static WordList {
    LIST.get_or_init(|| parse(TOP4000))
}

pub fn id_for_rank(rank: u32) -> String {
    format!("t{rank}")
}

pub fn pristine(rank: u32) -> Option<&'static Word> {
    list().words.get((rank as usize).checked_sub(1)?)
}

pub fn parse(json: &str) -> WordList {
    let rows: Vec<Row> = serde_json::from_str(json).unwrap_or_default();
    let mut words = Vec::with_capacity(rows.len());
    for (i, Row(he, plain, tr, en, notes, pos, exs, root)) in rows.into_iter().enumerate() {
        let rank = i as u32 + 1;
        let mut w = Word::new(id_for_rank(rank), he, en);
        w.plain = if plain.is_empty() { None } else { Some(plain) };
        w.transliteration = tr;
        w.notes = notes;
        w.pos = pos;
        w.root = root;
        w.source = Source::List;
        w.rank = Some(rank);
        w.examples = exs
            .into_iter()
            .filter(|x| x.len() >= 2)
            .map(|mut x| {
                let form = if x.len() > 2 && !x[2].is_empty() { Some(x.swap_remove(2)) } else { None };
                let english = x.swap_remove(1);
                let hebrew = x.swap_remove(0);
                Example { hebrew, english, form }
            })
            .collect();
        words.push(w);
    }
    let keys = words.iter().map(Word::key).collect();
    WordList { words, keys }
}

pub fn key_of(rank: u32) -> Option<&'static str> {
    list().keys.get((rank as usize).checked_sub(1)?).map(String::as_str)
}

/// Re-export for callers that build their own keys.
pub fn spelling_key(s: &str) -> String {
    key(s)
}
