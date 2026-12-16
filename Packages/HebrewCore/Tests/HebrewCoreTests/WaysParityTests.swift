import XCTest
@testable import HebrewCore

/// The web app's engine (web/src/core.js) and this one must agree. `web/test/make_cases.js` runs answers through the
/// web engine and writes what it got into `web/test/cases.json`; these tests replay the same answers here.
final class WaysParityTests: XCTestCase {
    static let casesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("web/test/cases.json")

    static let cases: [String: Any] = {
        guard let data = try? Data(contentsOf: casesURL), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return o
    }()

    static let day: Double = 86_400_000
    static func date(_ ms: Any?) -> Date { Date(timeIntervalSince1970: ((ms as? NSNumber)?.doubleValue ?? 0) / 1000) }
    static func sod(_ ms: Double) -> Date { Date(timeIntervalSince1970: (ms - ms.truncatingRemainder(dividingBy: day)) / 1000) }

    func assertCard(_ got: [Double], _ want: Any?, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let w = (want as? [Any])?.map { ($0 as? NSNumber)?.doubleValue ?? .nan } ?? []
        XCTAssertEqual(got.count, w.count, "\(what): \(got) vs \(w)", file: file, line: line)
        for (i, (a, b)) in zip(got, w).enumerated() {
            let tol = i == 1 || i == 2 ? 2e-4 : 1.5
            XCTAssertEqual(a, b, accuracy: tol, "\(what) field \(i): \(got) vs \(w)", file: file, line: line)
        }
    }

    func assertWays(_ k: Ways, _ want: Any?, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let got = WayPacking.pack(k), w = want as? [String: Any] ?? [:]
        XCTAssertEqual(Set(got.keys), Set(w.keys), "\(what): ways started", file: file, line: line)
        for (x, c) in got { assertCard(c, w[x], "\(what) way \(x)", file: file, line: line) }
    }

    func testCasesFileIsThere() {
        XCTAssertFalse(Self.cases.isEmpty, "web/test/cases.json is missing: run node web/test/make_cases.js")
    }

    func testAnswersInEachWayMatchTheWebEngine() throws {
        let seqs = try XCTUnwrap(Self.cases["sequences"] as? [[String: Any]])
        var n = 0
        for (si, s) in seqs.enumerated() {
            var sched = Scheduler(retention: (s["ret"] as? NSNumber)?.doubleValue ?? 0.9)
            sched.parameters = try XCTUnwrap(FSRSParameters(webFit: s["P"]))
            var k = Ways()
            for (i, st) in (s["steps"] as? [[String: Any]] ?? []).enumerated() {
                let t = Self.date(st["t"])
                if let days = (st["knew"] as? NSNumber)?.doubleValue {
                    k = Ways.knew(k, days: days, at: t)
                    assertWays(k, st["after"], "sequence \(si) step \(i) (knew)")
                    continue
                }
                let way = try XCTUnwrap(Side(rawValue: st["x"] as? String ?? ""))
                let g = try XCTUnwrap(Grade(rawValue: (st["g"] as? NSNumber)?.intValue ?? 0))
                let seed = UInt64((st["seed"] as? NSNumber)?.intValue ?? 0)
                k = sched.answer(k, way: way, grade: g, at: t, seed: seed)
                assertWays(k, st["after"], "sequence \(si) step \(i)")
                let tms = (st["t"] as? NSNumber)?.doubleValue ?? 0
                assertCard(WayPacking.pack(sched.summary(k, startOfDay: Self.sod(tms))), st["summary"], "sequence \(si) step \(i) summary")
                let pms = (st["probe"] as? NSNumber)?.doubleValue ?? 0, probe = Self.date(st["probe"])
                XCTAssertEqual(sched.dueWay(k, at: probe, startOfDay: Self.sod(pms))?.rawValue ?? "", st["dueWay"] as? String, "sequence \(si) step \(i) due way")
                XCTAssertEqual(sched.recall(k, at: probe), (st["recall"] as? NSNumber)?.doubleValue ?? -1, accuracy: 2e-6, "sequence \(si) step \(i) recall")
                n += 1
                if testRun?.failureCount ?? 0 > 10 { return }
            }
        }
        XCTAssertGreaterThan(n, 2000)
    }

    func testRecordsReplayAndFoldLikeTheWebEngine() throws {
        let recs = try XCTUnwrap(Self.cases["records"] as? [[String: Any]])
        let sched = Scheduler()
        for (i, r) in recs.enumerated() {
            let L = (r["L"] as? [[Any]] ?? []).map { e in
                RecordEntry(t: (e[0] as? NSNumber)?.intValue ?? 0, code: e[1] as? String ?? "", g: (e[2] as? NSNumber)?.intValue ?? 0, x: (e[3] as? NSNumber)?.intValue ?? 0)
            }
            let lb = r["LB"] as? [String: Any]
            let base = lb.map { RecordBase(t: ($0["t"] as? NSNumber)?.intValue ?? 0, ways: WayPacking.unpack(ways: $0["k"])) }
            XCTAssertNotNil(base, "record \(i) was folded")
            let k = AnswerRecord.replay(L, base: base, scheduler: sched)
            assertWays(k, r["replayed"], "record \(i)")
            assertWays(k, r["live"], "record \(i) against the live cards")
        }
    }

    func testTypedAnswersAreJudgedLikeTheWebEngine() throws {
        let cases = try XCTUnwrap(Self.cases["judge"] as? [[String: Any]])
        let others = ["בית": "house", "ספר": "book", "שלום": "peace"]
        for c in cases {
            let typed = c["typed"] as? String ?? "", sp = c["spellings"] as? [String] ?? []
            let j = Judge.typed(typed, spellings: sp, others: Dictionary(uniqueKeysWithValues: others.map { (Judge.key($0.key), $0.value) }))
            let o = c["out"] as? [String: Any] ?? [:]
            XCTAssertEqual(j.ok, o["ok"] as? Bool, "\(typed) vs \(sp): ok")
            XCTAssertEqual(j.slip, o["slip"] as? Bool ?? false, "\(typed) vs \(sp): slip")
            XCTAssertEqual(j.variant, o["variant"] as? String, "\(typed) vs \(sp): variant")
            XCTAssertEqual(j.other, o["other"] as? String, "\(typed) vs \(sp): other")
        }
        for c in try XCTUnwrap(Self.cases["tiles"] as? [[String: Any]]) {
            let j = Judge.tiles(c["placed"] as? [String] ?? [], target: c["target"] as? [String] ?? [])
            let o = c["out"] as? [String: Any] ?? [:]
            XCTAssertEqual(j.ok, o["ok"] as? Bool)
            XCTAssertEqual(j.slip, o["slip"] as? Bool ?? false)
        }
    }

    func testNewWordsPerDayLikeTheWebEngine() throws {
        for c in try XCTUnwrap(Self.cases["newToday"] as? [[String: Any]]) {
            let i = c["in"] as? [String: Any] ?? [:], o = c["out"] as? [String: Any] ?? [:]
            func n(_ k: String) -> Int { (i[k] as? NSNumber)?.intValue ?? 0 }
            let y = i["young"] as? [String: Any] ?? [:]
            let p = NewWordPlan.make(setting: n("setting"), introduced: n("introduced"), due: n("due"), answeredToday: n("answeredToday"),
                                     capacity: (i["capacity"] as? NSNumber)?.intValue,
                                     young: ((y["n"] as? NSNumber)?.intValue ?? 0, (y["ok"] as? NSNumber)?.intValue ?? 0))
            XCTAssertEqual(p.count, (o["n"] as? NSNumber)?.intValue, "\(i)")
            XCTAssertEqual(p.why.rawValue, o["why"] as? String, "\(i)")
        }
        for c in try XCTUnwrap(Self.cases["capacity"] as? [[String: Any]]) {
            XCTAssertEqual(NewWordPlan.capacity((c["counts"] as? [NSNumber] ?? []).map(\.intValue)), (c["out"] as? NSNumber)?.intValue)
        }
    }
}
