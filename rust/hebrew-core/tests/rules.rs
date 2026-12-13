//! Your mastery rule, in Rust: "either I say I already knew it, or I get it right 3 times in
//! different questions and on 3 separate days, and use it in context correctly".
//! The same cases as the Swift `MasteryTests`.

use hebrew_core::word::Surface;
use hebrew_core::{day_number, Grade, Library, LibraryStore, Phase, QuestionKind, Scheduler};
use QuestionKind::*;

const DAY: f64 = 86_400.0;
const T0: f64 = 1_765_000_000.0; // 6 Dec 2025, about 05:46 UTC

fn library() -> Library {
    let mut lib = Library::new();
    lib.merge_word_list();
    lib
}

/// One answer at 10:00 UTC on day `d` after T0.
fn answer(lib: &mut Library, id: &str, d: f64, kind: QuestionKind, correct: bool) -> hebrew_core::ReviewOutcome {
    let grade = if correct { Grade::Good } else { Grade::Again };
    lib.review(id, grade, correct, Some(kind), Surface::Session, Some(3.0), T0 + d * DAY + 15_000.0, 0, &Scheduler::default(), false, false)
        .unwrap()
}

#[test]
fn three_kinds_on_three_days_plus_use_masters_a_word() {
    let mut lib = library();
    answer(&mut lib, "t1", 0.0, Recognize, true);
    answer(&mut lib, "t1", 1.0, Listen, true);
    let o = answer(&mut lib, "t1", 2.0, Build, true);
    assert!(!o.became_mastered, "not used in context yet");
    let o = answer(&mut lib, "t1", 3.0, Context, true);
    assert!(o.became_mastered);
    assert!(lib.word("t1").unwrap().mastery.is_mastered());
}

#[test]
fn the_same_day_or_the_same_kind_does_not_count_twice() {
    let mut lib = library();
    for k in [Recognize, Listen, Build, Context] {
        answer(&mut lib, "t2", 0.0, k, true); // one day only
    }
    assert!(!lib.word("t2").unwrap().mastery.is_mastered());
    for d in 1..4 {
        answer(&mut lib, "t3", d as f64, Recognize, true); // one kind only
    }
    answer(&mut lib, "t3", 4.0, Context, true);
    assert!(!lib.word("t3").unwrap().mastery.is_mastered());
}

#[test]
fn a_hint_or_a_wrong_answer_is_not_a_check() {
    let mut lib = library();
    let s = Scheduler::default();
    lib.review("t4", Grade::Good, true, Some(Recognize), Surface::Session, None, T0, 0, &s, true, false);
    answer(&mut lib, "t4", 1.0, Listen, false);
    assert_eq!(lib.word("t4").unwrap().mastery.check_count(), 0);
}

#[test]
fn i_knew_it_masters_at_once_and_a_miss_takes_it_back() {
    let mut lib = library();
    lib.mark_knew("t5", T0);
    let w = lib.word("t5").unwrap();
    assert!(w.mastery.is_mastered() && w.card.phase == Phase::Review);
    assert!(w.card.due >= T0 + 30.0 * DAY, "comes back months later for a check");
    let due_day = (w.card.due - T0) / DAY;
    let o = answer(&mut lib, "t5", due_day, Recognize, false);
    assert!(o.slipped);
    assert!(!lib.word("t5").unwrap().mastery.is_mastered());
}

#[test]
fn sorting_takes_words_out_of_the_queue_in_frequency_order() {
    let mut lib = library();
    assert_eq!(&lib.sort_queue()[..3], &["t1", "t2", "t3"]);
    lib.mark_knew("t1", T0);
    lib.mark_to_learn("t2");
    assert_eq!(lib.sort_queue()[0], "t3");
    assert_eq!(lib.new_words_in_order()[0].id, "t2");
    let g = lib.mastery_stats();
    assert_eq!((g.top, g.knew, g.to_learn, g.unsorted), (4000, 1, 1, 3998));
}

#[test]
fn days_follow_the_local_clock() {
    // 23:30 UTC on 6 Dec is already 01:30 on 7 Dec in Israel (UTC+2): a new day there.
    let t = 1_765_063_800.0;
    assert_eq!(day_number(t, 2 * 3600), day_number(t, 0) + 1);
}

#[test]
fn saves_survive_a_restart_and_a_cut_off_line() {
    let dir = std::env::temp_dir().join(format!("hebrew-rules-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut store = LibraryStore::new(&dir);
    store.update(|l| answer(l, "t7", 0.0, Recognize, true)).unwrap();
    store.update(|l| answer(l, "t7", 1.0, Listen, true)).unwrap();
    // The phone died halfway through writing an answer.
    use std::io::Write;
    std::fs::OpenOptions::new().append(true).open(&store.logs_path).unwrap().write_all(b"{\"w\":\"t7\",\"t\":17").unwrap();
    let mut again = LibraryStore::new(&dir);
    let lib = again.load();
    assert_eq!(lib.logs.len(), 2);
    assert_eq!(lib.word("t7").unwrap().mastery.check_count(), 2);
    assert_eq!(lib.words.len(), 4000);
    // A file that can't be read is kept aside, never overwritten.
    std::fs::write(&again.path, b"{ not json").unwrap();
    let mut third = LibraryStore::new(&dir);
    assert_eq!(third.load().word("t7").unwrap().card.reps, 0);
    assert_eq!(third.unreadable_copies().len(), 1);
    let _ = std::fs::remove_dir_all(&dir);
}
