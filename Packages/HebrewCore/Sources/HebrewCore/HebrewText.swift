import Foundation

/// Hebrew text helpers: niqqud, final letters, comparison keys, letter tiles and cloze gaps.
public enum HebrewText {

    /// Hebrew letters (alef ... tav, finals included).
    public static func isLetter(_ s: Unicode.Scalar) -> Bool {
        (0x05D0...0x05EA).contains(s.value)
    }

    /// Niqqud and cantillation marks, leaving maqaf (U+05BE), paseq and sof pasuq alone.
    public static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0591...0x05BD, 0x05BF, 0x05C1, 0x05C2, 0x05C4, 0x05C5, 0x05C7: return true
        default: return false
        }
    }

    public static func containsHebrew(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isLetter)
    }

    public static func hasNiqqud(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isMark)
    }

    public static func stripNiqqud(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for s in text.unicodeScalars where !isMark(s) { out.append(s) }
        return String(out)
    }

    static let finals: [Unicode.Scalar: Unicode.Scalar] = [
        "ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"
    ]

    public static func normalizeFinals(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for s in text.unicodeScalars { out.append(finals[s] ?? s) }
        return String(out)
    }

    /// A comparison key: no niqqud, no punctuation, maqaf as space, single spaces, lowercased Latin.
    public static func key(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for s in stripNiqqud(text).unicodeScalars {
            if s == "\u{05BE}" || s == "-" || s == "\u{2010}" { out.append(" "); continue }
            if isLetter(s) || CharacterSet.alphanumerics.contains(s) || s == " " { out.append(s) }
            else if CharacterSet.whitespacesAndNewlines.contains(s) { out.append(" ") }
        }
        return String(out)
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
            .lowercased()
    }

    /// True when a typed answer matches the target, forgiving niqqud, final letters, spaces and punctuation.
    public static func answerMatches(_ typed: String, targets: [String]) -> Bool {
        let t = normalizeFinals(key(typed)).replacingOccurrences(of: " ", with: "")
        guard !t.isEmpty else { return false }
        return targets.contains { normalizeFinals(key($0)).replacingOccurrences(of: " ", with: "") == t }
    }

    /// True when speech recognition heard the word: it may be inside a longer phrase,
    /// and one letter off is forgiven for words of four letters or more.
    public static func heardMatches(_ heard: String, target: String) -> Bool {
        let h = normalizeFinals(key(heard)).replacingOccurrences(of: " ", with: "")
        let t = normalizeFinals(key(target)).replacingOccurrences(of: " ", with: "")
        guard !h.isEmpty, !t.isEmpty else { return false }
        if h.contains(t) { return true }
        return t.count >= 4 && editDistance(h, t) <= 1
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]
            row[0] = i
            for j in 1...b.count {
                let tmp = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = tmp
            }
        }
        return row[b.count]
    }

    /// The letters of a word, as tiles: each Hebrew letter (with a following geresh kept on it).
    public static func letters(of text: String) -> [String] {
        var result: [String] = []
        for s in stripNiqqud(text).unicodeScalars {
            if isLetter(s) {
                result.append(String(s))
            } else if (s == "\u{05F3}" || s == "'"), !result.isEmpty {
                result[result.count - 1].append(Character(s))
            }
        }
        return result
    }

    /// Letters that are easy to mix up, used as decoy tiles.
    static let confusable: [String: [String]] = [
        "ב": ["כ", "ו"], "כ": ["ב", "ח", "ק"], "ח": ["כ", "ה"], "ה": ["א", "ח"],
        "א": ["ע", "ה"], "ע": ["א"], "ת": ["ט"], "ט": ["ת"], "ס": ["ש", "צ"],
        "ש": ["ס"], "ק": ["כ"], "ו": ["ב", "י"], "י": ["ו"], "צ": ["ס", "ז"],
        "ז": ["צ", "ס"], "ג": ["ג׳"], "ד": ["ר"], "ר": ["ד"], "מ": ["נ"], "נ": ["מ"],
        "פ": ["ב"], "ל": ["ר"]
    ]

    /// Decoy letters for a build-it question: confusable letters first, then random letters.
    public static func decoyLetters(for word: String, count: Int, using rng: inout some RandomNumberGenerator) -> [String] {
        let present = letters(of: word)
        let presentSet = Set(present)
        var pool: [String] = []
        for l in present.shuffled(using: &rng) {
            for c in confusable[normalizeFinals(l)] ?? [] where !presentSet.contains(c) && !pool.contains(c) {
                pool.append(c)
            }
        }
        let alphabet = "אבגדהוזחטיכלמנסעפצקרשת".map(String.init)
        for c in alphabet.shuffled(using: &rng) where !presentSet.contains(c) && !pool.contains(c) {
            pool.append(c)
        }
        return Array(pool.prefix(count))
    }

    /// One-letter prefixes Hebrew glues onto words: ב ה ו כ ל מ ש.
    static let prefixLetters: Set<Unicode.Scalar> = ["ב", "ה", "ו", "כ", "ל", "מ", "ש"]

    /// Finds a word inside a sentence (unvocalized), allowing up to three one-letter prefixes ("וכשה…"),
    /// and returns the sentence split around it. The prefix stays visible.
    public static func cloze(sentence: String, word: String) -> Cloze? {
        let s = Array(stripNiqqud(sentence).unicodeScalars)
        let wordPlain = stripNiqqud(word).trimmingCharacters(in: CharacterSet(charactersIn: "?!.,:;\"'״׳ "))
        let w = Array(wordPlain.unicodeScalars)
        guard !w.isEmpty, s.count >= w.count else { return nil }

        func isBoundary(_ i: Int) -> Bool {
            i < 0 || i >= s.count || !isLetter(s[i])
        }

        var i = 0
        while i + w.count <= s.count {
            if Array(s[i..<(i + w.count)]) == w, isBoundary(i + w.count) {
                // Walk back over at most two prefix letters to the start of the token.
                var start = i
                var prefixCount = 0
                while start > 0, isLetter(s[start - 1]), prefixLetters.contains(s[start - 1]), prefixCount < 3 {
                    start -= 1
                    prefixCount += 1
                }
                if isBoundary(start - 1) {
                    let before = String(String.UnicodeScalarView(s[0..<i]))
                    let after = String(String.UnicodeScalarView(s[(i + w.count)...]))
                    return Cloze(before: before, answer: wordPlain, after: after)
                }
            }
            i += 1
        }
        return nil
    }
}

public struct Cloze: Hashable, Sendable {
    public var before: String
    public var answer: String
    public var after: String
    /// The sentence in English, when known.
    public var translation: String = ""
    /// The sentence uses another form of the word ("הלכתי" for "ללכת").
    public var isOtherForm: Bool = false

    public init(before: String, answer: String, after: String) {
        self.before = before
        self.answer = answer
        self.after = after
    }

    public var full: String { before + answer + after }
    public func masked(_ gap: String = "____") -> String { before + gap + after }
}
