//! The web app's engine (`web/src/core.js`) and this one must agree. `web/test/make_cases.js` runs
//! answers through the web engine and writes what it got into `web/test/cases.json`; these tests
//! replay the same answers in Rust. The Swift engine replays the same file (`WaysParityTests`).

use std::collections::HashMap;
use std::path::PathBuf;

use hebrew_core::fsrs::Parameters;
use hebrew_core::judge;
use hebrew_core::mastery::Side;
use hebrew_core::ways::{self, RecordEntry, Ways};
use hebrew_core::{Grade, Scheduler};
use serde_json::Value;

const DAY_MS: f64 = 86_400_000.0;

fn cases() -> Value {
    let p = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../web/test/cases.json");
    serde_json::from_slice(&std::fs::read(&p).expect("web/test/cases.json: run node web/test/make_cases.js")).unwrap()
}

fn nums(v: &Value) -> Vec<f64> {
    v.as_array().map(|a| a.iter().map(|x| x.as_f64().unwrap_or(f64::NAN)).collect()).unwrap_or_default()
}

fn ways_of(v: &Value) -> Ways {
    let card = |k: &str| ways::unpack(&nums(&v[k]));
    Ways { m: card("m"), c: card("c"), r: card("r") }
}

fn side(x: &str) -> Side {
    match x {
        "m" => Side::Meaning,
        "c" => Side::Context,
        _ => Side::Produce,
    }
}

fn check_card(got: &[f64], want: &Value, what: &str) {
    let w = nums(want);
    assert_eq!(got.len(), w.len(), "{what}: {got:?} vs {w:?}");
    for (i, (a, b)) in got.iter().zip(&w).enumerate() {
        let tol = if i == 1 || i == 2 { 2e-4 } else { 1.5 };
        assert!((a - b).abs() <= tol, "{what} field {i}: {got:?} vs {w:?}");
    }
}

fn check_ways(k: &Ways, want: &Value, what: &str) {
    let w = want.as_object().cloned().unwrap_or_default();
    let started: Vec<String> = k.started().iter().map(|s| s.letter().to_string()).collect();
    let mut want_keys: Vec<String> = w.keys().cloned().collect();
    want_keys.sort();
    let mut got_keys = started.clone();
    got_keys.sort();
    assert_eq!(got_keys, want_keys, "{what}: ways started");
    for x in started {
        check_card(&ways::pack(&k[side(&x)]), &w[&x], &format!("{what} way {x}"));
    }
}

#[test]
fn answers_in_each_way_match_the_web_engine() {
    let c = cases();
    let mut n = 0;
    for (si, s) in c["sequences"].as_array().unwrap().iter().enumerate() {
        let mut sched = Scheduler { retention: s["ret"].as_f64().unwrap_or(0.9), ..Scheduler::default() };
        sched.parameters = Parameters::from_web_fit(&s["P"]).expect("weights");
        let mut k = Ways::default();
        for (i, st) in s["steps"].as_array().unwrap().iter().enumerate() {
            let t = st["t"].as_f64().unwrap() / 1000.0;
            if let Some(days) = st["knew"].as_f64() {
                k = Ways::knew(&k, days, t);
                check_ways(&k, &st["after"], &format!("sequence {si} step {i} (knew)"));
                continue;
            }
            let way = side(st["x"].as_str().unwrap());
            let g = Grade::from_number(st["g"].as_u64().unwrap() as u8);
            k = sched.answer(&k, way, g, t, st["seed"].as_u64().unwrap());
            check_ways(&k, &st["after"], &format!("sequence {si} step {i}"));
            let tms = st["t"].as_f64().unwrap();
            let sod = (tms - tms % DAY_MS) / 1000.0;
            check_card(&ways::pack(&sched.summary(&k, sod)), &st["summary"], &format!("sequence {si} step {i} summary"));
            let pms = st["probe"].as_f64().unwrap();
            let due = sched.due_way(&k, pms / 1000.0, (pms - pms % DAY_MS) / 1000.0).map(|s| s.letter().to_string()).unwrap_or_default();
            assert_eq!(due, st["dueWay"].as_str().unwrap_or(""), "sequence {si} step {i} due way");
            let r = sched.recall(&k, pms / 1000.0);
            assert!((r - st["recall"].as_f64().unwrap()).abs() <= 2e-6, "sequence {si} step {i} recall {r}");
            n += 1;
        }
    }
    assert!(n > 2000, "only {n} answers");
}

#[test]
fn records_replay_like_the_web_engine() {
    let c = cases();
    let sched = Scheduler::default();
    for (i, r) in c["records"].as_array().unwrap().iter().enumerate() {
        let record: Vec<RecordEntry> = r["L"]
            .as_array()
            .unwrap()
            .iter()
            .map(|e| RecordEntry {
                t: e[0].as_i64().unwrap(),
                code: e[1].as_str().unwrap().chars().next().unwrap(),
                g: e[2].as_u64().unwrap() as u8,
                x: e[3].as_i64().unwrap_or(0),
            })
            .collect();
        let base_ways = ways_of(&r["LB"]["k"]);
        let base = r["LB"]["t"].as_i64().map(|t| (t, &base_ways));
        let mut pairs = 0;
        let k = ways::replay(&record, base, &sched, |_, _| pairs += 1);
        check_ways(&k, &r["replayed"], &format!("record {i}"));
        assert!(pairs > 0, "record {i} gave no review pairs");
    }
}

#[test]
fn typing_and_tiles_are_judged_like_the_web_engine() {
    let c = cases();
    for (i, j) in c["judge"].as_array().unwrap().iter().enumerate() {
        let spellings: Vec<&str> = j["spellings"].as_array().unwrap().iter().filter_map(Value::as_str).collect();
        // The other words in the list that the cases use (as in web/test/make_cases.js).
        let others: HashMap<String, String> =
            [("בית", "house"), ("ספר", "book"), ("שלום", "peace")].iter().map(|(k, v)| (judge::key(k), v.to_string())).collect();
        let got = judge::typed(j["typed"].as_str().unwrap(), &spellings, &others);
        let out = &j["out"];
        assert_eq!(got.ok, out["ok"].as_bool().unwrap_or(false), "judge {i}: {j}");
        assert_eq!(got.slip, out["slip"].as_bool().unwrap_or(false), "judge {i} slip: {j}");
        assert_eq!(got.variant.is_some(), out["variant"].is_string(), "judge {i} variant: {j}");
        assert_eq!(got.other.as_deref(), out["other"].as_str(), "judge {i} other: {j}");
    }
    for (i, j) in c["tiles"].as_array().unwrap().iter().enumerate() {
        let placed: Vec<&str> = j["placed"].as_array().unwrap().iter().filter_map(Value::as_str).collect();
        let target: Vec<&str> = j["target"].as_array().unwrap().iter().filter_map(Value::as_str).collect();
        let got = judge::tiles(&placed, &target);
        assert_eq!((got.ok, got.slip), (j["out"]["ok"].as_bool().unwrap_or(false), j["out"]["slip"].as_bool().unwrap_or(false)), "tiles {i}: {j}");
    }
}

#[test]
fn new_words_per_day_match_the_web_engine() {
    let c = cases();
    for (i, x) in c["newToday"].as_array().unwrap().iter().enumerate() {
        let a = &x["in"];
        let (n, why) = judge::new_today(
            a["setting"].as_i64().unwrap(),
            a["introduced"].as_i64().unwrap(),
            a["due"].as_i64().unwrap(),
            a["answeredToday"].as_i64().unwrap(),
            a["capacity"].as_i64(),
            (a["young"]["n"].as_i64().unwrap(), a["young"]["ok"].as_i64().unwrap()),
        );
        assert_eq!((n, why.as_str()), (x["out"]["n"].as_i64().unwrap(), x["out"]["why"].as_str().unwrap_or("")), "newToday {i}: {x}");
    }
    for x in c["capacity"].as_array().unwrap() {
        let counts: Vec<i64> = x["counts"].as_array().unwrap().iter().map(|v| v.as_i64().unwrap()).collect();
        assert_eq!(judge::capacity(&counts), x["out"].as_i64(), "capacity {x}");
    }
}
