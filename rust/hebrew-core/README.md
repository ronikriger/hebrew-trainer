# hebrew-core in Rust

The Hebrew trainer's engine, rewritten in Rust from the Swift package
[`Packages/HebrewCore`](../../Packages/HebrewCore). It has the same rules and the same formulas,
and reads and writes the same save files, so you can compare the two languages file by file.

| Rust | Swift | What it does |
|---|---|---|
| [`src/fsrs.rs`](src/fsrs.rs) | `FSRS.swift` | The memory formulas (FSRS-4.5) |
| [`src/scheduler.rs`](src/scheduler.rs) | `Scheduler.swift` | When each word comes back |
| [`src/word.rs`](src/word.rs) | `Models.swift` | Words, cards, answers |
| [`src/mastery.rs`](src/mastery.rs) | `Mastery.swift` | Your rule: knew it, or 3 kinds on 3 days, plus using the word |
| [`src/word_list.rs`](src/word_list.rs) | `WordList.swift` | The 4,000 most common words |
| [`src/library.rs`](src/library.rs) | `LibraryOperations.swift`, `Mastery.swift` | Reviewing, sorting, teaching order, numbers |
| [`src/store.rs`](src/store.rs) | `Store.swift` | Saving: progress only, answers appended |

The quiz questions, sessions, missions and notifications aren't ported yet. They're the next
step if the app ever runs on this engine.

## Run it

```bash
cd rust/hebrew-core
cargo test --release                      # the rules, saving, and every answer compared with Swift
cargo run --release --example bench       # timings, the same as Swift's SpeedTests
```

## Does it give the same answers?

Yes, exactly. [`tests/fixtures/scenario.json`](tests/fixtures/scenario.json) holds 40 days of
practice: about 1,000 answers, 10 words marked "I knew it" and 5 marked "don't know".

- Swift replayed it and wrote down every word after every answer
  (`ParityTests.testWriteSwiftResults`).
- [`tests/parity.rs`](tests/parity.rs) replays it in Rust and compares all 1,017 answers: when the
  word comes back, its memory strength and difficulty, its mastery steps (the ways shown, the week,
  the ways blocked for the day, what each answer gained or wiped), and whether it was mastered or
  slipped.
- The two engines then open each other's save files and get the same numbers.

GitHub runs both sides on every push.

## Is it faster?

Same 4,000 words, and a learner a few months in: 1,800 words started, 2,400 answers saved.
Release builds on the same Linux machine:

| Step | Swift | Rust |
|---|---|---|
| Read the 4,000-word list | 17 ms | 4.6 ms |
| Open the app (read the save from disk) | 36 ms | 4.4 ms |
| Save | 32 ms | 4.8 ms |
| One answer, saved to disk | 30 ms | 2.3 ms |
| Mastery numbers | 0.66 ms | 0.05 ms |
| Words to sort, in order | 0.73 ms | 0.01 ms |
| New words in teaching order | 1.7 ms | 0.01 ms |
| One answer, in memory | 0.001 ms | under 0.001 ms |

Rust is 4 to over 100 times faster. Most of that is reading and writing JSON (serde is far quicker than
Foundation's `JSONEncoder`), and the rest is Rust's id index and doing each list in one pass.

**But you wouldn't feel it in the app.** Everything you wait for in the Swift app already takes
under 40 ms on this machine, and saving happens in the background after you answer. A screen refresh is 16 ms. Moving the
app onto Rust would mean building the Rust library for iPhone on a Mac and generating Swift
bindings (with [UniFFI](https://mozilla.github.io/uniffi-rs/)), which adds a lot of build machinery
for no visible gain. The Swift code got the same kind of speed-ups (an id shortcut, days counted
with arithmetic, one pass per list), so the app has the fast parts already.

Where Rust could pay off later is sharing one engine between the iPhone app and the web app
(through WebAssembly), so a rule is written once instead of in Swift and JavaScript.

## Swift to Rust, side by side

### A type that's saved to JSON

```swift
public struct MasteryCheck: Codable, Hashable, Sendable {
    public var day: Int
    public var kind: QuestionKind
}
```

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct MasteryCheck {
    pub day: i32,
    pub kind: QuestionKind,
}
```

`Codable` becomes serde's `Serialize, Deserialize`. Swift structs are copied by value without
asking; in Rust you choose: `Copy` for small types, `Clone` (an explicit `.clone()`) for big ones.

### An enum stored as text

```swift
public enum Surface: String, Codable { case session, situation, extra, widget }
```

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Surface { Session, Situation, Extra, Widget }
```

### Optional values

```swift
if let s = m.slippedOn, day > s { m.slippedOn = nil }
```

```rust
if matches!(m.slipped_on, Some(s) if day > s) {
    m.slipped_on = None;
}
```

`String?` is `Option<String>`, `nil` is `None`, and `if let` works in both.

### Changing a value: `mutating` and `&mut self`

```swift
mutating func markToLearn(_ id: String) {
    guard let i = index(of: id) else { return }
    words[i].mastery.sortedUnknown = true
}
```

```rust
pub fn mark_to_learn(&mut self, id: &str) {
    if let Some(i) = self.index_of(id) {
        self.words[i].mastery.sorted_unknown = true;
    }
}
```

`&mut self` is Rust's `mutating`. `&str` borrows the text instead of copying it.

### Filter, sort, map

```swift
words.filter { $0.rank != nil && $0.card.phase == .new && !$0.mastery.sortedUnknown }
     .sorted { ($0.rank ?? .max) < ($1.rank ?? .max) }
     .map(\.id)
```

```rust
let mut q: Vec<&Word> = self.words.iter()
    .filter(|w| w.rank.is_some() && w.card.phase == Phase::New && !w.mastery.sorted_unknown)
    .collect();
q.sort_unstable_by_key(|w| w.rank);
q.into_iter().map(|w| w.id.as_str()).collect()
```

The Rust version returns `&str`, borrowed from the words, so no text is copied.

### A search that calls itself (the mastery rule)

The rule needs one right answer for each of the three ways (meaning, in a sentence, producing it),
all on different days. The search tries each day for the first way, then each day for the second,
and so on, and also tries leaving a way out, keeping the biggest set it finds.

```swift
func go(_ i: Int, _ path: [MasteryCheck]) {
    if path.count > best.count { best = path }
    if i == 3 || best.count == 3 { return }
    for c in by[i] where !path.contains(where: { $0.day == c.day }) { go(i + 1, path + [c]) }
    go(i + 1, path)
}
```

```rust
fn go(by: &[Vec<MasteryCheck>; 3], i: usize, path: &mut Vec<MasteryCheck>, best: &mut Vec<MasteryCheck>) {
    if path.len() > best.len() { *best = path.clone(); }
    if i == 3 || best.len() == 3 { return; }
    for c in &by[i] {
        if !path.iter().any(|p| p.day == c.day) {
            path.push(*c);
            go(by, i + 1, path, best);
            path.pop();
        }
    }
    go(by, i + 1, path, best);
}
```

A Swift nested function can change `best` and read `by` from the outer function. A Rust nested
`fn` can't capture anything, so `by`, `path` and `best` are passed in, the last two as `&mut`.
Rust also reuses one `path` (push, then pop) where Swift builds a new array each step. Swift's
`for … where …` becomes a `for` with an `if` inside.

### One `match` arm for several cases (which way a question shows)

```swift
public static func side(of kind: QuestionKind) -> Side? {
    switch kind {
    case .recognize, .trueFalse, .listen, .pickHebrew: return .meaning
    case .context, .read: return .context
    case .build, .type, .speak: return .produce
    case .meet, .sentence: return nil
    }
}
```

```rust
pub fn side_of(kind: QuestionKind) -> Option<Side> {
    match kind {
        QuestionKind::Recognize | QuestionKind::TrueFalse | QuestionKind::Listen | QuestionKind::PickHebrew => Some(Side::Meaning),
        QuestionKind::Context | QuestionKind::Read => Some(Side::Context),
        QuestionKind::Build | QuestionKind::Type | QuestionKind::Speak => Some(Side::Produce),
        QuestionKind::Meet | QuestionKind::Sentence => None,
    }
}
```

Swift's `case .a, .b:` is Rust's `A | B =>`, and Swift's `Side?` is Rust's `Option<Side>`. Both
compilers refuse a `switch` or `match` that forgets a case, so adding the new "read it" question
pointed to every place that had to handle it.

### A table lookup becomes a `match` (the quick-check rule)

Which words you sort as "I know it" get a quick check: harder words more often, and every word
more often after missed checks. Swift looks the part of speech up in a dictionary; Rust uses a
`match`, which the compiler turns into a few comparisons with no table to build.

```swift
// Swift (SpotCheck.swift)
static let partOfSpeechWeight: [String: Double] = [
    "verb": 1, "adj": 1, "noun": 0.6, "adv": 0.5, "phrase": 0.5, "prep_phrase": 0.5, "num": 0.3,
]
let weight = partOfSpeechWeight[partOfSpeech] ?? 0
```

```rust
// Rust (spot_check.rs)
fn part_of_speech_weight(pos: &str) -> f64 {
    match pos {
        "verb" | "adj" => 1.0,
        "noun" => 0.6,
        "adv" | "phrase" | "prep_phrase" => 0.5,
        "num" => 0.3,
        _ => 0.0,
    }
}
```

Counting your checks so far is a loop in Swift and a `fold` in Rust:

```swift
for w in words {
    guard let right = w.mastery.spotCheck else { continue }
    checks += 1
    if !right { misses += 1 }
}
```

```rust
self.words.iter()
    .filter_map(|w| w.mastery.spot_check)
    .fold((0, 0), |(n, miss), right| (n + 1, miss + u32::from(!right)))
```

### Saving without losing anything

```swift
try data.write(to: url, options: [.atomic])
```

```rust
let tmp = path.with_extension("tmp");
let mut f = File::create(&tmp)?;
f.write_all(data)?;
f.sync_all()?;          // make sure it's on the disk
fs::rename(&tmp, path)  // swap it in, in one step
```

Swift's `.atomic` does these steps for you. In Rust you write them out. `?` is Rust's `try`: it
returns the error to the caller.

### Same random numbers in both

The words that come back "soon" after "I knew it" are chosen at random from a seed. Rust's
[`SplitMix64`](src/scheduler.rs) and `below()` copy Swift's generator and its
`Int.random(in:using:)` bit for bit, so the same word gets the same date in both languages.
