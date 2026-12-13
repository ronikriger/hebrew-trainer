//! The same timings as the Swift `SpeedTests`, so the two engines can be compared.
//!
//!     cargo run --release --example bench
//!
//! Swift:  cd Packages/HebrewCore && swift test -c release --filter SpeedTests

use std::hint::black_box;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use hebrew_core::mastery::CHECK_KINDS;
use hebrew_core::scheduler::SplitMix64;
use hebrew_core::word::Surface;
use hebrew_core::{word_list, Grade, Library, LibraryStore, QuestionKind, Scheduler};

fn ms(label: &str, n: u32, mut body: impl FnMut()) -> f64 {
    let start = Instant::now();
    for _ in 0..n {
        body();
    }
    let each = start.elapsed().as_secs_f64() * 1000.0 / n as f64;
    println!("SPEED {label:<44} {each:8.3} ms");
    each
}

fn main() {
    let dir = std::env::temp_dir().join(format!("hebrew-bench-{}", std::process::id()));
    let mut store = LibraryStore::new(&dir);
    let scheduler = Scheduler::default();
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs_f64();
    let tz = 0;

    ms("first list load (parse 4,000 words)", 1, || {
        black_box(word_list::list());
    });
    let mut lib = Library::new();
    ms("merge list into a library", 20, || {
        let mut l = Library::new();
        l.merge_word_list();
        lib = l;
    });

    // A learner a few months in: 600 words started, 1,200 sorted as known.
    let mut rng = SplitMix64::new(3);
    for r in 1..=1200 {
        lib.mark_knew(&format!("t{r}"), now - r as f64 * 3600.0);
    }
    for r in 1201..=1800 {
        for d in 0..4 {
            let kind = CHECK_KINDS[rng.below(CHECK_KINDS.len() as u64) as usize];
            let t = now - (40 - d * 9) as f64 * 86_400.0;
            lib.review(&format!("t{r}"), Grade::Good, true, Some(kind), Surface::Session, Some(3.0), t, tz, &scheduler, false, false);
        }
    }
    store.save(lib.clone()).unwrap();
    let size = std::fs::metadata(&store.path).map(|m| m.len()).unwrap_or(0);
    println!("SPEED save file size {} KB, {} log entries", size / 1024, lib.logs.len());

    ms("open: load + merge from disk", 10, || {
        black_box(store.load());
    });
    ms("cold open (app just launched)", 5, || {
        black_box(LibraryStore::new(&dir).load().words.len());
    });
    ms("save to disk", 10, || store.save(lib.clone()).unwrap());
    ms("answer: load, review, save (store.update)", 10, || {
        store
            .update(|l| l.review("t1500", Grade::Good, true, Some(QuestionKind::Recognize), Surface::Session, Some(2.0), now, tz, &scheduler, false, false))
            .unwrap();
    });
    ms("mastery numbers", 10, || {
        black_box(lib.mastery_stats());
    });
    ms("sort queue", 10, || {
        black_box(lib.sort_queue());
    });
    ms("new words in order", 10, || {
        black_box(lib.new_words_in_order());
    });
    ms("due words, most at risk first", 10, || {
        black_box(lib.due_words(now + 30.0 * 86_400.0, &scheduler));
    });
    ms("answer in memory (review)", 200, || {
        lib.review("t1600", Grade::Good, true, Some(QuestionKind::Recognize), Surface::Session, Some(2.0), now, tz, &scheduler, false, false);
    });
    ms("sort tap: mark known", 200, || {
        let id = format!("t{}", 2000 + rng.below(1000));
        lib.mark_knew(&id, now);
    });
    ms("find a word by id", 2000, || {
        black_box(lib.word("t3999"));
        let id = lib.words[5].id.clone();
        black_box(lib.word(&id));
    });
    let _ = std::fs::remove_dir_all(&dir);
}
