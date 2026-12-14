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
        lib.review("t5", grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: day(1), scheduler: scheduler, calendar: calendar)
        lib.noteConfusion("t5", with: "t6")
        lib.markKnew("t1", at: day(0))
        lib.markToLearn("t2")
        lib.delete("t3")
        try store.save(lib)
        let size = (try FileManager.default.attributesOfItem(atPath: store.url.path)[.size] as? Int) ?? 0
        XCTAssertLessThan(size, 20_000, "saved \(size) bytes: pristine list words are left out")

        let back = store.load()
        XCTAssertEqual(back.words.count, 4000)
        XCTAssertEqual(back.word("t5")?.card.phase, lib.word("t5")?.card.phase)
        XCTAssertEqual(back.word("t5")?.mastery.checks.count, 1, "the day you meet a word doesn't count")
        XCTAssertEqual(back.word("t5")?.mastery.confusedWith, ["t6"])
        XCTAssertEqual(back.word("t5")?.mastery.blocked, lib.word("t5")?.mastery.blocked)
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

    func testThreeWaysOnDifferentDaysAWeekApartPlusUseIsMastered() {
        var lib = listLibrary()
        answer(&lib, "t10", .recognize, on: 0)
        XCTAssertEqual(lib.word("t10")?.mastery.checkCount, 0, "the day you meet it doesn't count")
        answer(&lib, "t10", .recognize, on: 1)
        answer(&lib, "t10", .read, on: 3)
        XCTAssertEqual(lib.word("t10")?.mastery.sides, [.meaning, .context])
        answer(&lib, "t10", .build, on: 5)
        XCTAssertEqual(lib.word("t10")?.mastery.checkCount, 3)
        answer(&lib, "t10", .sentence, on: 5)
        XCTAssertNotNil(lib.word("t10")?.mastery.usedOn)
        XCTAssertEqual(lib.word("t10")?.masteryState, .learning, "all three ways and a sentence, but not a week yet")
        XCTAssertEqual(lib.word("t10")?.masteryLine, "Right in 3 of 3 ways · needs a week · own sentence done")
        answer(&lib, "t10", .type, on: 8)
        XCTAssertEqual(lib.word("t10")?.masteryState, .mastered)
        XCTAssertEqual(lib.masteryStats().mastered, 1)
    }

    func testAGapFillIsNoLongerUseButAWayOfKnowing() {
        var lib = listLibrary()
        answer(&lib, "t14", .recognize, on: 0)
        answer(&lib, "t14", .context, on: 1)
        XCTAssertNil(lib.word("t14")?.mastery.usedOn, "only your own sentence or a mission counts as use")
        XCTAssertEqual(lib.word("t14")?.mastery.sides, [.context])
    }

    func testSameWayOrSameDayDoesNotCount() {
        var lib = listLibrary()
        answer(&lib, "t11", .recognize, on: 0)
        for d in 1..<4 { answer(&lib, "t11", .recognize, on: d) }
        answer(&lib, "t11", .pickHebrew, on: 4)
        XCTAssertEqual(lib.word("t11")?.mastery.checkCount, 1, "one way only")
        XCTAssertFalse(lib.word("t11")!.isMastered)

        answer(&lib, "t12", .recognize, on: 0)
        for k in [QuestionKind.recognize, .context, .build] { answer(&lib, "t12", k, on: 1) }
        XCTAssertEqual(lib.word("t12")?.mastery.checkCount, 1, "one day only")

        answer(&lib, "t13", .recognize, on: 0)
        answer(&lib, "t13", .recognize, on: 1)
        answer(&lib, "t13", .context, on: 2, hinted: true)
        answer(&lib, "t13", .build, on: 3)
        XCTAssertEqual(lib.word("t13")?.mastery.checkCount, 2, "a hinted answer doesn't count")
    }

    func testTheBestSetIsFoundWhateverTheOrder() {
        var m = Mastery()
        m.checks = [MasteryCheck(day: 1, kind: .recognize), MasteryCheck(day: 1, kind: .read),
                    MasteryCheck(day: 2, kind: .build), MasteryCheck(day: 2, kind: .recognize), MasteryCheck(day: 3, kind: .pickHebrew)]
        // meaning (3) + in a sentence (1) + producing it (2)
        XCTAssertEqual(m.checkCount, 3)
        XCTAssertEqual(m.bestChecks.map(\.day), [1, 2, 3])
    }

    func testAMissWipesThatWayAndBlocksItForTheDay() {
        var lib = listLibrary()
        answer(&lib, "t60", .recognize, on: 0)
        answer(&lib, "t60", .recognize, on: 1)
        answer(&lib, "t60", .read, on: 2)
        XCTAssertEqual(lib.word("t60")?.mastery.checkCount, 2)
        let miss = lib.review("t60", grade: .again, correct: false, kind: .context, surface: .session, seconds: 3, at: day(3), scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(miss?.wiped, .context)
        XCTAssertEqual(lib.word("t60")?.mastery.sides, [.meaning], "the meaning stays")
        answer(&lib, "t60", .read, on: 3)
        XCTAssertEqual(lib.word("t60")?.mastery.checkCount, 1, "not again the same day")
        answer(&lib, "t60", .build, on: 3)
        XCTAssertEqual(lib.word("t60")?.mastery.checkCount, 2, "another way still counts that day")
        let right = lib.review("t60", grade: .good, correct: true, kind: .read, surface: .session, seconds: 3, at: day(4), scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(right?.gained, .context)
        XCTAssertEqual(lib.word("t60")?.mastery.checkCount, 3)
    }

    func testAMissedMasteredWordSlipsUntilRightOnALaterDay() {
        var lib = listLibrary()
        answer(&lib, "t20", .recognize, on: 0)
        answer(&lib, "t20", .recognize, on: 1)
        answer(&lib, "t20", .context, on: 3)
        for d in 4..<6 { answer(&lib, "t20", .pickHebrew, on: d) }
        answer(&lib, "t20", .build, on: 8)
        answer(&lib, "t20", .sentence, on: 8)
        XCTAssertTrue(lib.word("t20")!.isMastered)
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

    func testEachDayAsksForAWayNotYetShownThenForASentence() {
        var lib = listLibrary()
        answer(&lib, "t50", .recognize, on: 0)
        func kinds(on d: Int) -> Set<QuestionKind> {
            let engine = QuizEngine(settings: lib.settings, canSpeak: true, today: MasteryDay.number(of: day(d), calendar: calendar))
            return Set(engine.candidateKinds(for: lib.word("t50")!).map(\.0))
        }
        XCTAssertEqual(kinds(on: 1), [.recognize, .listen, .pickHebrew], "its meaning first; true or false can be guessed")
        answer(&lib, "t50", .pickHebrew, on: 1)
        XCTAssertEqual(kinds(on: 2), [.context, .read], "then in a sentence")
        answer(&lib, "t50", .read, on: 2)
        XCTAssertEqual(kinds(on: 2), [.sentence], "two ways shown: now your own sentence")
        XCTAssertTrue(kinds(on: 3).allSatisfy { Mastery.side(of: $0) == .produce }, "then producing it")
    }

    func testARoundAsksForAtMostTwoSentences() {
        var lib = listLibrary()
        let ids = (100..<106).map { "t\($0)" }
        for id in ids {
            answer(&lib, id, .recognize, on: 0)
            answer(&lib, id, .recognize, on: 1)
            answer(&lib, id, .read, on: 2)
        }
        let t = day(3)
        let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: t, calendar: calendar))
        var rng = SplitMix64(seed: 3)
        func sentences(_ mode: SessionMode) -> Int {
            var runner = SessionRunner(library: lib, mode: mode, at: t, scheduler: scheduler, calendar: calendar)
            var n = 0
            while let q = runner.next(library: lib, engine: engine, using: &rng) {
                if q.kind == .sentence { n += 1; var copy = lib; runner.skipSentence(library: &copy, at: t, calendar: calendar) } else {
                    var copy = lib
                    runner.answer(.option(q.word.id), seconds: 2, library: &copy, engine: engine, scheduler: scheduler, at: t, calendar: calendar)
                }
            }
            return n
        }
        XCTAssertLessThanOrEqual(sentences(.words(ids)), 2)
        XCTAssertEqual(sentences(.sentences(ids)), ids.count, "a sentence round asks all of them")
    }

    func testMixUpsAreRememberedAndComeBackAsWrongOptions() {
        var lib = listLibrary()
        answer(&lib, "t70", .recognize, on: 0)
        answer(&lib, "t71", .recognize, on: 0)
        let t = day(1)
        let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: t, calendar: calendar))
        var rng = SplitMix64(seed: 5)
        var runner = SessionRunner(library: lib, mode: .words(["t70"]), at: t, scheduler: scheduler, calendar: calendar)
        var q = runner.next(library: lib, engine: engine, using: &rng)!
        while q.options.isEmpty && q.kind != .trueFalse { runner.skipSentence(library: &lib, at: t, calendar: calendar); q = runner.next(library: lib, engine: engine, using: &rng)! }
        let r = q.kind == .trueFalse
            ? runner.answer(.truth(!(q.statement?.isTrue ?? true)), seconds: 2, library: &lib, engine: engine, scheduler: scheduler, at: t, calendar: calendar)
            : runner.answer(.option(q.options.first { $0.id != "t70" }!.id), seconds: 2, library: &lib, engine: engine, scheduler: scheduler, at: t, calendar: calendar)
        XCTAssertEqual(r?.correct, false)

        lib.noteConfusion("t70", with: "t71")
        lib.noteConfusion("t70", with: "t3000")
        XCTAssertEqual(Array(lib.word("t70")!.mastery.confusedWith.prefix(2)), ["t3000", "t71"])
        XCTAssertEqual(lib.word("t71")?.mastery.confusedWith.first, "t70", "a started word remembers it too")
        XCTAssertEqual(lib.word("t3000")?.mastery.confusedWith, [], "a word you haven't started doesn't")
        let w = lib.word("t70")!
        for _ in 0..<10 {
            let q = engine.makeQuestion(for: w, kind: .pickHebrew, pool: lib.words, using: &rng)
            let ids = Set(q.options.map(\.id))
            XCTAssertTrue(ids.contains("t71") && ids.contains("t3000"), "mixed-up words are always among the options")
        }
    }

    func testReadingQuestionMarksTheWordInARealSentence() {
        let lib = listLibrary()
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 9)
        let w = lib.words.first { $0.rank != nil && !$0.examples.isEmpty && !engine.contextClozes($0).isEmpty }!
        let q = engine.makeQuestion(for: w, kind: .read, pool: lib.words, using: &rng)
        XCTAssertEqual(q.kind, .read)
        XCTAssertNotNil(q.cloze)
        XCTAssertEqual(q.options.count, 4)
        XCTAssertTrue(q.options.contains { $0.id == w.id && $0.text == w.meaning && !$0.isHebrew })
        XCTAssertTrue(engine.isCorrect(q, .option(w.id)))
        var plain = Library()
        plain.add([ImportedWord(hebrew: "זֶבְּרָה", transliteration: "zebra", meaning: "zebra")], source: .imported)
        XCTAssertEqual(engine.makeQuestion(for: plain.words[0], kind: .read, pool: plain.words, using: &rng).kind, .recognize, "no sentence: asks the meaning")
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

    func testFourWeeksOfPracticeMastersWords() {
        var lib = listLibrary()
        lib.settings.allowListening = false
        lib.settings.allowSpeaking = false
        var rng = SplitMix64(seed: 11)
        var maxQuestions = 0
        var maxSentences = 0
        for d in 0..<28 {
            for hour in [9, 13, 19] {
                let t = day(d, hour: hour)
                let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: t, calendar: calendar))
                var runner = SessionRunner(library: lib, mode: .standard, at: t, scheduler: scheduler, calendar: calendar)
                var n = 0
                var sentences = 0
                while let q = runner.next(library: lib, engine: engine, using: &rng), n < 200 {
                    n += 1
                    if q.kind == .meet { continue }
                    if q.kind == .sentence { sentences += 1 }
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
                maxSentences = max(maxSentences, sentences)
            }
            // Once a day, the sentence round from Today (up to 10 words).
            let t = day(d, hour: 20)
            let ready = lib.words.filter { !$0.suspended && $0.mastery.needsUse && $0.mastery.checkCount >= 2 }.map(\.id)
            if !ready.isEmpty {
                let engine = QuizEngine(settings: lib.settings, canSpeak: false, today: MasteryDay.number(of: t, calendar: calendar))
                var runner = SessionRunner(library: lib, mode: .sentences(Array(ready.prefix(10))), at: t, scheduler: scheduler, calendar: calendar)
                while let q = runner.next(library: lib, engine: engine, using: &rng) {
                    XCTAssertEqual(q.kind, .sentence)
                    runner.answer(.sentence("אני אוהב את המילה הזאת", true), seconds: 30, library: &lib, engine: engine, scheduler: scheduler, at: t, calendar: calendar)
                }
            }
        }
        let g = lib.masteryStats()
        // A word needs three review days after the day you meet it (about days 1, 5 and 20), so the
        // first week's words are mastered by the end of the fourth.
        XCTAssertGreaterThan(g.mastered, 60, "mastered \(g.mastered), learning \(g.learning)")
        XCTAssertLessThanOrEqual(maxSentences, 2, "at most two sentence tasks in a round")
        XCTAssertLessThan(maxQuestions, 120, "a session stays short")
        XCTAssertEqual(g.knew, 0)
    }
}
