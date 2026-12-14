import Foundation

/// How likely "I know it" gets a quick check before it counts, while sorting the 4,000.
///
/// Harder words get checked more: rarer ones, longer ones, verbs and adjectives, and words
/// with several meanings. It also learns from you: missed checks raise the rate for every
/// word, right ones lower it (never below 5%, never above 90%).
/// The web app (app.html) and the Rust engine (spot_check.rs) use the same numbers.
public enum SpotCheck {
    static let partOfSpeechWeight: [String: Double] = [
        "verb": 1, "adj": 1, "noun": 0.6, "adv": 0.5, "phrase": 0.5, "prep_phrase": 0.5, "num": 0.3,
    ]

    /// 0 (easy: common short function words) to 1 (hard: rare long verbs with several meanings).
    public static func difficulty(rank: Int, hebrew: String, partOfSpeech: String, meaning: String) -> Double {
        let letters = hebrew.unicodeScalars.filter { (0x05D0...0x05EA).contains($0.value) }.count
        let senses = meaning.split(separator: ";").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        let rarity = min(1, Double(rank) / 4000)
        let length = min(1, max(0, Double(letters - 2) / 6))
        return 0.45 * rarity + 0.25 * (partOfSpeechWeight[partOfSpeech] ?? 0) + 0.15 * length + (senses >= 2 ? 0.15 : 0)
    }

    public static func difficulty(of word: Word) -> Double {
        difficulty(rank: word.rank ?? 4000, hebrew: (word.plain?.isEmpty == false ? word.plain! : word.hebrew), partOfSpeech: partOfSpeech(of: word), meaning: word.meaning)
    }

    /// The chance of a quick check, given the word's difficulty and your checks so far.
    public static func chance(difficulty: Double, checks: Int, misses: Int) -> Double {
        // Your miss rate, starting from 1 in 4 and moving toward what you actually do.
        let missRate = Double(misses + 1) / Double(checks + 4)
        let factor = min(2.5, max(0.5, missRate / 0.25))
        return min(0.9, max(0.05, (0.08 + 0.5 * difficulty) * factor))
    }

    static func partOfSpeech(of word: Word) -> String {
        if !word.pos.isEmpty { return word.pos }
        return word.meaning.hasPrefix("to ") ? "verb" : ""
    }
}

extension Library {
    /// Quick checks so far, from every word you sorted, so it carries over between sessions.
    public func spotCheckRecord() -> (checks: Int, misses: Int) {
        var checks = 0, misses = 0
        for w in words {
            guard let right = w.mastery.spotCheck else { continue }
            checks += 1
            if !right { misses += 1 }
        }
        return (checks, misses)
    }

    /// Remembers how a word's quick check went (undo restores the word as a whole).
    public mutating func recordSpotCheck(_ id: String, right: Bool) {
        guard let i = index(of: id) else { return }
        words[i].mastery.spotCheck = right
    }
}
