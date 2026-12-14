import Foundation

// MARK: - The mastery rule
//
// A word is mastered when either:
//   - you say you already knew it, or
//   - you got it right in 3 different kinds of question, on 3 different days,
//     and used it correctly in context (picked it to complete a real sentence, wrote your
//     own sentence with it, or used it in a real-life mission).
// A mastered word that you then miss is "slipped" until you get it right again on a later day.

/// Whole days counted from 1 Jan 2024 in the learner's calendar, so "different days" means
/// different calendar days where the learner lives.
public enum MasteryDay {
    /// 1 Jan 2024 is day 19,723 after 1 Jan 1970.
    static let epochDay = 19_723

    /// Plain arithmetic on the local time (the time zone's offset on that date, so summer time is
    /// handled): no calendar lookups, so thousands of dates cost almost nothing.
    public static func number(of date: Date, calendar: Calendar = .current) -> Int {
        let local = date.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int((local / 86_400).rounded(.down)) - epochDay
    }

    public static func numbers<S: Sequence>(of dates: S, calendar: Calendar = .current) -> [Int] where S.Element == Date {
        let tz = calendar.timeZone
        return dates.map { d in
            Int(((d.timeIntervalSince1970 + Double(tz.secondsFromGMT(for: d))) / 86_400).rounded(.down)) - epochDay
        }
    }

    /// Noon on that day, local time.
    public static func date(of number: Int, calendar: Calendar = .current) -> Date {
        let utcNoon = Date(timeIntervalSince1970: Double(number + epochDay) * 86_400 + 43_200)
        return utcNoon.addingTimeInterval(-Double(calendar.timeZone.secondsFromGMT(for: utcNoon)))
    }
}

public struct MasteryCheck: Codable, Hashable, Sendable {
    public var day: Int
    public var kind: QuestionKind

    public init(day: Int, kind: QuestionKind) {
        self.day = day
        self.kind = kind
    }
}

public struct Mastery: Codable, Hashable, Sendable {
    /// Right answers without a hint, at most one per kind per day.
    public var checks: [MasteryCheck] = []
    /// Day the word was first used correctly in context.
    public var usedOn: Int?
    /// When you said you already knew it.
    public var knewAt: Date?
    /// When it first became mastered (kept while it's slipped, so the date stays honest).
    public var masteredAt: Date?
    /// Day a mastered word was missed. Cleared by a right answer on a later day.
    public var slippedOn: Int?
    /// Marked "don't know" while sorting: it waits for the lessons.
    public var sortedUnknown: Bool = false
    /// Day you were last asked to write a sentence, so it's asked at most once a day.
    public var sentenceAskedOn: Int?
    /// How the quick check went when you sorted it as known: right, missed, or none.
    public var spotCheck: Bool?

    public init() {}

    // Saved compactly: checks as "1023p" (day and a letter for the kind), empty fields left out.
    enum Keys: String, CodingKey { case c, u, k, m, s, n, a, q }
    static let letters: [QuestionKind: Character] = [.recognize: "r", .trueFalse: "f", .listen: "l", .pickHebrew: "p", .build: "b", .type: "t", .speak: "s", .context: "c", .sentence: "x"]
    static let kindsByLetter: [Character: QuestionKind] = Dictionary(uniqueKeysWithValues: letters.map { ($0.value, $0.key) })

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        if !checks.isEmpty { try c.encode(checks.map { "\($0.day)\(Self.letters[$0.kind] ?? "r")" }, forKey: .c) }
        try c.encodeIfPresent(usedOn, forKey: .u)
        try c.encodeIfPresent(knewAt?.timeIntervalSince1970.rounded(), forKey: .k)
        try c.encodeIfPresent(masteredAt?.timeIntervalSince1970.rounded(), forKey: .m)
        try c.encodeIfPresent(slippedOn, forKey: .s)
        if sortedUnknown { try c.encode(1, forKey: .n) }
        try c.encodeIfPresent(sentenceAskedOn, forKey: .a)
        try c.encodeIfPresent(spotCheck.map { $0 ? 1 : 0 }, forKey: .q)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        checks = (try c.decodeIfPresent([String].self, forKey: .c) ?? []).compactMap { s in
            guard let last = s.last, let kind = Self.kindsByLetter[last], let day = Int(s.dropLast()) else { return nil }
            return MasteryCheck(day: day, kind: kind)
        }
        usedOn = try c.decodeIfPresent(Int.self, forKey: .u)
        knewAt = try c.decodeIfPresent(Double.self, forKey: .k).map(Date.init(timeIntervalSince1970:))
        masteredAt = try c.decodeIfPresent(Double.self, forKey: .m).map(Date.init(timeIntervalSince1970:))
        slippedOn = try c.decodeIfPresent(Int.self, forKey: .s)
        sortedUnknown = (try c.decodeIfPresent(Int.self, forKey: .n) ?? 0) != 0
        sentenceAskedOn = try c.decodeIfPresent(Int.self, forKey: .a)
        spotCheck = try c.decodeIfPresent(Int.self, forKey: .q).map { $0 != 0 }
    }

    public static let maxChecks = 40

    /// Kinds of question that count as a check.
    public static let checkKinds: [QuestionKind] = [.recognize, .trueFalse, .listen, .pickHebrew, .build, .type, .speak]

    /// How hard each kind is: recognising (0), hearing or producing by choice (1), producing it yourself (2).
    public static func tier(_ kind: QuestionKind) -> Int {
        switch kind {
        case .recognize, .trueFalse: return 0
        case .listen, .pickHebrew: return 1
        default: return 2
        }
    }

    /// The largest set of right answers with all-different days and all-different kinds (3 is enough).
    public var bestChecks: [MasteryCheck] {
        var best: [MasteryCheck] = []
        func go(_ i: Int, _ path: [MasteryCheck]) {
            if path.count > best.count { best = path }
            guard best.count < 3 else { return }
            var j = i
            while j < checks.count, best.count < 3 {
                let c = checks[j]
                if !path.contains(where: { $0.day == c.day || $0.kind == c.kind }) { go(j + 1, path + [c]) }
                j += 1
            }
        }
        go(0, [])
        return Array(best.prefix(3)).sorted { $0.day < $1.day }
    }

    public var checkCount: Int { bestChecks.count }

    public var knew: Bool { knewAt != nil }

    public var isMastered: Bool { masteredAt != nil && slippedOn == nil }

    public func checked(on day: Int) -> Bool { checks.contains { $0.day == day } }

    /// Right on an earlier day but not yet used in context: time to use it in a sentence.
    public func needsUse(today: Int) -> Bool {
        usedOn == nil && !knew && masteredAt == nil && checks.contains { $0.day < today }
    }

    /// Sets the mastered date when the rule is met. Returns true when it just became mastered.
    @discardableResult
    public mutating func update(at now: Date) -> Bool {
        guard masteredAt == nil else { return false }
        if knew || (checkCount >= 3 && usedOn != nil) {
            masteredAt = now
            return true
        }
        return false
    }
}

public enum MasteryState: String, Sendable, CaseIterable {
    case new, learning, mastered, knew

    public var label: String {
        switch self {
        case .new: return "Not started"
        case .learning: return "Learning"
        case .mastered: return "Mastered"
        case .knew: return "Knew it"
        }
    }
}

public enum Slip: Sendable { case knew, mastered }

public extension Word {
    var masteryState: MasteryState {
        if mastery.knew { return .knew }
        if mastery.isMastered { return .mastered }
        return card.phase == .new ? .new : .learning
    }

    var isMastered: Bool { mastery.isMastered }

    /// "Right on 2 of 3 days · used in a sentence", for lists and the word page.
    var masteryLine: String {
        switch masteryState {
        case .knew: return "You already knew it"
        case .mastered: return "Mastered"
        case .new: return mastery.sortedUnknown ? "Waiting for your lessons" : "Not started"
        case .learning:
            let n = mastery.checkCount
            return (mastery.slippedOn != nil ? "Slipped · " : "")
                + "Right on \(n) of 3 days"
                + (mastery.usedOn != nil ? " · used in a sentence" : " · no sentence yet")
        }
    }
}

// MARK: - Library operations

public struct MasteryStats: Sendable, Hashable {
    /// Words on the 4,000 list (yours included when they're on it).
    public var top = 0
    /// Mastered by the rule (3 kinds, 3 days, used in context).
    public var mastered = 0
    /// Said "I already knew it".
    public var knew = 0
    public var learning = 0
    /// Not sorted yet.
    public var unsorted = 0
    /// Marked "don't know" and waiting for lessons.
    public var toLearn = 0
    /// Your own words outside the list.
    public var own = 0
    public var ownMastered = 0
    /// Learning words that are 2 of 3 days in.
    public var almost = 0

    public var done: Int { mastered + knew }
}

public struct WordSnapshot: Sendable {
    public var id: String
    public var card: CardState
    public var mastery: Mastery
}

public extension Library {

    func masteryStats() -> MasteryStats {
        var g = MasteryStats()
        for w in words {
            if w.suspended && w.card.phase == .new { continue }
            let st = w.masteryState
            if w.rank != nil {
                g.top += 1
                switch st {
                case .mastered: g.mastered += 1
                case .knew: g.knew += 1
                case .learning: g.learning += 1
                case .new: if w.mastery.sortedUnknown { g.toLearn += 1 } else { g.unsorted += 1 }
                }
            } else if w.isOwn {
                g.own += 1
                if w.isMastered { g.ownMastered += 1 }
            }
            if st == .learning, !w.suspended, w.mastery.checkCount >= 2 { g.almost += 1 }
        }
        return g
    }

    /// Words to sort, most common first: on the list, not started and not sorted yet.
    func sortQueue() -> [String] {
        words
            .filter { $0.rank != nil && !$0.suspended && $0.card.phase == .new && !$0.mastery.sortedUnknown && !$0.mastery.knew }
            .sorted { ($0.rank ?? .max) < ($1.rank ?? .max) }
            .map(\.id)
    }

    func snapshot(_ id: String) -> WordSnapshot? {
        word(id).map { WordSnapshot(id: id, card: $0.card, mastery: $0.mastery) }
    }

    mutating func restore(_ snap: WordSnapshot) {
        guard let i = index(of: snap.id) else { return }
        words[i].card = snap.card
        words[i].mastery = snap.mastery
    }

    /// "I already knew it": mastered now. A third come back within months for one check,
    /// the rest much later, so a wrong guess still gets caught.
    mutating func markKnew(_ id: String, at now: Date = Date()) {
        guard let i = index(of: id) else { return }
        var rng = SplitMix64(seed: id.stableSeed &+ UInt64(now.timeIntervalSince1970))
        let soon = Int.random(in: 0..<3, using: &rng) == 0
        let days = soon ? Int.random(in: 30..<120, using: &rng) : Int.random(in: 180..<540, using: &rng)
        var c = words[i].card
        c.phase = .review
        c.step = 0
        c.stability = Double(days)
        if c.difficulty == 0 { c.difficulty = 3 }
        c.due = now.addingTimeInterval(Double(days) * Scheduler.day)
        c.lastReview = now
        c.reps += 1
        words[i].card = c
        words[i].mastery.knewAt = now
        words[i].mastery.slippedOn = nil
        words[i].mastery.sortedUnknown = false
        words[i].mastery.update(at: now)
    }

    /// Sorted as "don't know": it goes into the lessons in order.
    mutating func markToLearn(_ id: String) {
        guard let i = index(of: id) else { return }
        words[i].mastery.sortedUnknown = true
    }

    /// Undo "I knew it" from the word page: it goes back into the lessons.
    mutating func unmarkKnew(_ id: String) {
        guard let i = index(of: id), words[i].mastery.knew else { return }
        words[i].mastery.knewAt = nil
        words[i].mastery.masteredAt = nil
        words[i].mastery.update(at: Date())
        if words[i].mastery.masteredAt == nil {
            // Due now, at the start of relearning.
            words[i].card.phase = .relearning
            words[i].card.step = 0
            words[i].card.stability = min(words[i].card.stability, 1)
            words[i].card.due = Date()
        }
        words[i].mastery.sortedUnknown = true
    }

    /// Marks a word as used correctly in context today (a gap-fill, your own sentence, a mission).
    mutating func markUsed(_ id: String, at now: Date, calendar: Calendar = .current) {
        guard let i = index(of: id) else { return }
        if words[i].mastery.usedOn == nil { words[i].mastery.usedOn = MasteryDay.number(of: now, calendar: calendar) }
        words[i].mastery.update(at: now)
    }

    /// Mastered words (all, or only those learned rather than already known) at the end of each of the last days.
    func masteredHistory(days: Int, at now: Date, earnedOnly: Bool = false, calendar: Calendar = .current) -> [(date: Date, count: Int)] {
        let dates = words.compactMap { w -> Date? in
            guard w.isMastered, !(earnedOnly && w.mastery.knew) else { return nil }
            return w.mastery.masteredAt
        }.sorted()
        let start = calendar.startOfDay(for: now)
        return (0..<days).reversed().map { back in
            let end = back == 0 ? now : calendar.date(byAdding: .day, value: 1 - back, to: start)!
            let n = dates.reduce(0) { $1 <= end ? $0 + 1 : $0 }
            return (end, n)
        }
    }

    /// Days on which you answered at least one question.
    func practisedDays(calendar: Calendar = .current) -> Int {
        Set(MasteryDay.numbers(of: logs.lazy.map(\.date), calendar: calendar)).count
    }
}
