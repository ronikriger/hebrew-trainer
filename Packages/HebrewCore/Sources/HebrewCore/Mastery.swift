import Foundation

// MARK: - The mastery rule
//
// A word is mastered when either:
//   - you say you already knew it, or
//   - you showed you understand it three ways: its meaning, inside a sentence, and producing it
//     yourself. Each way on a different day, and still right a week or more after the first time.
//     And you used it in a sentence of your own (or in a real-life mission).
// Answers on the day you meet a word don't count yet. A miss in one way wipes that way's earlier
// right answers, and more right answers in it that day don't count.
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

/// The three ways of knowing a word.
public enum Side: String, CaseIterable, Sendable {
    case meaning = "m"
    case context = "c"
    case produce = "r"

    public var name: String {
        switch self {
        case .meaning: return "Meaning"
        case .context: return "In a sentence"
        case .produce: return "Producing it"
        }
    }

    /// Which questions show it, for the word page.
    public var howTo: String {
        switch self {
        case .meaning: return "Its meaning: pick the meaning, hear it, or pick the Hebrew"
        case .context: return "In a sentence: fill the gap, or read it in a real sentence"
        case .produce: return "Producing it: build it, type it or say it"
        }
    }

    /// Feedback when an answer first shows this way.
    public var gained: String {
        switch self {
        case .meaning: return "You know its meaning"
        case .context: return "You understand it in a sentence"
        case .produce: return "You can produce it yourself"
        }
    }

    /// Feedback when a miss wipes this way.
    public var wiped: String {
        switch self {
        case .meaning: return "Its meaning has to be shown again on another day"
        case .context: return "Understanding it in a sentence has to be shown again on another day"
        case .produce: return "Producing it has to be shown again on another day"
        }
    }

    /// For "next: …" in the mastery line.
    public var short: String {
        switch self {
        case .meaning: return "its meaning"
        case .context: return "in a sentence"
        case .produce: return "producing it"
        }
    }
}

/// Ways that don't count for the rest of a day: missed that day, or every way on the day you met the word.
public struct BlockedSides: Codable, Hashable, Sendable {
    public var day: Int
    /// Side letters, like "mc".
    public var sides: String

    enum CodingKeys: String, CodingKey { case day = "d", sides = "s" }

    public init(day: Int, sides: String) {
        self.day = day
        self.sides = sides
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
    /// Ways that don't count for the rest of a day.
    public var blocked: BlockedSides?
    /// Words you mixed this one up with, newest first (at most 4). They come back as its wrong options.
    public var confusedWith: [String] = []

    public init() {}

    // Saved compactly: checks as "1023p" (day and a letter for the kind), empty fields left out.
    enum Keys: String, CodingKey { case c, u, k, m, s, n, a, q, x, f }
    static let letters: [QuestionKind: Character] = [.recognize: "r", .trueFalse: "f", .listen: "l", .pickHebrew: "p", .build: "b", .type: "t", .speak: "s", .context: "c", .read: "d", .sentence: "x"]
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
        try c.encodeIfPresent(blocked, forKey: .x)
        if !confusedWith.isEmpty { try c.encode(confusedWith, forKey: .f) }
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
        blocked = try? c.decodeIfPresent(BlockedSides.self, forKey: .x)
        confusedWith = Array((try? c.decodeIfPresent([String].self, forKey: .f) ?? []) ?? [])
    }

    public static let maxChecks = 40

    /// Kinds of question that count as a check.
    public static let checkKinds: [QuestionKind] = [.recognize, .trueFalse, .listen, .pickHebrew, .context, .read, .build, .type, .speak]

    /// Days between the first right answer and a later one that shows it lasted.
    public static let week = 7

    /// Which way of knowing a kind of question shows.
    public static func side(of kind: QuestionKind) -> Side? {
        switch kind {
        case .recognize, .trueFalse, .listen, .pickHebrew: return .meaning
        case .context, .read: return .context
        case .build, .type, .speak: return .produce
        case .meet, .sentence: return nil
        }
    }

    /// How hard each kind is: recognising (0), hearing, picking or reading it (1), producing it yourself (2).
    public static func tier(_ kind: QuestionKind) -> Int {
        switch kind {
        case .recognize, .trueFalse: return 0
        case .listen, .pickHebrew, .context, .read: return 1
        default: return 2
        }
    }

    /// One right answer for each way, all on different days: as many ways as possible.
    public var bestChecks: [MasteryCheck] {
        var by: [[MasteryCheck]] = [[], [], []]
        for c in checks {
            guard let s = Self.side(of: c.kind), let si = Side.allCases.firstIndex(of: s) else { continue }
            if !by[si].contains(where: { $0.day == c.day }) { by[si].append(c) }
        }
        var best: [MasteryCheck] = []
        func go(_ i: Int, _ path: [MasteryCheck]) {
            if path.count > best.count { best = path }
            if i == 3 || best.count == 3 { return }
            for c in by[i] where !path.contains(where: { $0.day == c.day }) { go(i + 1, path + [c]) }
            go(i + 1, path)
        }
        go(0, [])
        return best.sorted { $0.day < $1.day }
    }

    /// How many of the three ways it has shown, each on its own day.
    public var checkCount: Int { bestChecks.count }

    /// The ways it has shown.
    public var sides: Set<Side> { Set(bestChecks.compactMap { Self.side(of: $0.kind) }) }
    /// Every way with a right answer on record, in or out of the best set.
    public var shownSides: Set<Side> { Set(checks.compactMap { Self.side(of: $0.kind) }) }

    /// The first day it was right (since its last miss in each way).
    public var firstRightDay: Int? { checks.map(\.day).min() }

    /// Still right a week or more after the first time.
    public var spansWeek: Bool {
        guard let lo = checks.map(\.day).min(), let hi = checks.map(\.day).max() else { return false }
        return hi - lo >= Self.week
    }

    /// All three ways, a week apart, and used in your own sentence.
    public var meetsRule: Bool { checkCount >= 3 && spansWeek && usedOn != nil }

    public func isBlocked(_ side: Side, on day: Int) -> Bool {
        guard let b = blocked, b.day == day else { return false }
        return b.sides.contains(side.rawValue)
    }

    mutating func block(_ sides: String, on day: Int) {
        let have = blocked?.day == day ? blocked!.sides : ""
        var out = ""
        for ch in have + sides where !out.contains(ch) { out.append(ch) }
        blocked = BlockedSides(day: day, sides: out)
    }

    public var knew: Bool { knewAt != nil }

    public var isMastered: Bool { masteredAt != nil && slippedOn == nil }

    public func checked(on day: Int) -> Bool { checks.contains { $0.day == day } }

    /// Still learning and not yet used in a sentence of your own.
    public var needsUse: Bool { usedOn == nil && !knew && masteredAt == nil }

    /// Time to ask for your own sentence: it has shown two ways (or one, when there's no sentence
    /// to practise it in), and you haven't been asked today.
    public func wantsSentence(today: Int, hasContext: Bool) -> Bool {
        guard needsUse, sentenceAskedOn != today else { return false }
        let n = checkCount
        return n >= 2 || (n >= 1 && !hasContext)
    }

    /// Sets the mastered date when the rule is met. Returns true when it just became mastered.
    @discardableResult
    public mutating func update(at now: Date) -> Bool {
        guard masteredAt == nil else { return false }
        if knew || meetsRule {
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

    /// "Right in 2 of 3 ways · next: producing it · no sentence yet", for lists and the word page.
    var masteryLine: String {
        switch masteryState {
        case .knew: return "You already knew it"
        case .mastered: return "Mastered"
        case .new: return mastery.sortedUnknown ? "Waiting for your lessons" : "Not started"
        case .learning:
            let m = mastery
            let have = m.sides
            let missing = Side.allCases.first { !have.contains($0) }
            return (m.slippedOn != nil ? "Slipped · " : "")
                + "Right in \(have.count) of 3 ways"
                + (missing.map { " · next: \($0.short)" } ?? (m.spansWeek ? "" : " · needs a week"))
                + (m.usedOn != nil ? " · own sentence done" : " · no sentence yet")
        }
    }
}

// MARK: - Library operations

public struct MasteryStats: Sendable, Hashable {
    /// Words on the 4,000 list (yours included when they're on it).
    public var top = 0
    /// Mastered by the rule (three ways on different days, a week apart, and your own sentence).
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
    /// Learning words that have shown 2 or 3 ways.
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
        let before = words[i].ways
        var rec = words[i].record, base = words[i].recordBase
        AnswerRecord.log(RecordEntry(t: Int(now.timeIntervalSince1970.rounded()), code: "k", g: 3, x: days), to: &rec,
                         base: &base, before: before, scheduler: Scheduler(library: self))
        words[i].record = rec
        words[i].recordBase = base
        words[i].ways = Ways.knew(before, days: Double(days), at: now)
        words[i].card = Scheduler(library: self).summary(words[i].ways, startOfDay: Calendar.current.startOfDay(for: now))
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
            // Every way started is due now, at the start of relearning.
            let now = Date()
            for x in words[i].ways.started {
                var c = words[i].ways[x]
                c.phase = .relearning
                c.step = 0
                c.stability = min(c.stability, 1)
                c.due = now
                words[i].ways[x] = c
            }
            words[i].card = Scheduler(library: self).summary(words[i].ways, startOfDay: Calendar.current.startOfDay(for: now))
            words[i].card.due = now
        }
        words[i].mastery.sortedUnknown = true
    }

    /// Remembers that you mixed up two words. Both remember it (the other only once you've started it),
    /// so each brings the other back as a wrong option.
    mutating func noteConfusion(_ id: String, with other: String) {
        guard id != other, let i = index(of: id), let j = index(of: other) else { return }
        words[i].mastery.confusedWith = Array(([other] + words[i].mastery.confusedWith.filter { $0 != other }).prefix(4))
        if words[j].card.phase != .new {
            words[j].mastery.confusedWith = Array(([id] + words[j].mastery.confusedWith.filter { $0 != id }).prefix(4))
        }
    }

    /// Marks a word as used in a sentence of your own today (your sentence, or a mission).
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
