import XCTest
@testable import HebrewCore

/// Saving: nothing is ever lost, older files still open, and answers are appended, not rewritten.
final class StoreTests: XCTestCase {
    func tempDir() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    let scheduler = Scheduler(fuzz: false)

    func answer(_ lib: inout Library, _ id: String, at t: Date) {
        lib.review(id, grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: t, scheduler: scheduler)
    }

    func testAnOlderSaveWithAnswersInsideStillOpensAndMovesThemOut() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // The format older versions wrote: answers inside library.json, with long keys.
        let old = """
        {"version":1,"words":[{"id":"w1","hebrew":"תּוֹר","meaning":"line, queue","source":"imported","card":{"phase":"review","step":0,"stability":5,"difficulty":4,"due":1800000000,"lastReview":1799000000,"reps":3,"lapses":0}}],
         "logs":[{"wordID":"w1","date":1799000000,"grade":3,"correct":true,"kind":"recognize","surface":"session","seconds":2.5,"phaseBefore":"learning"}],
         "settings":{"newWordsPerDay":12},"missions":[],"newIntroduced":{}}
        """
        try Data(old.utf8).write(to: dir.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: dir)
        var lib = store.load()
        XCTAssertEqual(lib.word("w1")?.card.reps, 3)
        XCTAssertEqual(lib.logs.count, 1)
        XCTAssertEqual(lib.settings.newWordsPerDay, 12)
        answer(&lib, "w1", at: Date(timeIntervalSince1970: 1_800_000_100))
        try store.save(lib)
        let main = try String(contentsOf: store.url, encoding: .utf8)
        XCTAssertTrue(main.contains("\"logs\":[]"), "answers moved out of library.json")
        let back = LibraryStore(directory: dir).load()
        XCTAssertEqual(back.logs.count, 2)
        XCTAssertEqual(back.logs.first?.seconds, 2.5)
        XCTAssertEqual(back.word("w1")?.card.reps, 4)
    }

    func testAnswersAreAppendedOneLineEach() throws {
        let dir = tempDir()
        let store = LibraryStore(directory: dir)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<5 { store.update { self.answer(&$0, "t\(i + 1)", at: t.addingTimeInterval(Double(i))) } }
        let lines = try String(contentsOf: store.logsURL, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 5)
        XCTAssertLessThan(lines[0].utf8.count, 90, "short entries: \(lines[0])")
        XCTAssertEqual(LibraryStore(directory: dir).load().logs.map(\.wordID), ["t1", "t2", "t3", "t4", "t5"])
    }

    func testAHalfWrittenLastLineKeepsEveryOtherAnswer() throws {
        let dir = tempDir()
        let store = LibraryStore(directory: dir)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<3 { store.update { self.answer(&$0, "t\(i + 1)", at: t.addingTimeInterval(Double(i))) } }
        let handle = try FileHandle(forWritingTo: store.logsURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"w\":\"t9\",\"t\":18".utf8))
        try handle.close()
        XCTAssertEqual(LibraryStore(directory: dir).load().logs.count, 3)
    }

    func testBackgroundSavesReachTheDisk() throws {
        let dir = tempDir()
        let store = LibraryStore(directory: dir)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<20 { store.update(background: true) { self.answer(&$0, "t\(i + 1)", at: t.addingTimeInterval(Double(i))) } }
        XCTAssertEqual(store.load().logs.count, 20, "in memory at once")
        store.flush()
        let fresh = LibraryStore(directory: dir).load()
        XCTAssertEqual(fresh.logs.count, 20)
        XCTAssertEqual(fresh.word("t20")?.card.reps, 1)
    }

    func testAChangeFromAnotherProcessIsPickedUp() throws {
        let dir = tempDir()
        let app = LibraryStore(directory: dir)
        let widget = LibraryStore(directory: dir)
        _ = app.load()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        widget.update { self.answer(&$0, "t7", at: t) }
        XCTAssertEqual(app.load().word("t7")?.card.reps, 1, "the app sees the widget's answer")
    }

    func testResettingRewritesTheAnswers() throws {
        let dir = tempDir()
        let store = LibraryStore(directory: dir)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<3 { store.update { self.answer(&$0, "t\(i + 1)", at: t.addingTimeInterval(Double(i))) } }
        store.update { $0.resetProgress() }
        XCTAssertEqual(LibraryStore(directory: dir).load().logs.count, 0)
        store.update { self.answer(&$0, "t9", at: t.addingTimeInterval(10)) }
        XCTAssertEqual(LibraryStore(directory: dir).load().logs.map(\.wordID), ["t9"])
    }
}
