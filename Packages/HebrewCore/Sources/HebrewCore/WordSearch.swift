import Foundation

/// Searching your words by Hebrew, meaning or sound, best matches first.
/// The web app (app.html: skey, searchQ, hit) uses the same rules.
///
/// - 0: exact (a meaning, the Hebrew or the sound), 1: starts with it, 2: contains it.
/// - Sounds: "ch" and "kh", "tz" and "ts", "y" and "i", doubled vowels, apostrophes and spaces count the same.
/// - Hebrew seen with a prefix (ה ו ב ל מ ש כ) also finds the word itself: הבית finds בית.
public struct WordSearch: Sendable {
    /// What a word is searched by. Made once per word, not on every keystroke.
    public struct Keys: Sendable, Hashable {
        public var hebrew: String
        public var meaning: String
        public var parts: [String]
        public var sound: String
        public var tags: [String]
        /// The text the keys were made from, to tell when a word was edited.
        public var source: String
    }

    /// A word's searchable text in one string, to tell when it changed.
    public static func source(of w: Word) -> String {
        [w.hebrew, w.plain ?? "", w.meaning, w.transliteration, w.tags.joined(separator: ",")].joined(separator: "\u{1}")
    }

    public static func keys(for w: Word) -> Keys {
        let meaning = w.meaning.lowercased()
        let bare = meaning.contains("(") ? meaning.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression) : meaning
        let parts = bare
            .split(whereSeparator: { $0 == ";" || $0 == "," })
            .map { strippingTo($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
        return Keys(hebrew: w.key, meaning: meaning, parts: parts, sound: soundKey(w.transliteration),
                    tags: w.tags.map { $0.lowercased() }, source: source(of: w))
    }

    public static func soundKey(_ s: String) -> String {
        var t = s.lowercased()
            .replacingOccurrences(of: "ch", with: "kh")
            .replacingOccurrences(of: "tz", with: "ts")
            .filter { !($0.isWhitespace || $0 == "'" || $0 == "’" || $0 == "`" || $0 == "-") }
            .replacingOccurrences(of: "y", with: "i")
        // Doubled vowels count once.
        var out = ""
        for c in t where !(out.last == c && "aeiou".contains(c)) { out.append(c) }
        t = out
        return t
    }

    static func strippingTo(_ s: String) -> String {
        s.hasPrefix("to ") ? String(s.dropFirst(3)) : s
    }

    let isHebrew: Bool
    let hebrew: String
    let withoutPrefix: String
    let lower: String
    let meaningQuery: String
    let sound: String

    /// nil for an empty search.
    public init?(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        isHebrew = HebrewText.containsHebrew(q)
        hebrew = HebrewText.key(q)
        let prefixes: Set<Character> = ["ה", "ו", "ב", "ל", "מ", "ש", "כ"]
        if isHebrew, hebrew.count > 2, let first = hebrew.first, prefixes.contains(first) {
            withoutPrefix = String(hebrew.dropFirst())
        } else {
            withoutPrefix = ""
        }
        lower = q.lowercased()
        meaningQuery = Self.strippingTo(lower)
        sound = Self.soundKey(q)
    }

    /// 0 exact, 1 starts with it, 2 contains it, nil no match.
    public func score(_ k: Keys) -> Int? {
        if isHebrew {
            guard !hebrew.isEmpty else { return nil }
            if k.hebrew == hebrew || (!withoutPrefix.isEmpty && k.hebrew == withoutPrefix) { return 0 }
            if k.hebrew.hasPrefix(hebrew) { return 1 }
            if k.hebrew.contains(hebrew) || (withoutPrefix.count > 2 && k.hebrew.hasPrefix(withoutPrefix)) { return 2 }
            return nil
        }
        if k.parts.contains(meaningQuery) || (!sound.isEmpty && k.sound == sound) || k.tags.contains(lower) { return 0 }
        if k.parts.contains(where: { $0.hasPrefix(meaningQuery) }) || (sound.count > 1 && k.sound.hasPrefix(sound)) { return 1 }
        if k.meaning.contains(lower) || (sound.count > 2 && k.sound.contains(sound)) { return 2 }
        return nil
    }

    /// The words that match, best first; within each group the order you gave is kept.
    public func filter(_ words: [Word], keys: (Word) -> Keys) -> [Word] {
        var groups: [[Word]] = [[], [], []]
        for w in words {
            if let s = score(keys(w)) { groups[s].append(w) }
        }
        return groups[0] + groups[1] + groups[2]
    }
}
