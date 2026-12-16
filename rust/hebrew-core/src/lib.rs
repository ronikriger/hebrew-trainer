//! The Hebrew trainer's engine, in Rust.
//!
//! This is a line-for-line port of the Swift package `HebrewCore` (the iPhone app's engine), so
//! you can compare the two languages side by side. Each module names the Swift file it mirrors.
//!
//! | Rust module   | Swift file                    | What it does                                        |
//! |---------------|-------------------------------|-----------------------------------------------------|
//! | `fsrs`        | `FSRS.swift`                  | The memory formulas (FSRS-4.5)                      |
//! | `scheduler`   | `Scheduler.swift`             | When each word comes back                           |
//! | `word`        | `Models.swift`                | Words, cards, answers                               |
//! | `mastery`     | `Mastery.swift`               | Your rule: knew it, or 3 kinds × 3 days + use       |
//! | `word_list`   | `WordList.swift`              | The 4,000 most common words                         |
//! | `library`     | `LibraryOperations.swift` etc.| Reviewing, sorting, teaching order, numbers         |
//! | `spot_check`  | `SpotCheck.swift`             | Which words you sort as known get a quick check     |
//! | `store`       | `Store.swift`                 | Saving: progress only, answers appended             |
//! | `ways`        | `Ways.swift`                  | A memory for each way of knowing a word             |
//! | `judge`       | `Judge.swift`                 | Typos, spelling variants, new words per day         |
//!
//! Times are seconds since 1970 (`f64`), like `Date.timeIntervalSince1970` in Swift and
//! `Date.now() / 1000` in JavaScript. Rust's standard library has no time zones, so functions
//! that need "which day is it here" take the time zone's offset in seconds from the caller
//! (the phone knows it; on iOS `TimeZone.current.secondsFromGMT(for:)`).

pub mod fsrs;
pub mod judge;
pub mod library;
pub mod mastery;
pub mod scheduler;
pub mod spot_check;
pub mod store;
pub mod ways;
pub mod word;
pub mod word_list;

pub use library::{Library, MasteryStats, ReviewOutcome};
pub use mastery::{day_number, Mastery, MasteryCheck, MasteryState};
pub use scheduler::Scheduler;
pub use store::LibraryStore;
pub use ways::Ways;
pub use word::{CardState, Grade, Phase, QuestionKind, ReviewLog, Source, Word};
