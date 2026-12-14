import XCTest
@testable import HebrewCore

/// The same numbers as the web app and the Rust engine.
final class SpotCheckTests: XCTestCase {
    func testMatchesTheWebApp() {
        let cases: [(Int, String, String, String, Int, Int, Double, Double)] = [
            (1, "את", "pron", "direct-object marker", 0, 0, 0.000113, 0.080056),
            (3000, "להשתיל", "verb", "to plant; to implant", 0, 0, 0.837500, 0.498750),
            (3000, "להשתיל", "verb", "to plant; to implant", 10, 0, 0.837500, 0.249375),
            (3000, "להשתיל", "verb", "to plant; to implant", 10, 4, 0.837500, 0.712500),
            (500, "בית", "noun", "house, home", 2, 2, 0.231250, 0.391250),
            (4000, "מתמטיקה", "noun", "mathematics", 30, 0, 0.725000, 0.221250),
            (2000, "לאט", "adv", "slowly", 0, 0, 0.375000, 0.267500),
        ]
        for c in cases {
            let d = SpotCheck.difficulty(rank: c.0, hebrew: c.1, partOfSpeech: c.2, meaning: c.3)
            XCTAssertEqual(d, c.6, accuracy: 1e-6, c.1)
            XCTAssertEqual(SpotCheck.chance(difficulty: d, checks: c.4, misses: c.5), c.7, accuracy: 1e-6, c.1)
        }
    }

    func testNiqqudDoesNotCountAsLetters() {
        XCTAssertEqual(SpotCheck.difficulty(rank: 10, hebrew: "שָׁלוֹם", partOfSpeech: "noun", meaning: "peace"),
                       SpotCheck.difficulty(rank: 10, hebrew: "שלום", partOfSpeech: "noun", meaning: "peace"))
    }

    func testHarderWordsAreCheckedMore() {
        let easy = SpotCheck.difficulty(rank: 20, hebrew: "גם", partOfSpeech: "adv", meaning: "also")
        let hard = SpotCheck.difficulty(rank: 3500, hebrew: "להתמודד", partOfSpeech: "verb", meaning: "to cope; to compete")
        XCTAssertLessThan(SpotCheck.chance(difficulty: easy, checks: 0, misses: 0), SpotCheck.chance(difficulty: hard, checks: 0, misses: 0))
    }

    func testMissesRaiseTheRateAndItStaysInBounds() {
        let d = 0.5
        let fresh = SpotCheck.chance(difficulty: d, checks: 0, misses: 0)
        XCTAssertGreaterThan(SpotCheck.chance(difficulty: d, checks: 8, misses: 4), fresh)
        XCTAssertLessThan(SpotCheck.chance(difficulty: d, checks: 40, misses: 0), fresh)
        XCTAssertLessThanOrEqual(SpotCheck.chance(difficulty: 1, checks: 50, misses: 50), 0.9)
        XCTAssertGreaterThanOrEqual(SpotCheck.chance(difficulty: 0, checks: 500, misses: 0), 0.05)
    }

    func testRecordIsSavedWithTheWord() throws {
        var lib = Library()
        lib.mergeWordList()
        let ids = lib.sortQueue().prefix(3).map { $0 }
        lib.recordSpotCheck(ids[0], right: true)
        lib.markKnew(ids[0])
        lib.recordSpotCheck(ids[1], right: false)
        lib.markToLearn(ids[1])
        XCTAssertEqual(lib.spotCheckRecord().checks, 2)
        XCTAssertEqual(lib.spotCheckRecord().misses, 1)
        let data = try JSONEncoder().encode(lib.compactedForSaving())
        let back = try JSONDecoder().decode(Library.self, from: data)
        XCTAssertEqual(back.word(ids[0])?.mastery.spotCheck, true)
        XCTAssertEqual(back.word(ids[1])?.mastery.spotCheck, false)
        XCTAssertNil(back.word(ids[2])?.mastery.spotCheck)
    }
}
