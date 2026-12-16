//! How a typed or built answer compares with the word, and how many new words today.
//! Mirrors `Judge.swift` and the web engine (`web/src/core.js`).
//!
//! - Right: the same letters, ignoring niqqud, final letter forms, spaces and punctuation.
//! - A spelling variant: only more or fewer of the vowel letters ו and י (full and defective spelling).
//! - A slip: one letter missing, extra or wrong, or two swapped. Right but shaky: graded Hard.
//! - A mix-up: the spelling of another word in the list.

use std::collections::HashMap;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Judgement {
    pub ok: bool,
    pub variant: Option<String>,
    pub slip: bool,
    pub other: Option<String>,
}

fn final_to_plain(c: char) -> char {
    match c {
        'ך' => 'כ',
        'ם' => 'מ',
        'ן' => 'נ',
        'ף' => 'פ',
        'ץ' => 'צ',
        _ => c,
    }
}

/// Without niqqud, final letters as ordinary ones, no spaces or punctuation.
///
/// Swift decomposes first (`decomposedStringWithCanonicalMapping`), which splits letters like
/// "שׁ" written as one code point. Hebrew text almost always arrives decomposed already, and the
/// standard library has no Unicode normalization, so the few precomposed forms (U+FB1D–U+FB4F)
/// are mapped to their base letter here.
pub fn normalize(s: &str) -> Vec<char> {
    s.chars()
        .filter_map(|c| {
            let u = c as u32;
            if (0x0591..=0x05C7).contains(&u) || c.is_whitespace() || "-־'\"׳״.,!?;:()".contains(c) {
                return None;
            }
            Some(final_to_plain(precomposed_base(c)))
        })
        .collect()
}

fn precomposed_base(c: char) -> char {
    match c as u32 {
        0xFB2A..=0xFB2D | 0xFB49 => 'ש',
        0xFB2E..=0xFB30 => 'א',
        0xFB31 | 0xFB4C => 'ב',
        0xFB32 => 'ג',
        0xFB33 => 'ד',
        0xFB34 => 'ה',
        0xFB35 | 0xFB4B => 'ו',
        0xFB36 => 'ז',
        0xFB38 => 'ט',
        0xFB39 | 0xFB1D => 'י',
        0xFB3A => 'ך',
        0xFB3B | 0xFB4D => 'כ',
        0xFB3C => 'ל',
        0xFB3E => 'מ',
        0xFB40 => 'נ',
        0xFB41 => 'ס',
        0xFB43 => 'ף',
        0xFB44 | 0xFB4E => 'פ',
        0xFB46 => 'צ',
        0xFB47 => 'ק',
        0xFB48 => 'ר',
        0xFB4A => 'ת',
        _ => c,
    }
}

fn is_vowel_letter(c: char) -> bool {
    c == 'ו' || c == 'י'
}

/// Equal when they differ only in ו or י written as vowels, never as the first letter.
fn plene(a: &[char], b: &[char]) -> bool {
    if a == b {
        return true;
    }
    match (a.first(), b.first()) {
        (Some(x), Some(y)) if x == y => {}
        _ => return false,
    }
    let (n, m) = (a.len(), b.len());
    let mut prev = vec![false; m + 1];
    for i in 0..=n {
        let mut row = vec![false; m + 1];
        for j in 0..=m {
            if i == 0 && j == 0 {
                row[0] = true;
                continue;
            }
            row[j] = (i > 0 && j > 0 && prev[j - 1] && a[i - 1] == b[j - 1])
                || (i > 1 && is_vowel_letter(a[i - 1]) && prev[j])
                || (j > 1 && is_vowel_letter(b[j - 1]) && row[j - 1]);
        }
        prev = row;
    }
    prev[m]
}

/// Edits between two spellings; two neighbouring letters swapped count as one edit.
pub fn edits(a: &[char], b: &[char]) -> usize {
    let (n, m) = (a.len(), b.len());
    let mut d = vec![vec![0usize; m + 1]; n + 1];
    for (i, row) in d.iter_mut().enumerate() {
        row[0] = i;
    }
    for j in 0..=m {
        d[0][j] = j;
    }
    for i in 1..=n {
        for j in 1..=m {
            let sub = d[i - 1][j - 1] + usize::from(a[i - 1] != b[j - 1]);
            d[i][j] = (d[i - 1][j] + 1).min(d[i][j - 1] + 1).min(sub);
            if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                d[i][j] = d[i][j].min(d[i - 2][j - 2] + 1);
            }
        }
    }
    d[n][m]
}

fn devowel(s: &[char]) -> Vec<char> {
    match s.split_first() {
        None => Vec::new(),
        Some((f, rest)) => std::iter::once(*f).chain(rest.iter().copied().filter(|&c| !is_vowel_letter(c))).collect(),
    }
}

/// Normalized spelling, as a key for `others`.
pub fn key(s: &str) -> String {
    normalize(s).into_iter().collect()
}

/// A typed answer against the word's spellings. `others`: normalized spelling of other words → id.
pub fn typed(typed: &str, spellings: &[&str], others: &HashMap<String, String>) -> Judgement {
    let a = normalize(typed);
    if a.is_empty() {
        return Judgement::default();
    }
    let mut targets: Vec<Vec<char>> = Vec::new();
    for s in spellings {
        let t = normalize(s);
        if !t.is_empty() && !targets.contains(&t) {
            targets.push(t);
        }
    }
    if targets.contains(&a) {
        return Judgement { ok: true, ..Judgement::default() };
    }
    if let Some(t) = targets.iter().find(|t| plene(&a, t)) {
        return Judgement { ok: true, variant: Some(t.iter().collect()), ..Judgement::default() };
    }
    if let Some(o) = others.get(&a.iter().collect::<String>()) {
        return Judgement { other: Some(o.clone()), ..Judgement::default() };
    }
    let da = devowel(&a);
    for t in targets.iter().filter(|t| t.len() >= 3) {
        if edits(&a, t) <= 1 || (da.len() >= 2 && edits(&da, &devowel(t)) <= 1) {
            return Judgement { ok: true, slip: true, ..Judgement::default() };
        }
    }
    Judgement::default()
}

/// Letter tiles placed against the word's letters: one wrong letter or two swapped is a slip.
pub fn tiles(placed: &[&str], target: &[&str]) -> Judgement {
    if placed == target {
        return Judgement { ok: true, ..Judgement::default() };
    }
    let a: Vec<char> = placed.concat().chars().collect();
    let t: Vec<char> = target.concat().chars().collect();
    if target.len() >= 3 && placed.len() == target.len() && edits(&a, &t) <= 1 {
        return Judgement { ok: true, slip: true, ..Judgement::default() };
    }
    Judgement::default()
}

/// Why fewer new words today than your setting.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Why {
    None,
    Done,
    Off,
    Backlog,
    Accuracy,
}

impl Why {
    pub fn as_str(self) -> &'static str {
        match self {
            Why::None => "",
            Why::Done => "done",
            Why::Off => "off",
            Why::Backlog => "backlog",
            Why::Accuracy => "accuracy",
        }
    }
}

/// How many new words today (Swift: `NewWordPlan.make`). Fewer while reviews wait beyond what you
/// usually do in a day, and fewer when you've been getting recent words wrong. A new word takes
/// about 5 answers on its first day.
pub fn new_today(setting: i64, introduced: i64, due: i64, answered_today: i64, capacity: Option<i64>, young: (i64, i64)) -> (i64, Why) {
    let left = (setting - introduced).max(0);
    if left == 0 {
        return (0, if setting > 0 { Why::Done } else { Why::Off });
    }
    let cap = capacity.unwrap_or((setting * 6).max(40));
    let (mut n, mut why) = (left, Why::None);
    if due > 0 {
        let room = (cap - answered_today - due).max(0) / 5;
        if room < n {
            n = room;
            why = Why::Backlog;
        }
    }
    let (yn, yok) = young;
    if yn >= 20 {
        let acc = yok as f64 / yn as f64;
        if acc < 0.6 {
            n = 0;
            why = Why::Accuracy;
        } else if acc < 0.75 && left / 2 < n {
            n = left / 2;
            why = Why::Accuracy;
        }
    }
    (n.max(0), why)
}

/// A usual practice day: the middle count of answers over the last 14 days you practised (at least 3).
pub fn capacity(counts: &[i64]) -> Option<i64> {
    let mut c: Vec<i64> = counts.iter().copied().filter(|&x| x > 0).collect();
    let skip = c.len().saturating_sub(14);
    c.drain(..skip);
    c.sort_unstable();
    if c.len() < 3 {
        None
    } else {
        Some(c[c.len() / 2])
    }
}
