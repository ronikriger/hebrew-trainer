//! How likely "I know it" gets a quick check before it counts, while sorting the 4,000.
//! Mirrors `SpotCheck.swift`; the web app uses the same numbers.
//!
//! Harder words get checked more: rarer ones, longer ones, verbs and adjectives, and words with
//! several meanings. It also learns from you: missed checks raise the rate for every word, right
//! ones lower it (never below 5%, never above 90%).

use crate::library::Library;
use crate::word::Word;

/// Swift: `static let partOfSpeechWeight: [String: Double]`. A `match` needs no table at all.
fn part_of_speech_weight(pos: &str) -> f64 {
    match pos {
        "verb" | "adj" => 1.0,
        "noun" => 0.6,
        "adv" | "phrase" | "prep_phrase" => 0.5,
        "num" => 0.3,
        _ => 0.0,
    }
}

/// 0 (easy: common short function words) to 1 (hard: rare long verbs with several meanings).
pub fn difficulty(rank: u32, hebrew: &str, part_of_speech: &str, meaning: &str) -> f64 {
    // Hebrew letters only: niqqud marks (U+0591–U+05C7) don't count.
    let letters = hebrew.chars().filter(|c| ('\u{05D0}'..='\u{05EA}').contains(c)).count() as f64;
    let senses = meaning.split(';').filter(|s| !s.trim().is_empty()).count();
    let rarity = (rank as f64 / 4000.0).min(1.0);
    let length = ((letters - 2.0) / 6.0).clamp(0.0, 1.0);
    0.45 * rarity + 0.25 * part_of_speech_weight(part_of_speech) + 0.15 * length + if senses >= 2 { 0.15 } else { 0.0 }
}

pub fn difficulty_of(word: &Word) -> f64 {
    let hebrew = match &word.plain {
        Some(p) if !p.is_empty() => p.as_str(),
        _ => word.hebrew.as_str(),
    };
    let pos = if !word.pos.is_empty() {
        word.pos.as_str()
    } else if word.meaning.starts_with("to ") {
        "verb"
    } else {
        ""
    };
    difficulty(word.rank.unwrap_or(4000), hebrew, pos, &word.meaning)
}

/// The chance of a quick check, given the word's difficulty and your checks so far.
pub fn chance(difficulty: f64, checks: u32, misses: u32) -> f64 {
    // Your miss rate, starting from 1 in 4 and moving toward what you actually do.
    let miss_rate = (misses + 1) as f64 / (checks + 4) as f64;
    let factor = (miss_rate / 0.25).clamp(0.5, 2.5);
    ((0.08 + 0.5 * difficulty) * factor).clamp(0.05, 0.9)
}

impl Library {
    /// Quick checks so far, from every word you sorted: (checks, misses).
    pub fn spot_check_record(&self) -> (u32, u32) {
        self.words.iter().filter_map(|w| w.mastery.spot_check).fold((0, 0), |(n, miss), right| (n + 1, miss + u32::from(!right)))
    }

    /// Remembers how a word's quick check went (undo restores the word as a whole).
    pub fn record_spot_check(&mut self, id: &str, right: bool) {
        if let Some(i) = self.index_of(id) {
            self.words[i].mastery.spot_check = Some(right);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn matches_the_web_app() {
        let cases = [
            (1, "את", "pron", "direct-object marker", 0, 0, 0.000113, 0.080056),
            (3000, "להשתיל", "verb", "to plant; to implant", 0, 0, 0.837500, 0.498750),
            (3000, "להשתיל", "verb", "to plant; to implant", 10, 0, 0.837500, 0.249375),
            (3000, "להשתיל", "verb", "to plant; to implant", 10, 4, 0.837500, 0.712500),
            (500, "בית", "noun", "house, home", 2, 2, 0.231250, 0.391250),
            (4000, "מתמטיקה", "noun", "mathematics", 30, 0, 0.725000, 0.221250),
            (2000, "לאט", "adv", "slowly", 0, 0, 0.375000, 0.267500),
        ];
        for (rank, he, pos, en, n, miss, d_want, p_want) in cases {
            let d = difficulty(rank, he, pos, en);
            assert!((d - d_want).abs() < 1e-6, "{he}: {d}");
            let p = chance(d, n, miss);
            assert!((p - p_want).abs() < 1e-6, "{he}: {p}");
        }
    }

    #[test]
    fn niqqud_does_not_count() {
        assert_eq!(difficulty(10, "שָׁלוֹם", "noun", "peace"), difficulty(10, "שלום", "noun", "peace"));
    }

    #[test]
    fn stays_in_bounds() {
        assert!(chance(1.0, 50, 50) <= 0.9);
        assert!(chance(0.0, 500, 0) >= 0.05);
        assert!(chance(0.5, 8, 4) > chance(0.5, 0, 0));
        assert!(chance(0.5, 40, 0) < chance(0.5, 0, 0));
    }
}
