//! The Rust engine must give exactly the answers the Swift engine gives.
//!
//! Both replay `fixtures/scenario.json` (40 days, about 1,000 answers). The Swift test
//! `ParityTests.testWriteSwiftResults` wrote what Swift got into `fixtures/swift_steps.json` and a
//! save into `fixtures/swift_save/`. These tests replay the same answers in Rust and compare every
//! step, open the Swift save, and write `fixtures/rust_save/` for Swift to open in turn.

use std::path::PathBuf;

use hebrew_core::{Grade, Library, LibraryStore, QuestionKind, Scheduler};
use hebrew_core::word::Surface;
use serde::Deserialize;
use serde_json::Value;

#[derive(Deserialize)]
struct Step {
    op: String,
    id: String,
    t: Option<f64>,
    grade: Option<u8>,
    correct: Option<bool>,
    kind: Option<QuestionKind>,
    hinted: Option<bool>,
    #[serde(rename = "use")]
    use_it: Option<bool>,
    seconds: Option<f64>,
}

#[derive(Deserialize)]
struct Scenario {
    steps: Vec<Step>,
}

fn fixtures() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures")
}

fn read_json(name: &str) -> Value {
    serde_json::from_slice(&std::fs::read(fixtures().join(name)).unwrap()).unwrap()
}

/// Replays the scenario. Returns one record per answer, with the same fields Swift wrote.
fn replay(lib: &mut Library) -> Vec<Value> {
    let scenario: Scenario = serde_json::from_slice(&std::fs::read(fixtures().join("scenario.json")).unwrap()).unwrap();
    let scheduler = Scheduler::default();
    let mut out = Vec::new();
    for s in scenario.steps {
        match s.op.as_str() {
            "knew" => lib.mark_knew(&s.id, s.t.unwrap()),
            "toLearn" => lib.mark_to_learn(&s.id),
            _ => {
                let o = lib
                    .review(
                        &s.id,
                        Grade::from_number(s.grade.unwrap()),
                        s.correct.unwrap(),
                        s.kind,
                        Surface::Session,
                        s.seconds,
                        s.t.unwrap(),
                        0, // UTC, like the Swift test
                        &scheduler,
                        s.hinted.unwrap(),
                        s.use_it.unwrap(),
                    )
                    .unwrap();
                let w = lib.word(&s.id).unwrap();
                let c = &w.card;
                out.push(serde_json::json!({
                    "id": s.id, "phase": c.phase, "step": c.step, "stability": c.stability,
                    "difficulty": c.difficulty, "due": c.due, "reps": c.reps, "lapses": c.lapses,
                    "checks": w.mastery.checks.len(), "usedOn": w.mastery.used_on.unwrap_or(-1),
                    "ways": w.mastery.check_count(), "week": w.mastery.spans_week(),
                    "blocked": w.mastery.blocked.as_ref().map(|b| format!("{}{}", b.day, b.sides)).unwrap_or_default(),
                    "gained": o.gained.map(|s| s.letter().to_string()).unwrap_or_default(),
                    "wiped": o.wiped.map(|s| s.letter().to_string()).unwrap_or_default(),
                    "mastered": w.mastery.is_mastered(), "knew": w.mastery.knew(),
                    "becameMastered": o.became_mastered, "slipped": o.slipped,
                }));
            }
        }
    }
    out
}

fn stats_json(lib: &Library) -> Value {
    let g = lib.mastery_stats();
    serde_json::json!({
        "top": g.top, "mastered": g.mastered, "knew": g.knew, "learning": g.learning, "unsorted": g.unsorted,
        "toLearn": g.to_learn, "own": g.own, "ownMastered": g.own_mastered, "almost": g.almost,
    })
}

fn close(a: f64, b: f64) -> bool {
    (a - b).abs() <= 1e-9 * a.abs().max(b.abs()).max(1.0)
}

#[test]
fn every_answer_matches_swift() {
    let swift = read_json("swift_steps.json");
    let mut lib = Library::new();
    lib.merge_word_list();
    let ours = replay(&mut lib);
    let theirs = swift["steps"].as_array().unwrap();
    assert_eq!(ours.len(), theirs.len());
    for (n, (a, b)) in ours.iter().zip(theirs).enumerate() {
        for key in ["id", "phase", "step", "reps", "lapses", "checks", "usedOn", "ways", "week", "blocked", "gained", "wiped", "mastered", "knew", "becameMastered", "slipped"] {
            assert_eq!(a[key], b[key], "answer {n} ({}), field {key}", a["id"]);
        }
        for key in ["stability", "difficulty", "due"] {
            let (x, y) = (a[key].as_f64().unwrap(), b[key].as_f64().unwrap());
            // Before a word is answered its due date is "the far past"; the two languages write
            // that as slightly different dates, so any two dates before year 100 count as equal.
            let never = |v: f64| key == "due" && v < -6.0e10;
            assert!(close(x, y) || (never(x) && never(y)), "answer {n} ({}), {key}: rust {x} swift {y}", a["id"]);
        }
    }
    let f = &swift["final"];
    assert_eq!(stats_json(&lib), f["stats"]);
    assert_eq!(lib.logs.len() as u64, f["logs"].as_u64().unwrap());
    assert_eq!(lib.practised_days(0) as u64, f["practisedDays"].as_u64().unwrap());
    let queue: Vec<&str> = lib.sort_queue().into_iter().take(40).collect();
    assert_eq!(serde_json::json!(queue), f["sortQueue"]);
    let order: Vec<&str> = lib.new_words_in_order().into_iter().take(40).map(|w| w.id.as_str()).collect();
    assert_eq!(serde_json::json!(order), f["newOrder"]);
}

#[test]
fn opens_the_swift_save_and_writes_one_swift_can_open() {
    let swift = read_json("swift_steps.json");
    let mut store = LibraryStore::new(fixtures().join("swift_save"));
    let lib = store.load().clone();
    assert_eq!(lib.words.len(), 4000);
    assert_eq!(stats_json(&lib), swift["final"]["stats"]);
    assert_eq!(lib.logs.len() as u64, swift["final"]["logs"].as_u64().unwrap());

    // Our own replay, saved by Rust, for `ParityTests.testOpensRustSave` on the Swift side.
    let mut ours = Library::new();
    ours.merge_word_list();
    replay(&mut ours);
    // Same progress as the Swift save, word for word.
    for w in ours.words.iter().filter(|w| w.card.reps > 0) {
        let s = lib.word(&w.id).unwrap();
        // The save keeps mastery dates to the second.
        let round = |m: &hebrew_core::Mastery| {
            let mut m = m.clone();
            m.knew_at = m.knew_at.map(f64::round);
            m.mastered_at = m.mastered_at.map(f64::round);
            m
        };
        assert_eq!(round(&w.mastery), round(&s.mastery), "{}", w.id);
        assert!(close(w.card.due, s.card.due) && w.card.phase == s.card.phase, "{}", w.id);
    }
    let dir = fixtures().join("rust_save");
    let _ = std::fs::remove_dir_all(&dir);
    LibraryStore::new(&dir).save(ours).unwrap();
}
