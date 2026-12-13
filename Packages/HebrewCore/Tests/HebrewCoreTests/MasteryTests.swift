import XCTest
@testable import HebrewCore

/// The 4,000-word list, the mastery rule, sorting and saving.
final class MasteryTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return c
    }()

    /// 9:00 on day `n` after 1 Dec 2026, Israel time.
    func day(_ n: Int, hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 1 + n, hour: hour))!
    }

    func listLibrary() -> Library {
        var lib = Library()
        lib.mergeWordList()
        return lib
    }

    let scheduler = Scheduler(fuzz: false)

    // MARK: the list

    func testListLoadsAllWordsInRankOrder() {
        XCTAssertEqual(WordList.count, 4000)
        let first = WordList.words[0]
        XCTAssertEqual(first.id, "t1")
        XCTAssertEqual(first.rank, 1)
        XCTAssertEqual(first.source, .list)
        XCTAssertFalse(first.meaning.isEmpty)
        XCTAssertGreaterThan(WordList.words.filter { !$0.examples.isEmpty }.count, 3500)
        XCTAssertTrue(WordList.words.contains { $0.examples.contains { $0.form != nil } }, "some examples use another form")
        XCTAssertEqual(Set(WordList.words.map(\.id)).count, 4000)
    }

    func testMergeGivesYourWordTheRankAndAddsNoDuplicates() {
        var lib = Library()
        let target = WordList.words[99]
        lib.add([ImportedWord(hebrew: target.hebrew, plain: target.plain, transliteration: "", meaning: "my meaning")], source: .imported)
        lib.mergeWordList()
        let mine = lib.words.first { $0.isOwn }!
        XCTAssertEqual(mine.rank, 100)
        XCTAssertEqual(mine.meaning, "my meaning")
        XCTAssertNil(lib.word("t100"), "the list copy isn't added")
        XCTAssertEqual(lib.words.count, 4000)
        lib.mergeWordList()
        XCTAssertEqual(lib.words.count, 4000, "merging twice changes nothing")
    }

    func testPastingAListWordMakesItYoursAndTaughtFirst() {
        var lib = listLibrary()
        let w = WordList.words[1999]
        let r = lib.add([ImportedWord(hebrew: w.hebrew, plain: w.plain, transliteration: "", meaning: w.meaning)], source: .imported)
        XCTAssertEqual(r.added, [w.id])
        XCTAssertEqual(lib.word(w.id)?.source, .imported)
        XCTAssertEqual(lib.newWordsInOrder().first?.id, w.id)
        XCTAssertEqual(lib.words.count, 4000)
    }

    func testTeachingOrderIsOwnWordsThenFrequencyWithAPhraseEveryFour() {
        var lib = listLibrary()
        lib.enablePack(StarterPacks.pack("line")!)
        lib.add([ImportedWord(hebrew: "זֶבְּרָה", transliteration: "zebra", meaning: "zebra")], source: .imported)
        let order = lib.newWordsInOrder()
        XCTAssertEqual(order.first?.meaning, "zebra")
        let firstListed = order.dropFirst().prefix(5)
        XCTAssertEqual(firstListed.prefix(4).compactMap(\.rank), firstListed.prefix(4).compactMap(\.rank).sorted())
        XCTAssertTrue(firstListed.dropFirst(4).allSatisfy { $0.rank == nil || $0.source == .starter }, "fifth is a situation phrase")
        XCTAssertEqual(order.first(where: { $0.source == .list })?.rank, order.compactMap { $0.source == .list ? $0.rank : nil }.min())
    }

    // MARK: saving

    func testOnlyStartedWordsAreSavedAndProgressSurvives() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LibraryStore(directory: dir)
        var lib = store.load()
        XCTAssertEqual(lib.words.count, 4000)
        lib.review("t5", grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: day(0), scheduler: scheduler, calendar: calendar)
        lib.markKnew("t1", at: day(0))
        lib.markToLearn("t2")
        lib.delete("t3")
        try store.save(lib)
        let size = (try FileManager.default.attributesOfItem(atPath: store.url.path)[.size] as? Int) ?? 0
        XCTAssertLessThan(size, 20_000, "saved \(size) bytes: pristine list words are left out")

        let back = store.load()
        XCTAssertEqual(back.words.count, 4000)
        XCTAssertEqual(back.word("t5")?.card.phase, lib.word("t5")?.card.phase)
        XCTAssertEqual(back.word("t5")?.mastery.checks.count, 1)
        XCTAssertEqual(back.word("t1")?.masteryState, .knew)
        XCTAssertEqual(back.word("t2")?.mastery.sortedUnknown, true)
        XCTAssertEqual(back.word("t3")?.suspended, true, "a deleted list word stays deleted")
        XCTAssertFalse(back.newWordsInOrder().contains { $0.id == "t3" })
    }

    func testAnUnreadableSaveIsKeptNotOverwritten() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LibraryStore(directory: dir)
        try Data("{ not json".utf8).write(to: store.url)
        let lib = store.load()
        XCTAssertEqual(lib.words.count, 4000)
        XCTAssertEqual(store.unreadableCopies.count, 1)
        XCTAssertEqual(try Data(contentsOf: store.unreadableCopies[0]), Data("{ not json".utf8))
    }

    // MARK: the rule

    private func answer(_ lib: inout Library, _ id: String, _ kind: QuestionKind, correct: Bool = true, on d: Int, hinted: Bool = false) {
        lib.review(id, grade: correct ? .good : .again, correct: correct, kind: kind, surface: .session, seconds: 3, at: day(d), scheduler: scheduler, hinted: hinted, calendar: calendar)
    }

    func testThreeKindsOnThreeDaysPlusUseIsMastered() {
        var lib = listLibrary()
        answer(&lib, "t10", .recognize, on: 0)
        answer(&lib, "t10", .pickHebrew, on: 1)
        XCTAssertEqual(lib.word("t10")?.masteryState, .learning)
        answer(&lib, "t10", .build, on: 2)
        XCTAssertEqual(lib.word("t10")?.mastery.checkCount, 3)
        XCTAssertEqual(lib.word("t10")?.masteryState, .learning, "not used in context yet")
        answer(&lib, "t10", .context, on: 2)
        XCTAssertEqual(lib.word("t10")?.masteryState, .mastered)
        XCTAssertEqual(lib.masteryStats().mastered, 1)
    }

    func testSameKindOrSameDayDoesNotCount() {
        var lib = listLibrary()
        for d in 0..<3 { answer(&lib, "t11", .recognize, on: d) }
        answer(&lib, "t11", .context, on: 3)
        XCTAssertEqual(lib.word("t11")?.mastery.checkCount, 1, "one kind only")
        XCTAssertFalse(lib.word("t11")!.isMastered)

        for k in [QuestionKind.recognize, .pickHebrew, .build] { answer(&lib, "t12", k, on: 0) }
        answer(&lib, "t12", .context, on: 0)
        XCTAssertEqual(lib.word("t12")?.mastery.checkCount, 1, "one day only")

        answer(&lib, "t13", .recognize, on: 0)
        answer(&lib, "t13", .pickHebrew, on: 1, hinted: true)
        answer(&lib, "t13", .build, on: 2)
        XCTAssertEqual(lib.word("t13")?.mastery.checkCount, 2, "a hinted answer doesn't count")
    }

    func testTheBestSetIsFoundWhateverTheOrder() {
        var m = Mastery()
        m.checks = [MasteryCheck(day: 1, kind: .recognize), MasteryCheck(day: 1, kind: .pickHebrew),
                    MasteryCheck(day: 2, kind: .recognize), MasteryCheck(day: 3, kind: .recognize), MasteryCheck(day: 3, kind: .build)]
        // recognize(2) + pickHebrew(1) + build(3)
        XCTAssertEqual(m.checkCount, 3)
    }

    func testAMissedMasteredWordSlipsUntilRightOnALaterDay() {
        var lib = listLibrary()
        answer(&lib, "t20", .recognize, on: 0)
        answer(&lib, "t20", .pickHebrew, on: 1)
        answer(&lib, "t20", .build, on: 2)
        answer(&lib, "t20", .context, on: 2)
        // Get it into review.
        for d in 3..<6 { answer(&lib, "t20", .pickHebrew, on: d) }
        XCTAssertEqual(lib.word("t20")?.card.phase, .review)
        let miss = lib.review("t20", grade: .again, correct: false, kind: .pickHebrew, surface: .session, seconds: 3, at: day(20), scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(miss?.slipped, .mastered)
        XCTAssertEqual(lib.word("t20")?.masteryState, .learning)
        answer(&lib, "t20", .pickHebrew, on: 20)
        XCTAssertFalse(lib.word("t20")!.isMastered, "not on the same day")
        answer(&lib, "t20", .pickHebrew, on: 21)
        XCTAssertTrue(lib.word("t20")!.isMastered)
    }

    func testKnewItIsMasteredAndAMissTakesItBack() {
        var lib = listLibrary()
        lib.markKnew("t30", at: day(0))
        let w = lib.word("t30")!
        XCTAssertEqual(w.masteryState, .knew)
        let days = w.card.due.timeIntervalSince(day(0)) / Scheduler.day
        XCTAssertTrue((30...540).contains(days), "comes back for a check in \(days) days")
        XCTAssertFalse(lib.sortQueue().contains("t30"))
        XCTAssertFalse(lib.newWordsInOrder().contains { $0.id == "t30" })
        let miss = lib.review("t30", grade: .again, correct: false, kind: .recognize, surface: .session, seconds: 3, at: day(200), scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(miss?.slipped, .knew)
        XCTAssertEqual(lib.word("t30")?.masteryState, .learning)
    }

    func testSortingAndUndo() {
        var lib = listLibrary()
        XCTAssertEqual(lib.sortQueue().first, "t1")
        let snap = lib.snapshot("t1")!
        lib.markKnew("t1", at: day(0))
        lib.markToLearn("t2")
        XCTAssertEqual(lib.sortQueue().first, "t3")
        XCTAssertEqual(lib.masteryStats().knew, 1)
        XCTAssertEqual(lib.masteryStats().toLearn, 1)
        lib.restore(snap)
        XCTAssertEqual(lib.sortQueue().first, "t1")
        XCTAssertEqual(lib.masteryStats().knew, 0)
    }

    func testAMissionCountsAsUse() {
        var lib = listLibrary()
        answer(&lib, "t40", .recognize, on: 0)
        lib.missions = [Mission(id: "m1", day: DayKey.of(day(1), calendar: calendar), wordID: "t40", kind: .say)]
        lib.completeMission("m1", at: day(1), scheduler: scheduler, calendar: calendar)
        XCTAssertNotNil(lib.word("t40")?.mastery.usedOn)
    }

    // MARK: choosing the question

    func testEachDayAsksAKindNotYetPassedThenAsksForUse() {
        var lib = listLibrary()
        answer(&lib, "t50", .recognize, on: 0)
        let w = lib.word("t50")!
        let engine = QuizEngine(settings: lib.settings, canSpeak: true, today: MasteryDay.number(of: day(1), calendar: calendar))
        let kinds = engine.candidateKinds(for: w)
        XCTAssertFalse(kinds.contains { $0.0 == .recognize }, "already passed")
        let top = kinds.max { $0.1 < $1.1 }!.0
        XCTAssertTrue([.listen, .pickHebrew].contains(top), "a step harder: \(top)")

        answer(&lib, "t50", .pickHebrew, on: 1)
        let after = engine.candidateKinds(for: lib.word("t50")!)
        XCTAssertEqual(after.map(\.0), [.context], "right on an earlier day: use it in a sentence")
    }

    func testASentenceIsAskedWhenThereIsNoGapSentence() {
        var lib = Library()
        lib.add([ImportedWord(hebrew: "זֶבְּרָה", transliteration: "zebra", meaning: "zebra")], source: .imported)
        let id = lib.words[0].id
        answer(&lib, id, .recognize, on: 0)
        answer(&lib, id, .pickHebrew, on: 1)
        let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: day(1), calendar: calendar))
        XCTAssertEqual(engine.candidateKinds(for: lib.word(id)!).map(\.0), [.sentence])
    }

    func testWrongOptionsNeverShareAMeaning() {
        let lib = listLibrary()
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 7)
        let pool = lib.activeWords
        for rank in [1, 50, 300, 1200, 3500] {
            let w = lib.word("t\(rank)")!
            let mine = QuizEngine.glossWords(w.meaning)
            for _ in 0..<20 {
                let q = engine.makeQuestion(for: w, kind: .recognize, pool: pool, using: &rng)
                XCTAssertEqual(q.options.count, 4)
                for o in q.options where o.id != w.id {
                    XCTAssertTrue(QuizEngine.glossWords(o.text).isDisjoint(with: mine), "\(w.meaning) vs \(o.text)")
                }
            }
        }
    }

    func testGlossWords() {
        XCTAssertEqual(QuizEngine.glossWords("to go, to walk"), ["walk"])
        XCTAssertEqual(QuizEngine.glossWords("direct-object marker (before a definite object)"), ["direct-object", "marker"])
    }

    // MARK: a few weeks of practice

    func testThreeWeeksOfPracticeMastersWords() {
        var lib = listLibrary()
        lib.settings.allowListening = false
        lib.settings.allowSpeaking = false
        var rng = SplitMix64(seed: 11)
        var maxQuestions = 0
        for d in 0..<21 {
            for hour in [9, 13, 19] {
                let t = day(d, hour: hour)
                let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: t, calendar: calendar))
                var runner = SessionRunner(library: lib, mode: .standard, at: t, scheduler: scheduler, calendar: calendar)
                var n = 0
                while let q = runner.next(library: lib, engine: engine, using: &rng), n < 200 {
                    n += 1
                    if q.kind == .meet { continue }
                    let a: Answer
                    switch q.kind {
                    case .trueFalse: a = .truth(q.statement?.isTrue ?? true)
                    case .build: a = .tiles(q.targetLetters)
                    case .type: a = .text(q.word.unvocalized)
                    case .speak: a = .selfReport(true)
                    case .sentence: a = .sentence("אני אוהב את המילה הזאת", true)
                    default: a = .option(q.word.id)
                    }
                    runner.answer(a, seconds: 3, library: &lib, engine: engine, scheduler: scheduler, at: t, calendar: calendar)
                }
                maxQuestions = max(maxQuestions, n)
            }
        }
        let g = lib.masteryStats()
        XCTAssertGreaterThan(g.mastered, 60, "mastered \(g.mastered), learning \(g.learning)")
        XCTAssertLessThan(maxQuestions, 120, "a session stays short")
        XCTAssertEqual(g.knew, 0)
    }
}
