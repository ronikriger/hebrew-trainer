import XCTest
@testable import HebrewCore

/// Timings for the things you wait for: opening, answering (with saving), sorting, choosing.
/// Run with `swift test -c release --filter SpeedTests` to see the numbers.
final class SpeedTests: XCTestCase {
    func ms(_ label: String, repeat n: Int = 1, _ body: () -> Void) -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<n { body() }
        let each = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 / Double(n)
        print(String(format: "SPEED %-44@ %8.3f ms", label as NSString, each))
        return each
    }

    func testSpeed() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LibraryStore(directory: dir)
        let scheduler = Scheduler()
        let now = Date()

        _ = ms("first list load (parse 4,000 words)") { _ = WordList.words }
        var lib = Library()
        _ = ms("merge list into a library", repeat: 20) { var l = Library(); l.mergeWordList(); lib = l }

        // A learner a few months in: 600 words started, 1,200 sorted as known.
        var rng = SplitMix64(seed: 3)
        for r in 1...1200 { lib.markKnew("t\(r)", at: now.addingTimeInterval(-Double(r) * 3600)) }
        for r in 1201...1800 {
            for d in 0..<4 {
                lib.review("t\(r)", grade: .good, correct: true, kind: Mastery.checkKinds.randomElement(using: &rng), surface: .session, seconds: 3,
                           at: now.addingTimeInterval(-Double(40 - d * 9) * 86_400), scheduler: scheduler)
            }
        }
        try store.save(lib)
        let size = (try FileManager.default.attributesOfItem(atPath: store.url.path)[.size] as? Int) ?? 0
        print("SPEED save file size \(size / 1024) KB, \(lib.logs.count) log entries")

        _ = ms("open: load + merge from disk", repeat: 10) { _ = store.load() }
        _ = ms("cold open (app just launched)", repeat: 5) { _ = LibraryStore(directory: dir).load() }
        _ = ms("plan pop quizzes (after each change)", repeat: 5) { _ = NotificationPlanner(days: 2).plan(lib, at: now, scheduler: scheduler) }
        _ = ms("save to disk", repeat: 10) { try? store.save(lib) }
        _ = ms("answer: load, review, save (store.update)", repeat: 10) {
            store.update { $0.review("t1500", grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: now, scheduler: scheduler) }
        }
        _ = ms("today numbers (stats)", repeat: 10) { _ = lib.stats(at: now, scheduler: scheduler) }
        _ = ms("mastery numbers", repeat: 10) { _ = lib.masteryStats() }
        _ = ms("sort queue", repeat: 10) { _ = lib.sortQueue() }
        _ = ms("new words in order", repeat: 10) { _ = lib.newWordsInOrder() }
        _ = ms("plan a session", repeat: 10) { _ = SessionPlanner().plan(lib, mode: .standard, at: now, scheduler: scheduler) }
        let engine = QuizEngine(settings: lib.settings, canSpeak: true)
        var runner = SessionRunner(library: lib, mode: .standard, at: now, scheduler: scheduler)
        _ = ms("next question", repeat: 50) {
            if runner.next(library: lib, engine: engine, using: &rng) == nil {
                runner = SessionRunner(library: lib, mode: .extra, at: now, scheduler: scheduler)
            }
        }
        let w = lib.word("t1500")!
        _ = ms("build a 4-option question", repeat: 200) { _ = engine.makeQuestion(for: w, kind: .recognize, pool: lib.words, using: &rng) }
        _ = ms("answer in memory (review)", repeat: 200) {
            lib.review("t1600", grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: now, scheduler: scheduler)
        }
        _ = ms("sort tap: mark known", repeat: 200) { lib.markKnew("t\(2000 + Int.random(in: 0..<1000, using: &rng))", at: now) }
        _ = ms("find a word by id", repeat: 2000) { _ = lib.word("t3999"); _ = lib.word(lib.words[5].id) }
    }
}
