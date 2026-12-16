import Foundation

/// How a typed or built answer compares with the word: right, a spelling variant, one letter off (a slip: right but
/// shaky, graded Hard), or another word from the list (a mix-up). The same rules as the web app's engine.
public struct Judgement: Hashable, Sendable {
    public var ok: Bool
    /// Spelled with more or fewer of the vowel letters ו and י (full and defective spelling).
    public var variant: String?
    /// One letter missing, extra or wrong, or two swapped.
    public var slip = false
    /// The id of the other word you typed.
    public var other: String?

    public init(ok: Bool, variant: String? = nil, slip: Bool = false, other: String? = nil) {
        self.ok = ok
        self.variant = variant
        self.slip = slip
        self.other = other
    }
}

public enum Judge {
    static let finals: [Unicode.Scalar: Unicode.Scalar] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"]
    static let dropped = Set("-־'\"׳״.,!?;:()".unicodeScalars)

    /// Without niqqud, final letters as ordinary ones, no spaces or punctuation.
    public static func normalize(_ s: String) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        for u in s.decomposedStringWithCanonicalMapping.unicodeScalars {
            if (0x0591...0x05C7).contains(u.value) || dropped.contains(u) || CharacterSet.whitespacesAndNewlines.contains(u) { continue }
            out.append(finals[u] ?? u)
        }
        return out
    }

    static func isVowelLetter(_ u: Unicode.Scalar) -> Bool { u == "ו" || u == "י" }

    /// Equal when they differ only in ו or י written as vowels, never as the first letter.
    static func plene(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Bool {
        if a == b { return true }
        guard let a0 = a.first, let b0 = b.first, a0 == b0 else { return false }
        let n = a.count, m = b.count
        var prev = [Bool](repeating: false, count: m + 1)
        for i in 0...n {
            var row = [Bool](repeating: false, count: m + 1)
            for j in 0...m {
                if i == 0 && j == 0 { row[0] = true; continue }
                var ok = false
                if i > 0, j > 0, prev[j - 1], a[i - 1] == b[j - 1] { ok = true }
                if !ok, i > 1, isVowelLetter(a[i - 1]), prev[j] { ok = true }
                if !ok, j > 1, isVowelLetter(b[j - 1]), row[j - 1] { ok = true }
                row[j] = ok
            }
            prev = row
        }
        return prev[m]
    }

    /// Edits between two spellings; two neighbouring letters swapped count as one edit.
    static func edits(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Int {
        let n = a.count, m = b.count
        var d = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = i }
        for j in 0...m { d[0][j] = j }
        if n == 0 || m == 0 { return d[n][m] }
        for i in 1...n {
            for j in 1...m {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[n][m]
    }

    static func devowel(_ s: [Unicode.Scalar]) -> [Unicode.Scalar] {
        guard let f = s.first else { return s }
        return [f] + s.dropFirst().filter { !isVowelLetter($0) }
    }

    /// A typed answer against the word's spellings. `others`: normalized spelling of other words → their id.
    public static func typed(_ typed: String, spellings: [String], others: [String: String] = [:]) -> Judgement {
        let a = normalize(typed)
        guard !a.isEmpty else { return Judgement(ok: false) }
        var targets: [[Unicode.Scalar]] = []
        for s in spellings { let t = normalize(s); if !t.isEmpty, !targets.contains(t) { targets.append(t) } }
        if targets.contains(a) { return Judgement(ok: true) }
        for t in targets where plene(a, t) { return Judgement(ok: true, variant: String(String.UnicodeScalarView(t))) }
        if let o = others[String(String.UnicodeScalarView(a))] { return Judgement(ok: false, other: o) }
        for t in targets where t.count >= 3 {
            if edits(a, t) <= 1 || (devowel(a).count >= 2 && edits(devowel(a), devowel(t)) <= 1) { return Judgement(ok: true, slip: true) }
        }
        return Judgement(ok: false)
    }

    /// Normalized spelling, as a key for `others`.
    public static func key(_ s: String) -> String { String(String.UnicodeScalarView(normalize(s))) }

    /// Letter tiles placed against the word's letters (final forms folded by the caller): one wrong letter or two
    /// swapped is a slip.
    public static func tiles(_ placed: [String], target: [String]) -> Judgement {
        if placed == target { return Judgement(ok: true) }
        let a = placed.joined().unicodeScalars.map { $0 }, t = target.joined().unicodeScalars.map { $0 }
        if target.count >= 3, placed.count == target.count, edits(a, t) <= 1 { return Judgement(ok: true, slip: true) }
        return Judgement(ok: false)
    }
}

/// How many new words today. Your setting is the most. Fewer while reviews are waiting beyond what you usually do in
/// a day, and fewer when you've been getting recent words wrong: new words on top of a backlog are how reviews
/// snowball. A new word takes about 5 answers on its first day.
public struct NewWordPlan: Hashable, Sendable {
    public enum Why: String, Sendable { case none = "", done, off, backlog, accuracy }
    public var count: Int
    public var why: Why

    /// - capacity: answers on a usual practice day (nil with too little history).
    /// - young: this week's answers on recently learned words, and how many were right.
    public static func make(setting: Int, introduced: Int, due: Int, answeredToday: Int, capacity: Int?, young: (n: Int, ok: Int)) -> NewWordPlan {
        let left = max(0, setting - introduced)
        if left == 0 { return NewWordPlan(count: 0, why: setting > 0 ? .done : .off) }
        let cap = capacity ?? max(40, setting * 6)
        var n = left
        var why = Why.none
        if due > 0 {
            let room = max(0, cap - answeredToday - due) / 5
            if room < n { n = room; why = .backlog }
        }
        if young.n >= 20 {
            let acc = Double(young.ok) / Double(young.n)
            if acc < 0.6 { n = 0; why = .accuracy } else if acc < 0.75, left / 2 < n { n = left / 2; why = .accuracy }
        }
        return NewWordPlan(count: max(0, n), why: why)
    }

    /// A usual practice day: the middle count of answers over the last 14 days you practised (at least 3).
    public static func capacity(_ counts: [Int]) -> Int? {
        let c = Array(counts.filter { $0 > 0 }.suffix(14)).sorted()
        guard c.count >= 3 else { return nil }
        return c[c.count / 2]
    }
}
