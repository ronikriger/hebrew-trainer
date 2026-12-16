import XCTest
@testable import HebrewCore

/// The iPhone app and the web app share one progress file. `Fixtures/web_sync.json` was written by the
/// real web app (every field in use); these tests read it, write it back, and merge copies the way sync does.
/// With `WEBSYNC_WRITE=1`, `Fixtures/swift_sync.json` is written for the web app's own test of the reverse.
final class WebSyncTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

    func webFile() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("web_sync.json"))
        return try XCTUnwrap(try WebFormat.unpack(data))
    }

    func freshLibrary() -> Library {
        var lib = Library()
        lib.mergeWordList()
        return lib
    }

    /// JSON values equal, numbers compared as numbers.
    func same(_ a: Any?, _ b: Any?, _ path: String = "") -> String? {
        switch (a, b) {
        case (nil, nil): return nil
        case let (x as [String: Any], y as [String: Any]):
            for k in Set(x.keys).union(y.keys) { if let d = same(x[k], y[k], path + "." + k) { return d } }
            return nil
        case let (x as [Any], y as [Any]):
            guard x.count == y.count else { return "\(path): \(x.count) vs \(y.count) items" }
            for i in x.indices { if let d = same(x[i], y[i], path + "[\(i)]") { return d } }
            return nil
        case let (x as String, y as String): return x == y ? nil : "\(path): \(x) vs \(y)"
        default:
            if let x = JSONValue.num(a), let y = JSONValue.num(b) { return abs(x - y) < 1e-6 ? nil : "\(path): \(x) vs \(y)" }
            return "\(path): \(String(describing: a)) vs \(String(describing: b))"
        }
    }

    func body(_ lib: Library, _ webID: String, at: Double) -> [String: Any]? {
        guard let i = WebSync.localIndex(webID, in: lib) else { return nil }
        var w = lib.words[i]
        WebSync.mapIDs(&w.mastery) { WebSync.webID($0, in: lib) }
        return WebFormat.body(of: w, at: at)
    }

    func testReadsEverythingTheWebAppWrote() throws {
        let m = try webFile()
        var sync = WebSync()
        var lib = freshLibrary()
        let n = sync.merge(m, into: &lib, now: Date())
        XCTAssertGreaterThan(n, 10)
        let W = try XCTUnwrap(m["W"] as? [String: Any])
        XCTAssertEqual(W.count, 12)
        for (id, any) in W {
            let web = try XCTUnwrap(any as? [String: Any])
            let mine = try XCTUnwrap(body(lib, id, at: JSONValue.num(web["at"]) ?? 0), "no word here for \(id)")
            if JSONValue.bool(web["own"]), lib.words[WebSync.localIndex(id, in: lib)!].source == .list {
                // Your own word that took a list word's place on the web: here its progress goes on the list word.
                for k in ["c", "m", "hook", "mine", "hidden", "uses", "at"] { XCTAssertNil(same(web[k], mine[k], id + "." + k)) }
            } else {
                // This file is from before the ways were separate: here each word's ways come from its card.
                var mine = mine
                if web["k"] == nil { mine["k"] = nil }
                XCTAssertNil(same(web, mine, id), "word \(id) differs")
            }
        }
        // Every kind of progress came across.
        let t1 = try XCTUnwrap(lib.word("t1"))
        XCTAssertNotNil(t1.mastery.knewAt)
        XCTAssertEqual(t1.mastery.spotCheck, true)
        XCTAssertEqual(lib.word("t2")?.mastery.spotCheck, false)
        XCTAssertTrue(lib.word("t5")?.mastery.sortedUnknown ?? false)
        XCTAssertTrue(lib.words.contains { $0.mastery.blocked?.sides == "mc" })
        XCTAssertTrue(lib.words.contains { $0.mastery.confusedWith.count == 2 })
        XCTAssertTrue(lib.words.contains { $0.suspended && $0.realLifeUses == 3 && !$0.memoryHook.isEmpty && $0.mastery.slippedOn != nil })
        XCTAssertTrue(lib.words.contains { $0.mastery.usedOn != nil && $0.personalSentences.count == 1 })
        // Settings, days on the other device, and a deletion.
        XCTAssertEqual(lib.settings.newWordsPerDay, 15)
        XCTAssertEqual(lib.settings.sessionSeconds, 45)
        XCTAssertEqual(lib.settings.desiredRetention, 0.95, accuracy: 1e-9)
        XCTAssertEqual(lib.settings.niqqudFadeDays, 21)
        XCTAssertTrue(lib.settings.allowTyping)
        XCTAssertFalse(lib.settings.allowListening)
        XCTAssertEqual(lib.settings.restWeekday, 6, "web 5 = Friday = weekday 6 here")
        XCTAssertEqual(lib.settings.enabledPacks, ["line", "shop"])
        XCTAssertEqual(lib.syncedDays?["2026-12-01"], 12)
        XCTAssertNotNil(sync.state.deleted["own-deleted-1"])
    }

    func testWritesWhatItReadsBackExactly() throws {
        var a = WebSync(), lib = freshLibrary()
        a.merge(try webFile(), into: &lib, now: Date())
        // Practice here too, so the file has this app's own changes as well.
        let now = Date()
        let rec = try XCTUnwrap(lib.words.firstIndex { $0.rank == 40 })
        lib.words[rec].card.phase = .review
        lib.words[rec].card.stability = 9.87654321
        lib.words[rec].card.difficulty = 4.2
        lib.words[rec].card.reps = 3
        lib.words[rec].card.due = now.addingTimeInterval(86_400 * 9)
        lib.words[rec].card.lastReview = now.addingTimeInterval(-60)
        lib.words[rec].mastery.checks = [MasteryCheck(day: 1070, kind: .build), MasteryCheck(day: 1072, kind: .read)]
        lib.words[rec].mastery.confusedWith = ["t41"]
        lib.words[rec].ways = Ways.from(card: lib.words[rec].card, shown: [.produce, .context], knew: false)
        lib.words[rec].record = [RecordEntry(t: Int(now.timeIntervalSince1970) - 60, code: "b", g: 3, x: 41)]
        _ = lib.add([ImportedWord(hebrew: "כַּפִּית", plain: "כפית", transliteration: "kapit", meaning: "teaspoon (test)", notes: "f.", example: Example(hebrew: "יש כפית?", english: "Is there a spoon?"), tags: ["home"], memoryHook: "a cup-it")], source: .imported)
        a.stamp(lib, now: now)
        let data = WebFormat.json(a.payload(lib, now: now))
        if ProcessInfo.processInfo.environment["WEBSYNC_WRITE"] == "1" {
            try data.write(to: Self.fixtures.appendingPathComponent("swift_sync.json"))
        }
        // A second device reads it and has exactly the same words.
        var b = WebSync(), lib2 = freshLibrary()
        b.merge(try XCTUnwrap(try WebFormat.unpack(data)), into: &lib2, now: now)
        let W = try XCTUnwrap(try WebFormat.unpack(data)?["W"] as? [String: Any])
        XCTAssertGreaterThan(W.count, 12)
        for (id, any) in W {
            let at = JSONValue.num((any as? [String: Any])?["at"]) ?? 0
            XCTAssertNil(same(body(lib, id, at: at), body(lib2, id, at: at), id))
        }
        XCTAssertEqual(lib2.settings.newWordsPerDay, 15)
        XCTAssertTrue(lib2.words.contains { $0.isOwn && $0.meaning == "teaspoon (test)" && $0.memoryHook == "a cup-it" && $0.examples.first?.hebrew == "יש כפית?" })
    }

    func testTheNewerChangeOfEachWordWins() throws {
        var sync = WebSync(), lib = freshLibrary()
        let i = try XCTUnwrap(lib.index(of: "t10"))
        let t0 = Date(timeIntervalSince1970: 1_797_000_000)
        lib.words[i].card.phase = .review
        lib.words[i].card.reps = 2
        lib.words[i].card.lastReview = t0.addingTimeInterval(3_600)
        sync.stamp(lib, now: t0.addingTimeInterval(7_200))
        XCTAssertEqual(sync.state.changed["t10"], WebFormat.ms(t0.addingTimeInterval(3_600)), "dated by its last answer")
        func remote(at: Date, reps: Int) -> [String: Any] {
            ["app": "hebrew-trainer", "v": 2, "W": ["t10": ["v": 2, "at": WebFormat.ms(at), "c": ["ph": "review", "S": 5, "D": 5, "due": WebFormat.ms(at) + 1, "reps": reps]]]]
        }
        XCTAssertEqual(sync.merge(remote(at: t0, reps: 1), into: &lib), 0, "an older copy changes nothing")
        XCTAssertEqual(lib.words[i].card.reps, 2)
        XCTAssertEqual(sync.merge(remote(at: t0.addingTimeInterval(9_000), reps: 7), into: &lib), 1)
        XCTAssertEqual(lib.words[i].card.reps, 7)
        // Merged words aren't counted as changed here the next time.
        let before = sync.state.changed["t10"]
        sync.stamp(lib, now: t0.addingTimeInterval(10_000))
        XCTAssertEqual(sync.state.changed["t10"], before)
        // A change that isn't an answer (hiding the word) is dated now, once this device has synced.
        sync.state.lastSync = 1
        lib.words[i].suspended = true
        sync.stamp(lib, now: t0.addingTimeInterval(20_000))
        XCTAssertEqual(sync.state.changed["t10"], WebFormat.ms(t0.addingTimeInterval(20_000)))
    }

    func testAJoiningDeviceDoesNotOutrankSyncedPractice() throws {
        var sync = WebSync(), lib = freshLibrary()
        let i = try XCTUnwrap(lib.index(of: "t1"))
        lib.words[i].memoryHook = "set before sync was on"
        let id = lib.words[i].id
        sync.stamp(lib)
        XCTAssertEqual(sync.state.changed[id], 1)
        let m = try webFile()
        sync.merge(m, into: &lib)
        XCTAssertEqual(lib.words[i].card.reps, 1, "the practice synced from the web app is kept")
        // Words only this device has still go up.
        XCTAssertTrue(sync.remoteLacks(["app": "hebrew-trainer", "v": 2, "W": [String: Any]()], library: lib))
    }

    func testSendsAgainWhenTheOtherCopyLacksSomething() throws {
        var sync = WebSync(), lib = freshLibrary()
        let m = try webFile()
        sync.merge(m, into: &lib)
        sync.stamp(lib)
        XCTAssertFalse(sync.remoteLacks(m, library: lib), "nothing new here")
        let i = try XCTUnwrap(lib.index(of: "t100"))
        lib.words[i].mastery.knewAt = Date()
        sync.stamp(lib)
        XCTAssertTrue(sync.remoteLacks(m, library: lib))
        XCTAssertTrue(sync.remoteLacks(nil, library: lib))
    }

    func testDeletedOwnWordsStayDeletedEverywhere() throws {
        var sync = WebSync(), lib = freshLibrary()
        _ = lib.add([ImportedWord(hebrew: "זִגְזַגּוֹן", meaning: "zigzag thing (test)")], source: .manual)
        let id = try XCTUnwrap(lib.words.first { $0.meaning == "zigzag thing (test)" }?.id)
        sync.stamp(lib)
        let old = sync.payload(lib)
        lib.delete(id)
        sync.stamp(lib)
        XCTAssertNotNil(sync.state.deleted[id])
        XCTAssertNotNil((sync.payload(lib)["DEL"] as? [String: Any])?[id])
        sync.merge(old, into: &lib)
        XCTAssertNil(lib.word(id), "an older copy doesn't bring it back")
        // And a deletion made on the other device removes it here.
        var other = WebSync(), lib2 = freshLibrary()
        other.merge(old, into: &lib2)
        XCTAssertNotNil(lib2.word(id))
        other.merge(sync.payload(lib), into: &lib2)
        XCTAssertNil(lib2.word(id))
        // A word on the 4,000 list deleted on the web app is hidden here, not removed.
        let t = try XCTUnwrap(lib2.index(of: "t50"))
        other.merge(["app": "hebrew-trainer", "v": 2, "W": [String: Any](), "DEL": ["t50": WebFormat.ms(Date())]], into: &lib2)
        XCTAssertTrue(lib2.words[t].suspended)
    }

    func testSendingKeepsWhatOnlyOtherDevicesKnow() throws {
        var sync = WebSync(), lib = freshLibrary()
        var m = try webFile()
        var W = try XCTUnwrap(m["W"] as? [String: Any])
        W["mystery.9"] = ["v": 2, "at": 5.0, "hook": "kept"]
        m["W"] = W
        m["META"] = ["missions": [], "mday": "2026-12-14", "intro": ["2026-12-14": 3]]
        m["mAt"] = 1_797_000_000_000.0
        sync.merge(m, into: &lib)
        let i = try XCTUnwrap(lib.index(of: "t100"))
        lib.words[i].mastery.knewAt = Date()
        sync.stamp(lib)
        let out = sync.payload(lib, base: m)
        let oW = try XCTUnwrap(out["W"] as? [String: Any])
        XCTAssertNotNil(oW["mystery.9"], "a word this app doesn't know stays in the file")
        XCTAssertNotNil((oW["t100"] as? [String: Any])?["m"], "this device's change is in")
        for id in W.keys { XCTAssertNotNil(oW[id], id) }
        XCTAssertEqual((out["META"] as? [String: Any])?["mday"] as? String, "2026-12-14")
        XCTAssertEqual(JSONValue.num(out["mAt"]), 1_797_000_000_000)
    }

    func testSettingsUseTheirOwnTimeNotTheDailyNotes() throws {
        var sync = WebSync(), lib = freshLibrary()
        sync.stamp(lib)
        var m = try webFile()
        m["sAt"] = 1_000.0
        m["mAt"] = 9_000_000_000_000.0
        sync.merge(m, into: &lib)
        XCTAssertEqual(lib.settings.newWordsPerDay, 15, "this device never changed its settings")
        lib.settings.newWordsPerDay = 7
        sync.stamp(lib, now: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(sync.state.metaAt, 2_000)
        sync.merge(m, into: &lib)
        XCTAssertEqual(lib.settings.newWordsPerDay, 7, "a later change here isn't undone by newer daily notes")
        XCTAssertTrue(sync.remoteLacks(m, library: lib))
    }

    func testSettingsFromTheOtherDeviceWinTheFirstTimeThenTheNewerChange() throws {
        var sync = WebSync(), lib = freshLibrary()
        lib.settings.newWordsPerDay = 5
        sync.stamp(lib)
        XCTAssertEqual(sync.state.metaAt, 0)
        sync.merge(try webFile(), into: &lib)
        XCTAssertEqual(lib.settings.newWordsPerDay, 15)
        lib.settings.newWordsPerDay = 8
        sync.stamp(lib, now: Date().addingTimeInterval(60))
        let p = sync.payload(lib)
        XCTAssertEqual(JSONValue.int((p["S"] as? [String: Any])?["newPerDay"]), 8)
        XCTAssertGreaterThan(JSONValue.num(p["sAt"]) ?? 0, 0)
        sync.merge(try webFile(), into: &lib)
        XCTAssertEqual(lib.settings.newWordsPerDay, 8, "an older settings change doesn't win")
    }

    func testPhrasesOnTheListKeepTheWebAppsIDs() throws {
        var sync = WebSync(), lib = freshLibrary()
        sync.merge(try webFile(), into: &lib)
        let pairs = PackAliases.listID.filter { lib.index(of: $0.key) == nil }
        XCTAssertGreaterThan(pairs.count, 50)
        // line.* phrases from the web landed on the list words here, and go back out under the web's ids.
        sync.stamp(lib)
        let W = try XCTUnwrap(sync.payload(lib)["W"] as? [String: Any])
        for (web, here) in PackAliases.listID where sync.state.changed[here] != nil && lib.index(of: web) == nil {
            XCTAssertNotNil(W[web], "\(here) goes out as \(web)")
            XCTAssertNil(W[here])
        }
        // Spelling check: each pair really is the same word.
        let list = Dictionary(uniqueKeysWithValues: lib.words.filter { $0.source == .list }.map { ($0.id, $0.key) })
        for (web, here) in PackAliases.listID {
            guard let w = WebFormat.packWord(id: web, now: Date()), let k = list[here] else { continue }
            XCTAssertEqual(w.key, k, "\(web) and \(here)")
        }
    }

    func testStreakCountsDaysOnOtherDevices() throws {
        var lib = freshLibrary()
        let cal = Calendar.current
        let now = Date()
        lib.syncedDays = [:]
        for back in 0..<4 { lib.syncedDays?[DayKey.of(cal.date(byAdding: .day, value: -back, to: now)!)] = 5 }
        lib.settings.restWeekday = nil
        XCTAssertEqual(lib.streak(at: now), 4)
        XCTAssertEqual(lib.heatmap(days: 4, at: now).map(\.count), [5, 5, 5, 5])
    }

    func testCompressedFileFromTheWebApp() throws {
        #if canImport(Darwin)
        let packed = try Data(contentsOf: Self.fixtures.appendingPathComponent("web_sync_packed.json"))
        let m = try XCTUnwrap(try WebFormat.unpack(packed))
        XCTAssertNil(same(m["W"], try webFile()["W"]))
        // And this app's compressed file reads back the same.
        let p: [String: Any] = ["app": "hebrew-trainer", "v": 2, "W": ["t1": ["v": 2, "at": 1.0]]]
        let mine = WebFormat.pack(p)
        XCTAssertNil(same(try WebFormat.unpack(mine), p))
        // For CI: a file this app compressed, checked with a standard raw-DEFLATE reader (as browsers use).
        if let out = ProcessInfo.processInfo.environment["WEBSYNC_PACKED_OUT"] { try mine.write(to: URL(fileURLWithPath: out)) }
        #else
        throw XCTSkip("DEFLATE comes from Apple's Foundation; this runs on the Mac build")
        #endif
    }
}
