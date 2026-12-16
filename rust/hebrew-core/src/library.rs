//! The whole saved document and what you do with it: reviewing, sorting, teaching order, numbers.
//! Mirrors `Models.swift` (Library), `LibraryOperations.swift`, `Mastery.swift` and `Stats.swift`.

use std::collections::{BTreeMap, HashMap, HashSet};

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

use crate::mastery::{day_number, side_of, Mastery, MasteryCheck, MasteryState, Side, MAX_CHECKS};
use crate::scheduler::{stable_seed, Scheduler, SplitMix64, DAY};
use crate::word::{CardState, Grade, Phase, QuestionKind, ReviewLog, Source, Surface, Word};
use crate::ways::Ways;
use crate::word_list;

/// The start of the day `t` falls in, for a time zone `tz_offset` seconds from UTC.
pub fn start_of_day(t: f64, tz_offset: i32) -> f64 {
    let local = t + tz_offset as f64;
    local - local.rem_euclid(DAY) - tz_offset as f64
}

pub const MAX_LOGS: usize = 20_000;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Settings {
    #[serde(default = "ten")]
    pub new_words_per_day: u32,
    #[serde(default = "ninety")]
    pub desired_retention: f64,
    /// Situation packs you turned on, in the order their phrases are taught.
    #[serde(default)]
    pub enabled_packs: Vec<String>,
    /// Every other setting the app has, kept as it is so saving never drops one.
    #[serde(flatten)]
    pub other: Map<String, Value>,
}

fn one() -> u32 {
    1
}
fn ten() -> u32 {
    10
}
fn ninety() -> f64 {
    0.9
}

impl Default for Settings {
    fn default() -> Self {
        Settings { new_words_per_day: 10, desired_retention: 0.9, enabled_packs: Vec::new(), other: Map::new() }
    }
}

/// Swift: `struct Library`. `#[serde(flatten)] other` keeps the fields this crate doesn't use
/// (missions, version…) so a file written by the app comes back out unchanged.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Library {
    /// Swift's decoder needs `version` and `missions` in every file, so they're always written.
    #[serde(default = "one")]
    pub version: u32,
    #[serde(default)]
    pub words: Vec<Word>,
    #[serde(default)]
    pub logs: Vec<ReviewLog>,
    #[serde(default)]
    pub settings: Settings,
    /// "2026-12-11" -> new words introduced that day. A `BTreeMap` keeps the days in order, so
    /// the same library always saves to the same bytes.
    #[serde(default)]
    pub new_introduced: BTreeMap<String, u32>,
    /// Today's real-life missions. Only the app uses them; kept as they are.
    #[serde(default)]
    pub missions: Vec<Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub missions_day: Option<String>,
    #[serde(flatten)]
    pub other: Map<String, Value>,
    /// Word id -> position in `words`. Not saved: rebuilt on load. Swift scans the array
    /// (with a shortcut for list words); a hash map makes every lookup O(1).
    #[serde(skip)]
    index: HashMap<String, usize>,
}

#[derive(Clone, Debug)]
pub struct ReviewOutcome {
    pub card: CardState,
    pub became_mastered: bool,
    pub slipped: bool,
    /// The way of knowing this answer showed for the first time.
    pub gained: Option<Side>,
    /// The way a miss wiped.
    pub wiped: Option<Side>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct MasteryStats {
    pub top: usize,
    pub mastered: usize,
    pub knew: usize,
    pub learning: usize,
    pub unsorted: usize,
    pub to_learn: usize,
    pub own: usize,
    pub own_mastered: usize,
    pub almost: usize,
}

impl MasteryStats {
    pub fn done(&self) -> usize {
        self.mastered + self.knew
    }
}

pub fn mastery_state(w: &Word) -> MasteryState {
    if w.mastery.knew() {
        MasteryState::Knew
    } else if w.mastery.is_mastered() {
        MasteryState::Mastered
    } else if w.card.phase == Phase::New {
        MasteryState::New
    } else {
        MasteryState::Learning
    }
}

/// "2026-12-11" for a day number (days since 1 Jan 2024), without a date library:
/// Howard Hinnant's days-to-civil algorithm.
pub fn day_key(day: i32) -> String {
    let z = day as i64 + crate::mastery::EPOCH_DAY + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!("{y:04}-{m:02}-{d:02}")
}

impl Default for Library {
    fn default() -> Self {
        Library {
            version: 1,
            words: Vec::new(),
            logs: Vec::new(),
            settings: Settings::default(),
            new_introduced: BTreeMap::new(),
            missions: Vec::new(),
            missions_day: None,
            other: Map::new(),
            index: HashMap::new(),
        }
    }
}

impl Library {
    pub fn new() -> Library {
        Library::default()
    }

    /// Rebuilds the id index. Call after changing `words` directly.
    pub fn reindex(&mut self) {
        self.index = self.words.iter().enumerate().map(|(i, w)| (w.id.clone(), i)).collect();
    }

    pub fn index_of(&self, id: &str) -> Option<usize> {
        match self.index.get(id) {
            Some(&i) if self.words.get(i).map(|w| w.id == id).unwrap_or(false) => Some(i),
            _ => self.words.iter().position(|w| w.id == id),
        }
    }

    pub fn word(&self, id: &str) -> Option<&Word> {
        self.index_of(id).map(|i| &self.words[i])
    }

    // MARK: the list

    /// Adds the list words the library doesn't have. A word of yours with the same spelling takes
    /// the list word's place and rank instead, so nothing is taught twice.
    pub fn merge_word_list(&mut self) {
        let list = word_list::list();
        self.fill_list_words();
        let ids: HashSet<&str> = self.words.iter().map(|w| w.id.as_str()).collect();
        let mut ranks_taken: HashSet<u32> = self.words.iter().filter_map(|w| w.rank).collect();
        let mut unranked: HashMap<String, usize> = HashMap::new();
        for (i, w) in self.words.iter().enumerate() {
            if w.rank.is_none() && w.source != Source::List {
                unranked.entry(w.key()).or_insert(i);
            }
        }
        let mut adopt: Vec<(usize, usize)> = Vec::new();
        let mut add: Vec<usize> = Vec::new();
        for (n, lw) in list.words.iter().enumerate() {
            let rank = n as u32 + 1;
            if ids.contains(lw.id.as_str()) || ranks_taken.contains(&rank) {
                continue;
            }
            if !unranked.is_empty() {
                if let Some(i) = unranked.remove(&list.keys[n]) {
                    adopt.push((i, n));
                    ranks_taken.insert(rank);
                    continue;
                }
            }
            add.push(n);
            ranks_taken.insert(rank);
        }
        drop(ids);
        for (i, n) in adopt {
            let lw = &list.words[n];
            let w = &mut self.words[i];
            w.rank = lw.rank;
            if w.pos.is_empty() {
                w.pos = lw.pos.clone();
            }
            if w.transliteration.is_empty() {
                w.transliteration = lw.transliteration.clone();
            }
            for ex in &lw.examples {
                if !w.examples.iter().any(|e| e.hebrew == ex.hebrew) {
                    w.examples.push(ex.clone());
                }
            }
        }
        self.words.reserve(add.len());
        for n in add {
            self.words.push(list.words[n].clone());
        }
        self.reindex();
    }

    /// Puts back what `compacted_for_saving` left out of saved list words.
    fn fill_list_words(&mut self) {
        for w in self.words.iter_mut().filter(|w| w.source == Source::List) {
            let Some(p) = w.rank.and_then(word_list::pristine) else { continue };
            if w.examples.is_empty() {
                w.examples = p.examples.clone();
            }
            if w.notes.is_empty() {
                w.notes = p.notes.clone();
            }
            if w.pos.is_empty() {
                w.pos = p.pos.clone();
            }
            if w.transliteration.is_empty() {
                w.transliteration = p.transliteration.clone();
            }
            if w.plain.is_none() {
                w.plain = p.plain.clone();
            }
        }
    }

    /// The library as it's saved: untouched list words left out, started ones as progress only.
    pub fn compacted_for_saving(&self) -> Library {
        let mut words = Vec::with_capacity(self.words.len() / 4);
        for w in &self.words {
            let pristine = if w.source == Source::List { w.rank.and_then(word_list::pristine) } else { None };
            let Some(p) = pristine else {
                words.push(w.clone());
                continue;
            };
            // Most list words are untouched: check the cheap fields before comparing everything.
            if w.card.reps == 0 && w.card.phase == Phase::New && !w.suspended && w.mastery.is_empty() && w == p {
                continue;
            }
            let mut slim = w.clone();
            if slim.examples == p.examples {
                slim.examples.clear();
            }
            if slim.notes == p.notes {
                slim.notes.clear();
            }
            if slim.pos == p.pos {
                slim.pos.clear();
            }
            if slim.transliteration == p.transliteration {
                slim.transliteration.clear();
            }
            if slim.plain == p.plain {
                slim.plain = None;
            }
            words.push(slim);
        }
        Library {
            version: self.version,
            words,
            logs: Vec::new(),
            settings: self.settings.clone(),
            new_introduced: self.new_introduced.clone(),
            missions: self.missions.clone(),
            missions_day: self.missions_day.clone(),
            other: self.other.clone(),
            index: HashMap::new(),
        }
    }

    // MARK: reviewing

    /// Applies one answer: schedules the word, logs it, and moves it towards mastery.
    /// A right answer without a hint is a check for its kind on that day, unless its way is blocked
    /// that day (missed today, or the day you met the word). A miss wipes that way's checks.
    /// Your own sentence or `use_it` (a real-life mission) counts as using it.
    #[allow(clippy::too_many_arguments)]
    pub fn review(
        &mut self,
        id: &str,
        grade: Grade,
        correct: bool,
        kind: Option<QuestionKind>,
        surface: Surface,
        seconds: Option<f64>,
        now: f64,
        tz_offset: i32,
        scheduler: &Scheduler,
        hinted: bool,
        use_it: bool,
    ) -> Option<ReviewOutcome> {
        let i = self.index_of(id)?;
        let before = self.words[i].card.clone();
        let was_mastered = self.words[i].mastery.is_mastered();
        let day = day_number(now, tz_offset);
        // The answer changes the memory of the way it tested (a self-report from a widget or a
        // notification: the meaning). Your own sentence and real-life use don't move the schedule.
        let way: Option<Side> = if kind == Some(QuestionKind::Sentence) || use_it { None } else { kind.map_or(Some(Side::Meaning), side_of) };
        let ways_before = self.words[i].current_ways();
        let mut card = before.clone();
        if let Some(way) = way {
            let seed = stable_seed(&format!("{id}{}", way.letter())).wrapping_add(ways_before[way].reps as u64);
            let ways = scheduler.answer(&ways_before, way, grade, now, seed);
            card = scheduler.summary(&ways, start_of_day(now, tz_offset));
            self.words[i].ways = ways;
            if ways_before.m.phase == Phase::New {
                *self.new_introduced.entry(day_key(day)).or_insert(0) += 1;
            }
        }
        self.logs.push(ReviewLog {
            word_id: id.to_string(),
            date: now,
            grade,
            correct,
            kind,
            surface,
            seconds,
            phase_before: before.phase,
        });
        if self.logs.len() > MAX_LOGS {
            self.logs.drain(..self.logs.len() - MAX_LOGS + 2_000);
        }

        let w = &mut self.words[i];
        w.card = card;
        let m = &mut w.mastery;
        let mut slipped = false;
        let mut wiped = None;
        let side = kind.and_then(side_of);
        let sides_before = m.sides();
        let learning = m.mastered_at.is_none() && !m.knew();
        // The day you meet a word, you've just seen the answer: that day's answers don't count yet.
        if before.phase == Phase::New && learning {
            m.block("mcr", day);
        }
        if correct && !hinted {
            if let (Some(k), Some(s)) = (kind, side) {
                if !m.is_blocked(s, day) && !m.checks.iter().any(|c| c.day == day && c.kind == k) {
                    m.checks.push(MasteryCheck { day, kind: k });
                    if m.checks.len() > MAX_CHECKS {
                        let extra = m.checks.len() - MAX_CHECKS;
                        m.checks.drain(..extra);
                    }
                }
            }
            if (kind == Some(QuestionKind::Sentence) || use_it) && m.used_on.is_none() {
                m.used_on = Some(day);
            }
            if matches!(m.slipped_on, Some(s) if day > s) {
                m.slipped_on = None;
            }
        } else if !correct {
            // A miss shows this way isn't solid yet: its earlier right answers stop counting, and so do more today.
            if let (Some(s), true) = (side, learning) {
                if m.checks.iter().any(|c| side_of(c.kind) == Some(s)) {
                    m.checks.retain(|c| side_of(c.kind) != Some(s));
                    wiped = Some(s);
                }
                m.block(&s.letter().to_string(), day);
            }
            if before.phase == Phase::Review {
                if m.knew() {
                    m.knew_at = None;
                    m.mastered_at = None;
                    slipped = true;
                } else if m.mastered_at.is_some() && m.slipped_on.is_none() {
                    m.slipped_on = Some(day);
                    slipped = true;
                }
            }
        }
        let gained = side.filter(|s| !sides_before.contains(s) && m.sides().contains(s));
        m.sorted_unknown = m.sorted_unknown && w.card.phase == Phase::New;
        m.update(now);
        Some(ReviewOutcome { card: w.card.clone(), became_mastered: !was_mastered && w.mastery.is_mastered(), slipped, gained, wiped })
    }

    /// Remembers that you mixed up two words. Both remember it (the other only once you've started
    /// it), so each brings the other back as a wrong option.
    pub fn note_confusion(&mut self, id: &str, other: &str) {
        if id == other {
            return;
        }
        let (Some(i), Some(j)) = (self.index_of(id), self.index_of(other)) else { return };
        fn push(list: &mut Vec<String>, id: &str) {
            list.retain(|x| x != id);
            list.insert(0, id.to_string());
            list.truncate(4);
        }
        push(&mut self.words[i].mastery.confused_with, other);
        if self.words[j].card.phase != Phase::New {
            push(&mut self.words[j].mastery.confused_with, id);
        }
    }

    // MARK: sorting

    /// "I already knew it": mastered now. A third come back within months for a check, the rest later.
    pub fn mark_knew(&mut self, id: &str, now: f64) {
        let Some(i) = self.index_of(id) else { return };
        let mut rng = SplitMix64::new(stable_seed(id).wrapping_add(now as u64));
        let soon = rng.below(3) == 0;
        let days = if soon { 30 + rng.below(90) } else { 180 + rng.below(360) } as f64;
        let w = &mut self.words[i];
        w.ways = Ways::knew(&w.current_ways(), days, now);
        w.card = Scheduler::default().summary(&w.ways, start_of_day(now, 0));
        w.mastery.knew_at = Some(now);
        w.mastery.slipped_on = None;
        w.mastery.sorted_unknown = false;
        w.mastery.update(now);
    }

    /// Sorted as "don't know": it goes into the lessons in order.
    pub fn mark_to_learn(&mut self, id: &str) {
        if let Some(i) = self.index_of(id) {
            self.words[i].mastery.sorted_unknown = true;
        }
    }

    /// Words to sort, most common first.
    pub fn sort_queue(&self) -> Vec<&str> {
        let mut q: Vec<&Word> = self
            .words
            .iter()
            .filter(|w| w.rank.is_some() && !w.suspended && w.card.phase == Phase::New && !w.mastery.sorted_unknown && !w.mastery.knew())
            .collect();
        q.sort_unstable_by_key(|w| w.rank);
        q.into_iter().map(|w| w.id.as_str()).collect()
    }

    /// A word's progress, to undo a sort.
    pub fn snapshot(&self, id: &str) -> Option<(CardState, Mastery)> {
        self.word(id).map(|w| (w.card.clone(), w.mastery.clone()))
    }

    pub fn restore(&mut self, id: &str, snap: (CardState, Mastery)) {
        if let Some(i) = self.index_of(id) {
            self.words[i].card = snap.0;
            self.words[i].mastery = snap.1;
        }
    }

    // MARK: what to study

    /// New words in teaching order: your own first (newest first), then the 4,000 by frequency,
    /// with one situation phrase after every four.
    ///
    /// Swift filters the words three times and sorts each list; here one pass splits them.
    pub fn new_words_in_order(&self) -> Vec<&Word> {
        let fresh = self.words.iter().filter(|w| !w.suspended && w.card.phase == Phase::New && !w.mastery.knew());
        let (mut own, mut ranked, mut phrases) = (Vec::new(), Vec::new(), Vec::new());
        for w in fresh {
            if w.is_own() {
                own.push(w);
            } else if w.rank.is_some() {
                ranked.push(w);
            } else {
                phrases.push(w);
            }
        }
        own.sort_by(|a, b| b.added_at.total_cmp(&a.added_at));
        ranked.sort_unstable_by_key(|w| w.rank);
        // Phrases from the situations you turned on, in the order you turned them on.
        let packs = &self.settings.enabled_packs;
        phrases.sort_by_key(|w| w.pack.as_ref().and_then(|p| packs.iter().position(|x| x == p)).unwrap_or(usize::MAX));
        let mut out = own;
        out.reserve(ranked.len() + phrases.len());
        let mut p = phrases.into_iter();
        for (n, w) in ranked.into_iter().enumerate() {
            out.push(w);
            if n % 4 == 3 {
                if let Some(x) = p.next() {
                    out.push(x);
                }
            }
        }
        out.extend(p);
        out
    }

    /// Due words: day-one steps first, then the words closest to being forgotten.
    pub fn due_words(&self, now: f64, scheduler: &Scheduler) -> Vec<&Word> {
        let mut due: Vec<(&Word, bool, f64)> = self
            .words
            .iter()
            .filter(|w| !w.suspended && w.card.is_due(now))
            .map(|w| {
                let step = matches!(w.card.phase, Phase::Learning | Phase::Relearning);
                (w, step, if step { w.card.due } else { scheduler.retrievability(&w.card, now) })
            })
            .collect();
        // Work out each word's recall once, then sort (Swift works it out inside the comparison).
        due.sort_by(|a, b| b.1.cmp(&a.1).then(a.2.total_cmp(&b.2)));
        due.into_iter().map(|x| x.0).collect()
    }

    // MARK: numbers

    pub fn mastery_stats(&self) -> MasteryStats {
        let mut g = MasteryStats::default();
        for w in &self.words {
            if w.suspended && w.card.phase == Phase::New {
                continue;
            }
            let st = mastery_state(w);
            if w.rank.is_some() {
                g.top += 1;
                match st {
                    MasteryState::Mastered => g.mastered += 1,
                    MasteryState::Knew => g.knew += 1,
                    MasteryState::Learning => g.learning += 1,
                    MasteryState::New if w.mastery.sorted_unknown => g.to_learn += 1,
                    MasteryState::New => g.unsorted += 1,
                }
            } else if w.is_own() {
                g.own += 1;
                if w.mastery.is_mastered() {
                    g.own_mastered += 1;
                }
            }
            if st == MasteryState::Learning && !w.suspended && w.mastery.check_count() >= 2 {
                g.almost += 1;
            }
        }
        g
    }

    /// Days on which you answered at least one question.
    pub fn practised_days(&self, tz_offset: i32) -> usize {
        self.logs.iter().map(|l| day_number(l.date, tz_offset)).collect::<HashSet<_>>().len()
    }
}
