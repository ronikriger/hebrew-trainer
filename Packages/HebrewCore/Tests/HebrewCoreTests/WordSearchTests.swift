import XCTest
@testable import HebrewCore

final class WordSearchTests: XCTestCase {
    func word(_ he: String, _ en: String, _ tr: String, plain: String? = nil) -> Word {
        Word(hebrew: he, plain: plain, transliteration: tr, meaning: en)
    }

    lazy var words = [
        word("מַחְסָן", "warehouse; storeroom", "makhsan"),
        word("בַּיִת", "house, home", "bayit"),
        word("לֶאֱכֹל", "to eat", "le'ekhol", plain: "לאכול"),
        word("אֲכִילָה", "eating", "akhila"),
        word("חַיִּים", "life", "khayim"),
        word("לְחַיִּים", "cheers!", "lekhayim"),
        word("הַבַּיְתָה", "home (direction)", "habayta"),
    ]

    func search(_ q: String) -> [String] {
        WordSearch(q)!.filter(words, keys: WordSearch.keys(for:)).map(\.meaning)
    }

    func testExactMeaningComesFirst() {
        XCTAssertEqual(search("house").first, "house, home")
        XCTAssertEqual(search("house").count, 2)
        XCTAssertEqual(search("to eat"), ["to eat", "eating"])
    }

    func testSoundsAlike() {
        XCTAssertEqual(search("chaim").first, "life")
        XCTAssertEqual(search("lechol").first, "to eat")
    }

    func testHebrewWithAPrefixFindsTheWord() {
        XCTAssertEqual(search("הבית").first, "house, home")
        XCTAssertEqual(search("בית").first, "house, home")
        XCTAssertEqual(search("לאכול"), ["to eat"])
    }

    func testEmptySearch() {
        XCTAssertNil(WordSearch("  "))
    }
}
