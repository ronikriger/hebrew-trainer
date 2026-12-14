import XCTest
@testable import HebrewCore

/// The Rust port (rust/hebrew-core) must give the same answers as this engine.
///
/// Both replay `rust/hebrew-core/tests/fixtures/scenario.json` (40 days of answers). With
/// `PARITY_WRITE=1`, this test writes what Swift got (`swift_steps.json`, and a save in
/// `swift_save/`) for the Rust tests to compare against. It always checks that a save written by
/// the Rust engine (`rust_save/`) opens here with the same numbers.
final class ParityTests: XCTestCase {
    static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("rust/hebrew-core/tests/fixtures")

    struct Step: Decodable {
        var op: String
        var id: String
        var t: Double?
        var grade: Int?
        var correct: Bool?
        var kind: String?
        var hinted: Bool?
        var use: Bool?
        var seconds: Double?
    }
    struct Scenario: Decodable { var t0: Double; var steps: [Step] }

    static var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    func replay(_ scenario: Scenario, into lib: inout Library) -> [[String: Any]] {
        let scheduler = Scheduler()
        var out: [[String: Any]] = []
        for s in scenario.steps {
            switch s.op {
            case "knew": lib.markKnew(s.id, at: Date(timeIntervalSince1970: s.t!))
            case "toLearn": lib.markToLearn(s.id)
            default:
                let kind = s.kind.flatMap(QuestionKind.init(rawValue:))
                let o = lib.review(s.id, grade: Grade(rawValue: s.grade!)!, correct: s.correct!, kind: kind,
                                   surface: .session, seconds: s.seconds, at: Date(timeIntervalSince1970: s.t!),
                                   scheduler: scheduler, hinted: s.hinted!, use: s.use!, calendar: Self.utc)!
                let w = lib.word(s.id)!
                let c = w.card
                out.append([
                    "id": s.id, "phase": c.phase.rawValue, "step": c.step, "stability": c.stability,
                    "difficulty": c.difficulty, "due": c.due.timeIntervalSince1970, "reps": c.reps, "lapses": c.lapses,
                    "checks": w.mastery.checks.count, "usedOn": w.mastery.usedOn ?? -1,
                    "ways": w.mastery.checkCount, "week": w.mastery.spansWeek, "blocked": w.mastery.blocked.map { "\($0.day)\($0.sides)" } ?? "",
                    "gained": o.gained?.rawValue ?? "", "wiped": o.wiped?.rawValue ?? "",
                    "mastered": w.isMastered, "knew": w.mastery.knew,
                    "becameMastered": o.becameMastered, "slipped": o.slipped != nil,
                ])
            }
        }
        return out
    }

    func statsDict(_ lib: Library) -> [String: Int] {
        let g = lib.masteryStats()
        return ["top": g.top, "mastered": g.mastered, "knew": g.knew, "learning": g.learning, "unsorted": g.unsorted,
                "toLearn": g.toLearn, "own": g.own, "ownMastered": g.ownMastered, "almost": g.almost]
    }

    func testWriteSwiftResults() throws {
        guard ProcessInfo.processInfo.environment["PARITY_WRITE"] == "1" else { throw XCTSkip("set PARITY_WRITE=1 to write the fixtures") }
        let data = try Data(contentsOf: Self.fixtures.appendingPathComponent("scenario.json"))
        let scenario = try JSONDecoder().decode(Scenario.self, from: data)
        var lib = Library()
        lib.mergeWordList()
        let steps = replay(scenario, into: &lib)
        let final: [String: Any] = [
            "stats": statsDict(lib),
            "sortQueue": Array(lib.sortQueue().prefix(40)),
            "newOrder": lib.newWordsInOrder().prefix(40).map(\.id),
            "practisedDays": lib.practisedDays(calendar: Self.utc),
            "logs": lib.logs.count,
        ]
        let json = try JSONSerialization.data(withJSONObject: ["steps": steps, "final": final], options: [.sortedKeys])
        try json.write(to: Self.fixtures.appendingPathComponent("swift_steps.json"))
        let dir = Self.fixtures.appendingPathComponent("swift_save")
        try? FileManager.default.removeItem(at: dir)
        try LibraryStore(directory: dir).save(lib)
    }

    /// A save written by the Rust engine opens here with the same numbers.
    func testOpensRustSave() throws {
        let dir = Self.fixtures.appendingPathComponent("rust_save")
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("library.json").path) else {
            throw XCTSkip("no Rust save yet")
        }
        let expected = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.fixtures.appendingPathComponent("swift_steps.json"))) as! [String: Any]
        let final = expected["final"] as! [String: Any]
        let lib = LibraryStore(directory: dir).load()
        XCTAssertEqual(statsDict(lib), final["stats"] as! [String: Int])
        XCTAssertEqual(lib.logs.count, final["logs"] as! Int)
        XCTAssertEqual(Array(lib.sortQueue().prefix(40)), final["sortQueue"] as! [String])
        XCTAssertEqual(lib.newWordsInOrder().prefix(40).map(\.id), final["newOrder"] as! [String])
        XCTAssertEqual(lib.words.count, 4000)
    }
}
