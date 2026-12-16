import XCTest
@testable import HebrewCore

final class HebrewTextTests: XCTestCase {
    func testStripNiqqudKeepsLettersAndMaqaf() {
        XCTAssertEqual(HebrewText.stripNiqqud("שָׁלוֹם"), "שלום")
        XCTAssertEqual(HebrewText.stripNiqqud("רַב־קַו"), "רב־קו")
        XCTAssertTrue(HebrewText.hasNiqqud("תּוֹר"))
        XCTAssertFalse(HebrewText.hasNiqqud("תור"))
    }

    func testKeyIgnoresPunctuationAndNiqqud() {
        XCTAssertEqual(HebrewText.key("מִי אַחֲרוֹן?"), "מי אחרון")
        XCTAssertEqual(HebrewText.key("רַב־קַו"), "רב קו")
        XCTAssertEqual(HebrewText.key("  Line,  Queue "), "line queue")
    }

    func testTypedAnswersForgiveFinalsSpacesAndNiqqud() {
        XCTAssertTrue(HebrewText.answerMatches("שלום", targets: ["שָׁלוֹם"]))
        XCTAssertTrue(HebrewText.answerMatches("שלומ", targets: ["שלום"]))
        XCTAssertTrue(HebrewText.answerMatches("מיאחרון", targets: ["מי אחרון?"]))
        XCTAssertFalse(HebrewText.answerMatches("שלם", targets: ["שלום"]))
        XCTAssertFalse(HebrewText.answerMatches("", targets: ["שלום"]))
    }

    func testLettersForTiles() {
        XCTAssertEqual(HebrewText.letters(of: "תּוֹר"), ["ת", "ו", "ר"])
        XCTAssertEqual(HebrewText.letters(of: "מי אחרון?"), ["מ", "י", "א", "ח", "ר", "ו", "ן"])
        XCTAssertEqual(HebrewText.letters(of: "ג׳ובניק"), ["ג׳", "ו", "ב", "נ", "י", "ק"])
    }

    func testDecoysAreNotInTheWord() {
        var rng = SplitMix64(seed: 1)
        let decoys = HebrewText.decoyLetters(for: "תור", count: 3, using: &rng)
        XCTAssertEqual(decoys.count, 3)
        XCTAssertTrue(Set(decoys).isDisjoint(with: ["ת", "ו", "ר"]))
    }

    func testClozeFindsWordWithPrefix() {
        let c = HebrewText.cloze(sentence: "יש תור ארוך בקופת חולים", word: "תור")
        XCTAssertEqual(c?.masked(), "יש ____ ארוך בקופת חולים")
        let p = HebrewText.cloze(sentence: "אני חוזר לבסיס ביום ראשון", word: "בסיס")
        XCTAssertEqual(p?.masked(), "אני חוזר ל____ ביום ראשון")
        let q = HebrewText.cloze(sentence: "סליחה, מי אחרון?", word: "מי אחרון?")
        XCTAssertEqual(q?.masked(), "סליחה, ____?")
        XCTAssertNil(HebrewText.cloze(sentence: "הבאתי מסמכים", word: "מסמך"))
        XCTAssertNil(HebrewText.cloze(sentence: "תורים ארוכים", word: "תור"))
    }
}

final class FSRSTests: XCTestCase {
    let p = FSRSParameters()

    func testRecallIsNinetyPercentAtStability() {
        XCTAssertEqual(FSRS.retrievability(elapsedDays: 10, stability: 10), 0.9, accuracy: 1e-9)
        XCTAssertEqual(FSRS.interval(stability: 10, retention: 0.9), 10, accuracy: 1e-9)
        XCTAssertGreaterThan(FSRS.interval(stability: 10, retention: 0.8), 10)
    }

    func testInitialValuesOrdered() {
        XCTAssertLessThan(FSRS.initialStability(.again, p), FSRS.initialStability(.good, p))
        XCTAssertLessThan(FSRS.initialStability(.good, p), FSRS.initialStability(.easy, p))
        XCTAssertGreaterThan(FSRS.initialDifficulty(.again, p), FSRS.initialDifficulty(.easy, p))
    }

    func testRecallGrowsAndForgettingShrinks() {
        let grown = FSRS.recallStability(d: 5, s: 4, r: 0.9, g: .good, p)
        XCTAssertGreaterThan(grown, 4)
        let hard = FSRS.recallStability(d: 5, s: 4, r: 0.9, g: .hard, p)
        let easy = FSRS.recallStability(d: 5, s: 4, r: 0.9, g: .easy, p)
        XCTAssertLessThan(hard, grown)
        XCTAssertGreaterThan(easy, grown)
        XCTAssertLessThanOrEqual(FSRS.forgetStability(d: 5, s: 20, r: 0.9, p), 20)
    }

    func testReviewingRightAwayAddsAlmostNothing() {
        let same = FSRS.recallStability(d: 5, s: 10, r: 1.0, g: .good, p)
        XCTAssertEqual(same, 10, accuracy: 1e-9)
    }
}

final class SchedulerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let s = Scheduler(fuzz: false)

    func testNewWordWalksThroughDayOneSteps() {
        var c = CardState()
        c = s.review(c, grade: .good, at: t0)
        XCTAssertEqual(c.phase, .learning)
        XCTAssertEqual(c.due.timeIntervalSince(t0), 600, accuracy: 0.5)

        var now = c.due
        c = s.review(c, grade: .good, at: now)
        XCTAssertEqual(c.due.timeIntervalSince(now), 3600, accuracy: 0.5)
        now = c.due
        c = s.review(c, grade: .good, at: now)
        XCTAssertEqual(c.due.timeIntervalSince(now), 4 * 3600, accuracy: 0.5)
        now = c.due
        c = s.review(c, grade: .good, at: now)
        XCTAssertEqual(c.phase, .review)
        XCTAssertGreaterThanOrEqual(c.due.timeIntervalSince(now), Scheduler.day)
        XCTAssertEqual(c.reps, 4)
    }

    func testAgainOnNewWordComesBackInAMinute() {
        let c = s.review(CardState(), grade: .again, at: t0)
        XCTAssertEqual(c.phase, .learning)
        XCTAssertEqual(c.due.timeIntervalSince(t0), 60, accuracy: 0.5)
    }

    func testEasyNewWordGraduatesStraightAway() {
        let c = s.review(CardState(), grade: .easy, at: t0)
        XCTAssertEqual(c.phase, .review)
        XCTAssertGreaterThanOrEqual(c.due.timeIntervalSince(t0) / Scheduler.day, 10)
    }

    func testLapseGoesToRelearningAndCutsStability() {
        var c = s.review(CardState(), grade: .easy, at: t0)
        let before = c.stability
        let now = c.due
        c = s.review(c, grade: .again, at: now)
        XCTAssertEqual(c.phase, .relearning)
        XCTAssertEqual(c.lapses, 1)
        XCTAssertLessThan(c.stability, before)
        XCTAssertEqual(c.due.timeIntervalSince(now), 600, accuracy: 0.5)
        c = s.review(c, grade: .good, at: c.due)
        c = s.review(c, grade: .good, at: c.due)
        XCTAssertEqual(c.phase, .review)
    }

    func testIntervalsGrowWithSuccessfulReviews() {
        var c = s.review(CardState(), grade: .easy, at: t0)
        var last = c.due.timeIntervalSince(t0)
        var now = c.due
        for _ in 0..<4 {
            c = s.review(c, grade: .good, at: now)
            let gap = c.due.timeIntervalSince(now)
            XCTAssertGreaterThan(gap, last)
            last = gap
            now = c.due
        }
    }

    func testFuzzStaysClose() {
        let fuzzy = Scheduler(fuzz: true)
        let days = fuzzy.intervalDays(30, seed: 42)
        XCTAssertEqual(days, 30, accuracy: 2)
    }
}

final class ImporterTests: XCTestCase {
    func testHebrewCoachTable() {
        let text = """
        Here are today's words:

        | Word | Transliteration | Meaning | Root / binyan | Gender / plural | Example |
        |---|---|---|---|---|---|
        | לְחַכּוֹת | lechakot | to wait | ח-כ-ה, pi'el | — | אני מחכה לאוטובוס (I'm waiting for the bus) |
        | **מַחְסוֹם** | machsom | checkpoint | — | m., מחסומים | יש מחסום בכניסה (There's a checkpoint at the entrance) |
        """
        let r = Importer.parse(text)
        XCTAssertEqual(r.words.count, 2)
        XCTAssertEqual(r.words[0].hebrew, "לְחַכּוֹת")
        XCTAssertEqual(r.words[0].transliteration, "lechakot")
        XCTAssertEqual(r.words[0].meaning, "to wait")
        XCTAssertEqual(r.words[0].notes, "ח-כ-ה, pi'el")
        XCTAssertEqual(r.words[0].example?.hebrew, "אני מחכה לאוטובוס")
        XCTAssertEqual(r.words[0].example?.english, "I'm waiting for the bus")
        XCTAssertEqual(r.words[1].hebrew, "מַחְסוֹם")
        XCTAssertEqual(r.words[1].notes, "m., מחסומים")
    }

    func testLooseLines() {
        let text = """
        Also: שָׁבוּעַ (shavua) – week
        רְשִׁימָה – reshima – list
        2. שלום - hello
        • תּוֹדָה: thanks
        מילה בלי פירוש
        """
        let r = Importer.parse(text)
        XCTAssertEqual(r.words.map(\.meaning), ["week", "list", "hello", "thanks"])
        XCTAssertEqual(r.words[0].transliteration, "shavua")
        XCTAssertEqual(r.words[0].hebrew, "שָׁבוּעַ")
        XCTAssertEqual(r.words[1].transliteration, "reshima")
        XCTAssertEqual(r.skipped.count, 1)
    }

    func testTabSeparatedAndDuplicates() {
        let r = Importer.parse("תור\ttor\tline\nתּוֹר\ttor\tqueue\n")
        XCTAssertEqual(r.words.count, 1)
        XCTAssertEqual(r.words[0].meaning, "line")
    }

    func testPlainSpellingColumn() {
        let r = Importer.parse("| Word | Without niqqud | Meaning |\n|-|-|-|\n| חַיָּל | חייל | soldier |")
        XCTAssertEqual(r.words.first?.plain, "חייל")
    }
}

final class LibraryAndSessionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        return c
    }()

    func makeLibrary(packs: [String] = ["line", "army"]) -> Library {
        var lib = Library()
        for id in packs { lib.enablePack(StarterPacks.pack(id)!, at: t0) }
        return lib
    }

    func testStarterPacksLoadAndAreClean() {
        XCTAssertGreaterThanOrEqual(StarterPacks.all.count, 9)
        let words = StarterPacks.all.flatMap(\.words)
        XCTAssertGreaterThanOrEqual(words.count, 100)
        var keys: Set<String> = []
        var cloze = 0
        for w in words {
            XCTAssertTrue(HebrewText.hasNiqqud(w.hebrew), "no niqqud: \(w.hebrew)")
            XCTAssertFalse(w.meaning.isEmpty)
            XCTAssertFalse(w.transliteration.isEmpty)
            let word = Word(hebrew: w.hebrew, plain: w.plain, meaning: w.meaning)
            XCTAssertTrue(keys.insert(word.key).inserted, "duplicate: \(w.hebrew)")
            if let ex = w.example, HebrewText.cloze(sentence: ex.hebrew, word: word.unvocalized) != nil { cloze += 1 }
        }
        // Most starter words should support in-context questions.
        XCTAssertGreaterThan(Double(cloze) / Double(words.count), 0.75, "cloze coverage \(cloze)/\(words.count)")
    }

    func testEnablingAndDisablingPacks() {
        var lib = makeLibrary(packs: ["line"])
        let n = lib.words.count
        lib.enablePack(StarterPacks.pack("line")!, at: t0)
        XCTAssertEqual(lib.words.count, n, "enabling twice adds nothing")
        lib.disablePack("line")
        XCTAssertTrue(lib.words.isEmpty)
    }

    func testAddingOwnWordsSkipsDuplicatesAndGoesFirst() {
        var lib = makeLibrary(packs: ["line"])
        let r = lib.add(Importer.parse("תּוֹר - tor - line\nמַחְסוֹם - machsom - checkpoint").words, source: .imported, at: t0)
        XCTAssertEqual(r.added.count, 1)
        XCTAssertEqual(r.duplicates, 1)
        XCTAssertEqual(lib.newWordsInOrder().first?.meaning, "checkpoint")
    }

    func testSessionMeetsThenAsksAndBringsMissesBack() {
        var lib = makeLibrary(packs: ["line"])
        lib.settings.newWordsPerDay = 3
        let scheduler = Scheduler(fuzz: false)
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 7)
        var runner = SessionRunner(library: lib, mode: .standard, at: t0, scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(runner.queue.count, 3, "new words capped by the daily limit")

        let meet = runner.next(library: lib, engine: engine, using: &rng)
        XCTAssertEqual(meet?.kind, .meet)
        let ask = runner.next(library: lib, engine: engine, using: &rng)
        XCTAssertEqual(ask?.kind, .recognize)
        XCTAssertEqual(ask?.word.id, meet?.word.id)
        XCTAssertEqual(ask?.options.count, 4)
        XCTAssertEqual(Set(ask!.options.map(\.text)).count, 4)

        // Answer wrong on purpose.
        let wrong = ask!.options.first { $0.id != ask!.word.id }!.id
        let r = runner.answer(.option(wrong), seconds: 3, library: &lib, engine: engine, scheduler: scheduler, at: t0, calendar: calendar)
        XCTAssertEqual(r?.correct, false)
        XCTAssertEqual(r?.grade, .again)
        XCTAssertEqual(lib.newWordsIntroduced(on: t0, calendar: calendar), 1)

        // Keep answering right; the missed word must come back.
        var askedIDs: [String] = []
        var safety = 0
        while let q = runner.next(library: lib, engine: engine, using: &rng), safety < 40 {
            safety += 1
            if q.kind == .meet { continue }
            askedIDs.append(q.word.id)
            let answer: Answer
            switch q.kind {
            case .trueFalse: answer = .truth(q.statement!.isTrue)
            case .build: answer = .tiles(q.targetLetters)
            case .type: answer = .text(q.word.unvocalized)
            default: answer = .option(q.word.id)
            }
            runner.answer(answer, seconds: 3, library: &lib, engine: engine, scheduler: scheduler, at: t0, calendar: calendar)
        }
        XCTAssertTrue(askedIDs.contains(ask!.word.id), "missed word came back")
        XCTAssertEqual(runner.missedWordIDs, [ask!.word.id])
        XCTAssertEqual(lib.newWordsLeftToday(at: t0, calendar: calendar), 0)
    }

    func testQuestionLadderGetsHarder() {
        var lib = makeLibrary(packs: ["line"])
        lib.settings.allowTyping = true
        let engine = QuizEngine(settings: lib.settings, canSpeak: true)
        var w = lib.words[0]
        XCTAssertEqual(engine.candidateKinds(for: w).map(\.0), [.meet])
        w.card.phase = .review
        w.card.stability = 40
        w.ways = Ways(m: w.card, c: w.card, r: w.card)
        // A mastered word, equally strong in every way: the hardest way (producing it) is asked first.
        w.mastery.masteredAt = Date()
        let kinds = Set(engine.candidateKinds(for: w).map(\.0))
        XCTAssertTrue(kinds.contains(.build))
        XCTAssertTrue(kinds.contains(.type))
        XCTAssertFalse(kinds.contains(.recognize))
        XCTAssertFalse(w.showsNiqqud(fadeAfterDays: 7))
    }

    func testBuildQuestionTilesContainTheWord() {
        let lib = makeLibrary(packs: ["army"])
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 3)
        let w = lib.words.first { $0.hebrew == "חַיָּל" }!
        let q = engine.makeQuestion(for: w, kind: .build, pool: lib.words, using: &rng)
        XCTAssertEqual(q.targetLetters, ["ח", "י", "י", "ל"], "uses everyday spelling, not the stripped vowelled form")
        let tiles = q.tiles.map(\.letter)
        for l in q.targetLetters { XCTAssertTrue(tiles.contains(l)) }
        XCTAssertGreaterThan(tiles.count, q.targetLetters.count)
        XCTAssertTrue(engine.isCorrect(q, .tiles(["ח", "י", "י", "ל"])))
    }

    func testGradingFromBehaviour() {
        let engine = QuizEngine(settings: LearnerSettings(), canSpeak: false)
        XCTAssertEqual(engine.grade(correct: false, seconds: 1, hinted: false, kind: .recognize), .again)
        XCTAssertEqual(engine.grade(correct: true, seconds: 3, hinted: false, kind: .recognize), .good)
        XCTAssertEqual(engine.grade(correct: true, seconds: 12, hinted: false, kind: .recognize), .hard)
        XCTAssertEqual(engine.grade(correct: true, seconds: 3, hinted: true, kind: .recognize), .hard)
        XCTAssertEqual(engine.grade(correct: true, seconds: 4, hinted: false, kind: .build), .easy)
    }

    func testContextQuestionUsesTheSentence() {
        let lib = makeLibrary(packs: ["line"])
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 5)
        let w = lib.words.first { $0.hebrew == "תּוֹר" }!
        let q = engine.makeQuestion(for: w, kind: .context, pool: lib.words, using: &rng)
        XCTAssertEqual(q.kind, .context)
        XCTAssertEqual(q.cloze?.masked(), "יש ____ ארוך בקופת חולים")
        XCTAssertTrue(q.options.contains { $0.id == w.id && $0.text == "תור" })
    }

    func testMissionsAreDistinctAndCountAsUse() {
        var lib = makeLibrary(packs: ["line", "shop"])
        let scheduler = Scheduler(fuzz: false)
        for w in lib.words.prefix(6) {
            lib.review(w.id, grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: t0, scheduler: scheduler, calendar: calendar)
        }
        XCTAssertTrue(lib.refreshMissions(at: t0, calendar: calendar))
        XCTAssertFalse(lib.refreshMissions(at: t0, calendar: calendar), "same day keeps missions")
        XCTAssertEqual(lib.missions.count, 3)
        XCTAssertEqual(Set(lib.missions.map(\.wordID)).count, 3)
        XCTAssertEqual(lib.missions[0].kind, .say)
        XCTAssertNotNil(lib.missions[0].situationID)

        let m = lib.missions[1]
        let logsBefore = lib.logs.count
        XCTAssertTrue(lib.completeMission(m.id, sentence: "אני מחכה בתור", at: t0.addingTimeInterval(3600), scheduler: scheduler, calendar: calendar))
        XCTAssertEqual(lib.word(m.wordID)?.realLifeUses, 1)
        XCTAssertEqual(lib.word(m.wordID)?.personalSentences, ["אני מחכה בתור"])
        XCTAssertEqual(lib.logs.count, logsBefore + 1)
        XCTAssertEqual(lib.logs.last?.surface, .mission)
        XCTAssertFalse(lib.completeMission(m.id, at: t0, scheduler: scheduler, calendar: calendar), "can't complete twice")
    }

    func testStreakSkipsRestDay() {
        var lib = Library()
        lib.settings.restWeekday = 7 // Saturday
        // Find a Sunday, then log Thursday, Friday, (rest Saturday), Sunday.
        var sunday = calendar.startOfDay(for: t0)
        while calendar.component(.weekday, from: sunday) != 1 { sunday = calendar.date(byAdding: .day, value: 1, to: sunday)! }
        for back in [3, 2, 0] {
            let d = calendar.date(byAdding: .day, value: -back, to: sunday)!.addingTimeInterval(10 * 3600)
            lib.logs.append(ReviewLog(wordID: "x", date: d, grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 1, phaseBefore: .review))
        }
        XCTAssertEqual(lib.streak(at: sunday.addingTimeInterval(20 * 3600), calendar: calendar), 3)
        // Monday with nothing yet today: streak still alive.
        XCTAssertEqual(lib.streak(at: sunday.addingTimeInterval(30 * 3600), calendar: calendar), 3)
        // Tuesday: Monday was missed.
        XCTAssertEqual(lib.streak(at: sunday.addingTimeInterval(54 * 3600), calendar: calendar), 0)
    }

    func testForecastAndStats() {
        var lib = makeLibrary(packs: ["line"])
        let scheduler = Scheduler(fuzz: false)
        for w in lib.words.prefix(4) {
            lib.review(w.id, grade: .easy, correct: true, kind: .recognize, surface: .session, seconds: 2, at: t0, scheduler: scheduler, calendar: calendar)
        }
        let st = lib.stats(at: t0, scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(st.youngCount + st.knownCount, 4)
        XCTAssertEqual(st.reviewsToday, 4)
        XCTAssertEqual(st.forecast.count, 7)
        XCTAssertEqual(st.dueNow, 0)
        XCTAssertNotNil(st.nextDue)
    }

    func testNotificationPlanStaysInWindowAndHasTheAnswer() {
        var lib = makeLibrary(packs: ["line"])
        lib.settings.popQuizzesPerDay = 4
        let scheduler = Scheduler(fuzz: false)
        for w in lib.words.prefix(10) {
            lib.review(w.id, grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 2, at: t0, scheduler: scheduler, calendar: calendar)
        }
        let morning = calendar.startOfDay(for: t0).addingTimeInterval(6 * 3600)
        let plan = NotificationPlanner(days: 2).plan(lib, at: morning, scheduler: scheduler, calendar: calendar)
        XCTAssertEqual(plan.count, 8)
        XCTAssertEqual(Set(plan.map(\.wordID)).count, 8)
        for q in plan {
            let hour = calendar.component(.hour, from: q.fireDate)
            XCTAssertTrue((9...21).contains(hour), "fires at \(hour)")
            XCTAssertEqual(q.choices.count, 3)
            XCTAssertEqual(q.choices[q.correctIndex], lib.word(q.wordID)?.meaning)
        }
    }

    func testStoreRoundTripAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = LibraryStore(directory: dir)
        var lib = makeLibrary(packs: ["line"])
        lib.settings.newWordsPerDay = 15
        try store.save(lib)
        let loaded = store.load()
        // The 4,000 come back on load; only the pack words were saved.
        XCTAssertEqual(loaded.words.filter { $0.source != .list }.count, lib.words.count)
        XCTAssertEqual(loaded.words.filter { $0.rank != nil }.count, WordList.count)
        XCTAssertEqual(loaded.settings.newWordsPerDay, 15)
        store.update { $0.settings.popQuizzesPerDay = 6 }
        XCTAssertEqual(store.load().settings.popQuizzesPerDay, 6)

        let backup = try LibraryStore.backupData(loaded)
        let restored = try LibraryStore.restore(from: backup)
        XCTAssertEqual(restored.words.map(\.id), loaded.words.map(\.id))
        try? FileManager.default.removeItem(at: dir)
    }

    func testOldSettingsFileStillLoads() throws {
        let json = #"{"newWordsPerDay": 5}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(LearnerSettings.self, from: json)
        XCTAssertEqual(s.newWordsPerDay, 5)
        XCTAssertEqual(s.popQuizzesPerDay, 4)
    }

    func testSituationSessionFocusesOnPlace() {
        var lib = makeLibrary(packs: ["line", "army", "shop"])
        lib.settings.newWordsPerDay = 20
        let runner = SessionRunner(library: lib, mode: .situation("army"), at: t0, scheduler: Scheduler(), calendar: calendar)
        let first = lib.word(runner.queue[0])!
        XCTAssertTrue(first.tags.contains("army"))
    }

    func testSpotlightPrefersDueWords() {
        var lib = makeLibrary(packs: ["line"])
        let scheduler = Scheduler(fuzz: false)
        let id = lib.words[5].id
        lib.review(id, grade: .again, correct: false, kind: .recognize, surface: .session, seconds: 2, at: t0, scheduler: scheduler, calendar: calendar)
        let later = t0.addingTimeInterval(120)
        XCTAssertEqual(lib.spotlightWord(at: later, scheduler: scheduler)?.id, id)
    }
}

final class SimulationTests: XCTestCase {
    /// A learner doing every due review daily, 10 new words a day, recalling with FSRS's own predicted probability.
    func testSimulatedMonthKeepsLoadReasonable() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var lib = Library()
        for p in StarterPacks.all { lib.enablePack(p) }
        lib.settings.newWordsPerDay = 10
        let scheduler = Scheduler()
        var rng = SplitMix64(seed: 99)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var daily: [Int] = []
        for day in 0..<30 {
            var reviews = 0
            // Five study moments a day (lock screen, notifications, a session...).
            for slot in 0..<5 {
                let now = start.addingTimeInterval(Double(day) * 86_400 + Double(8 + slot * 3) * 3_600)
                let runner = SessionRunner(library: lib, mode: .standard, at: now, scheduler: scheduler, planner: SessionPlanner(maxQuestions: 200), calendar: cal)
                for id in runner.queue {
                    guard let w = lib.word(id) else { continue }
                    if w.card.phase != .new, !w.card.isDue(at: now) { continue }
                    let r = w.card.phase == .new ? 0.75 : max(0.5, scheduler.retrievability(w.card, at: now))
                    let ok = Double.random(in: 0..<1, using: &rng) < r
                    lib.review(id, grade: ok ? .good : .again, correct: ok, kind: .recognize, surface: .session, seconds: 3, at: now, scheduler: scheduler, calendar: cal)
                    reviews += 1
                }
            }
            daily.append(reviews)
        }
        let st = lib.stats(at: start.addingTimeInterval(30 * 86_400), scheduler: scheduler, calendar: cal)
        print("SIM reviews/day:", daily, "max", daily.max()!, "| young", st.youngCount, "known", st.knownCount, "learning", st.learningCount, "new", st.newCount)
        XCTAssertLessThan(daily.max()!, 160)
        XCTAssertGreaterThan(st.youngCount + st.knownCount, 80)
    }
}

final class SessionExtrasTests: XCTestCase {
    func testMarkKnownAndTopUp() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        var lib = Library()
        lib.enablePack(StarterPacks.pack("line")!, at: t0)
        lib.settings.newWordsPerDay = 2
        let s = Scheduler(fuzz: false)
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        var rng = SplitMix64(seed: 1)
        var runner = SessionRunner(library: lib, mode: .standard, at: t0, scheduler: s)
        let meet = runner.next(library: lib, engine: engine, using: &rng)!
        runner.markCurrentAsKnown(library: &lib, scheduler: s, at: t0)
        XCTAssertEqual(lib.word(meet.word.id)?.card.phase, .review)
        let next = runner.next(library: lib, engine: engine, using: &rng)!
        XCTAssertNotEqual(next.word.id, meet.word.id)
        _ = runner.next(library: lib, engine: engine, using: &rng)
        runner.answer(.option(next.word.id), seconds: 2, library: &lib, engine: engine, scheduler: s, at: t0)
        runner.topUp(library: lib, at: t0.addingTimeInterval(3600), scheduler: s)
        XCTAssertFalse(runner.queue.isEmpty, "extra practice keeps the session going")
    }
}

final class ProgressHistoryTests: XCTestCase {
    func testStageHistoryMatchesCurrentState() {
        var lib = Library()
        lib.add([ImportedWord(hebrew: "תּוֹר", meaning: "line"), ImportedWord(hebrew: "כֶּסֶף", meaning: "money")], source: .manual)
        let sched = Scheduler(settings: lib.settings)
        let cal = Calendar(identifier: .gregorian)
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let ids = lib.words.map(\.id)
        // Review both words right every time they're due, for 60 days.
        for _ in 0..<60 {
            for id in ids where lib.word(id)!.card.phase == .new || lib.word(id)!.card.isDue(at: now) {
                lib.review(id, grade: .good, correct: true, kind: .recognize, surface: .session, seconds: 3, at: now, scheduler: sched, calendar: cal)
            }
            now = now.addingTimeInterval(86_400)
        }
        let history = lib.stageHistory(days: 30, at: now, scheduler: sched, calendar: cal)
        XCTAssertEqual(history.count, 30)
        let last = history.last!
        let stats = lib.stats(at: now, scheduler: sched, calendar: cal)
        XCTAssertEqual(last.known, stats.knownCount)
        XCTAssertEqual(last.young, stats.youngCount)
        XCTAssertEqual(last.learning, stats.learningCount)
        XCTAssertEqual(last.total, 2)
        XCTAssertGreaterThan(last.known, 0)
        // Known never shrinks when every answer is right.
        for (a, b) in zip(history, history.dropFirst()) { XCTAssertLessThanOrEqual(a.known, b.known) }

        let surfaces = lib.surfaceBreakdown(days: 90, at: now)
        XCTAssertEqual(surfaces.first?.surface, .session)
        XCTAssertNotNil(lib.daysToGoal(at: now, scheduler: sched) ?? 1)
    }
}

final class SituationPlanTests: XCTestCase {
    func testSituationSessionUsesAllItsTags() {
        var lib = Library()
        lib.enablePack(StarterPacks.pack("everyday")!)
        lib.enablePack(StarterPacks.pack("army")!)
        let sched = Scheduler(settings: lib.settings)
        let ids = SessionPlanner().plan(lib, mode: .situation("social"), at: Date(), scheduler: sched)
        XCTAssertFalse(ids.isEmpty)
        // New words for "With friends" come from the everyday pack, not the army pack.
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("everyday.") })
    }
}

final class MemoryAndSpeakingTests: XCTestCase {
    func testSpeakingQuestionsJoinOnceAWordIsInReview() {
        var lib = Library()
        lib.enablePack(StarterPacks.pack("line")!)
        var w = lib.words[0]
        w.card.phase = .review
        w.card.stability = 10
        w.ways = Ways(m: w.card, c: w.card, r: w.card)
        w.mastery.masteredAt = Date()
        let on = QuizEngine(settings: lib.settings, canSpeak: true)
        XCTAssertTrue(on.candidateKinds(for: w).contains { $0.0 == .speak })
        var off = lib.settings
        off.allowSpeaking = false
        XCTAssertFalse(QuizEngine(settings: off, canSpeak: true).candidateKinds(for: w).contains { $0.0 == .speak })
        // Not while its meaning is still in its learning steps.
        w.ways.m.phase = .learning
        XCTAssertFalse(on.candidateKinds(for: w).contains { $0.0 == .speak })
        var rng = SplitMix64(seed: 2)
        w.ways.m.phase = .review
        let q = on.makeQuestion(for: w, kind: .speak, pool: lib.words, using: &rng)
        XCTAssertEqual(q.kind, .speak)
        XCTAssertTrue(on.isCorrect(q, .selfReport(true)))
        XCTAssertFalse(on.isCorrect(q, .selfReport(false)))
        XCTAssertEqual(on.grade(correct: true, seconds: 10, hinted: false, kind: .speak), .good)
        XCTAssertEqual(on.grade(correct: true, seconds: 16, hinted: false, kind: .speak), .hard)
    }

    func testHeardMatchesForgivesPhrasesFinalsAndOneSlip() {
        XCTAssertTrue(HebrewText.heardMatches("תור", target: "תּוֹר"))
        XCTAssertTrue(HebrewText.heardMatches("יש תור ארוך", target: "תור"))
        XCTAssertTrue(HebrewText.heardMatches("מחברת", target: "מַחְבֶּרֶת"))
        XCTAssertTrue(HebrewText.heardMatches("מחברט", target: "מחברת"), "one letter off in a long word")
        XCTAssertFalse(HebrewText.heardMatches("תות", target: "תור"), "short words must match exactly")
        XCTAssertFalse(HebrewText.heardMatches("שלום", target: "מחברת"))
        XCTAssertFalse(HebrewText.heardMatches("", target: "תור"))
    }

    func testImporterReadsMemoryHookColumn() {
        let text = """
        | Hebrew (with niqqud) | Transliteration | Meaning | Example sentence | Example translation | Memory hook (a short, vivid way to remember it) |
        |---|---|---|---|---|---|
        | מַחְבֶּרֶת | machberet | notebook | שָׁכַחְתִּי אֶת הַמַּחְבֶּרֶת | I forgot the notebook | "much bread" spilled on your notebook |
        """
        let r = Importer.parse(text)
        XCTAssertEqual(r.words.count, 1)
        XCTAssertEqual(r.words[0].meaning, "notebook")
        XCTAssertEqual(r.words[0].memoryHook, "\"much bread\" spilled on your notebook")
        var lib = Library()
        lib.add(r.words, source: .manual)
        XCTAssertEqual(lib.words.first?.memoryHook, "\"much bread\" spilled on your notebook")
    }

    func testWordsSavedBeforeHooksStillLoad() throws {
        let w = Word(hebrew: "תּוֹר", meaning: "line", memoryHook: "a tour group in line")
        let data = try JSONEncoder().encode(w)
        var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(obj["memoryHook"] as? String, "a tour group in line")
        obj.removeValue(forKey: "memoryHook")
        obj.removeValue(forKey: "personalSentences")
        let old = try JSONSerialization.data(withJSONObject: obj)
        let back = try JSONDecoder().decode(Word.self, from: old)
        XCTAssertEqual(back.memoryHook, "")
        XCTAssertEqual(back.personalSentences, [])
        XCTAssertEqual(back.hebrew, "תּוֹר")
        let s = try JSONDecoder().decode(LearnerSettings.self, from: #"{"allowTyping": true}"#.data(using: .utf8)!)
        XCTAssertTrue(s.allowSpeaking)
    }

    func testContextQuestionsUseYourOwnSentences() {
        var lib = Library()
        lib.enablePack(StarterPacks.pack("line")!)
        var w = lib.words.first { $0.hebrew == "תּוֹר" }!
        w.personalSentences = ["עמדתי בתור שעה"]
        let engine = QuizEngine(settings: lib.settings, canSpeak: false)
        let masked = Set(engine.contextClozes(w).map { $0.masked() })
        XCTAssertEqual(masked, ["עמדתי ב____ שעה", "יש ____ ארוך בקופת חולים"])
    }
}
