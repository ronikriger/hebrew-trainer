import Foundation

// The three ways of knowing a word, each with its own memory (an FSRS card): its meaning (`Side.meaning`),
// understanding it in a sentence (`.context`) and producing it yourself (`.produce`).
// The same rules as the web app's engine (web/src/core.js); `WaysParityTests` replays its cases (web/test/cases.json).

/// A word's three cards.
public struct Ways: Codable, Hashable, Sendable {
    public var m = CardState()
    public var c = CardState()
    public var r = CardState()

    public init(m: CardState = CardState(), c: CardState = CardState(), r: CardState = CardState()) {
        self.m = m
        self.c = c
        self.r = r
    }

    public subscript(_ way: Side) -> CardState {
        get {
            switch way {
            case .meaning: return m
            case .context: return c
            case .produce: return r
            }
        }
        set {
            switch way {
            case .meaning: m = newValue
            case .context: c = newValue
            case .produce: r = newValue
            }
        }
    }

    public var started: [Side] { Side.allCases.filter { self[$0].phase != .new } }

    /// "I already knew it": every way gets the same long first gap.
    public static func knew(_ k: Ways, days: Double, at now: Date) -> Ways {
        func card(_ old: CardState) -> CardState {
            var c = CardState()
            c.phase = .review
            c.stability = days
            c.difficulty = old.difficulty == 0 ? 3 : old.difficulty
            c.due = now + days * Scheduler.day
            c.lastReview = now
            c.reps = old.reps + 1
            return c
        }
        return Ways(m: card(k.m), c: card(k.c), r: card(k.r))
    }

    /// Cards for a word saved before the ways were separate: the meaning keeps the word's card. The other two take it
    /// as well when the word is past its learning steps and that way was shown, or you said you knew the word.
    public static func from(card: CardState, shown: Set<Side>, knew: Bool) -> Ways {
        var k = Ways(m: card)
        if card.phase == .review {
            for x in [Side.context, .produce] where knew || shown.contains(x) { k[x] = card }
        }
        return k
    }

    func answered(since startOfDay: Date) -> Bool {
        Side.allCases.contains { (self[$0].lastReview ?? .distantPast) >= startOfDay }
    }
}

extension CardState {
    var inSteps: Bool { phase == .learning || phase == .relearning }
}

public extension Scheduler {
    /// Learning steps for a way other than the meaning, started once you know the meaning: 10 min, then 1 h.
    static let waySteps: [TimeInterval] = [600, 3_600]
    /// A right answer this long after the last one ends the learning steps: it lasted longer than they test for.
    static let overnight: TimeInterval = 8 * 3_600

    /// One answer in one way. Answers in one way also say something about the others:
    /// - right in a sentence or producing it: you knew its meaning too (a Good review of the meaning);
    /// - the meaning forgotten: you couldn't have read it in a sentence or produced it either. Those lose strength
    ///   and come back from tomorrow.
    func answer(_ ways: Ways, way: Side, grade: Grade, at now: Date, seed: UInt64) -> Ways {
        var k = ways
        let wasReview = k[way].phase == .review
        k[way] = step(k[way], grade: grade, at: now, seed: seed, way: way)
        if way != .meaning, grade != .again, k.m.phase == .review {
            let reps = k.m.reps
            k.m = step(k.m, grade: .good, at: now, seed: seed &+ 1, way: .meaning)
            k.m.reps = reps
        }
        if way == .meaning, grade == .again, wasReview {
            for y in [Side.context, .produce] where k[y].phase == .review {
                var c = k[y]
                let s = max(c.stability, 0.1)
                let elapsed = c.lastReview.map { max(0, now.timeIntervalSince($0) / Self.day) } ?? 0
                let r = FSRS.retrievability(elapsedDays: elapsed, stability: s)
                c.stability = FSRS.forgetStability(d: c.difficulty, s: s, r: r, parameters)
                c.difficulty = FSRS.nextDifficulty(c.difficulty, .again, parameters)
                c.lastReview = now
                c.due = now + intervalDays(c.stability, seed: seed &+ 2) * Self.day
                k[y] = c
            }
        }
        return k
    }

    /// One answer in one way's card. For the meaning this is `review`.
    func step(_ card: CardState, grade: Grade, at now: Date, seed: UInt64, way: Side) -> CardState {
        var c = card
        let p = parameters
        let ls = way == .meaning ? learningSteps : Self.waySteps
        func graduate() {
            c.phase = .review
            c.step = 0
            c.due = now + intervalDays(c.stability, seed: seed) * Self.day
        }
        func enter(_ phase: CardPhase, _ step: Int) {
            let steps = phase == .learning ? ls : relearningSteps
            if step >= steps.count { graduate() } else { c.phase = phase; c.step = step; c.due = now + steps[step] }
        }
        func hard(_ steps: [TimeInterval], _ st: Int) -> TimeInterval {
            guard !steps.isEmpty else { return 600 }
            if st == 0, steps.count > 1 { return (steps[0] + steps[1]) / 2 }
            return steps[min(st, steps.count - 1)]
        }
        switch c.phase {
        case .new:
            c.stability = p.initialStability(grade, way: way)
            c.difficulty = FSRS.initialDifficulty(grade, p)
            switch grade {
            case .again: enter(.learning, 0)
            case .hard: c.phase = .learning; c.step = 0; c.due = now + hard(ls, 0)
            // A meaning you just met still needs its first-day steps; another way of a word you know is learned when it's right.
            case .good: if way == .meaning { enter(.learning, 1) } else { graduate() }
            case .easy: graduate()
            }
        case .learning, .relearning:
            let steps = c.phase == .learning ? ls : relearningSteps
            c.difficulty = FSRS.nextDifficulty(c.difficulty, grade, p)
            switch grade {
            case .again:
                if c.phase == .learning { c.stability = min(c.stability, p.initialStability(.again, way: way)) }
                enter(c.phase, 0)
            case .hard:
                c.due = now + hard(steps, c.step)
            case .good:
                if let last = c.lastReview, now.timeIntervalSince(last) >= Self.overnight { graduate() } else { enter(c.phase, c.step + 1) }
            case .easy:
                if c.phase == .learning { c.stability = max(c.stability, p.initialStability(.easy, way: way)) }
                graduate()
            }
        case .review:
            let elapsed = c.lastReview.map { max(0, now.timeIntervalSince($0) / Self.day) } ?? 0
            let r = FSRS.retrievability(elapsedDays: elapsed, stability: max(c.stability, 0.1))
            let oldD = c.difficulty
            if grade == .again {
                c.lapses += 1
                c.stability = FSRS.forgetStability(d: oldD, s: max(c.stability, 0.1), r: r, p)
                c.difficulty = FSRS.nextDifficulty(oldD, grade, p)
                enter(.relearning, 0)
            } else {
                c.stability = FSRS.recallStability(d: oldD, s: max(c.stability, 0.1), r: r, g: grade, p)
                c.difficulty = FSRS.nextDifficulty(oldD, grade, p)
                c.due = now + intervalDays(c.stability, seed: seed) * Self.day
            }
        }
        c.reps += 1
        c.lastReview = now
        return c
    }

    /// The word's single card, for everything that looks at the word as a whole: its meaning's strength and steps, and
    /// when the next way is due. Once any way was answered today, the others wait for tomorrow (learning steps
    /// excepted): right after seeing the answer, a test of another way says little.
    func summary(_ k: Ways, startOfDay sod: Date) -> CardState {
        let started = k.started
        guard !started.isEmpty else { return CardState() }
        var c = CardState()
        c.phase = .review
        c.stability = k.m.stability
        c.difficulty = k.m.difficulty
        c.due = .distantFuture
        let today = k.answered(since: sod)
        let tomorrow = sod + Self.day
        var last: Date?
        for x in started {
            let y = k[x]
            if let l = y.lastReview, l > (last ?? .distantPast) { last = l }
            c.reps += y.reps
            c.lapses += y.lapses
            var due = y.due
            if !y.inSteps, today, due < tomorrow { due = tomorrow }
            c.due = min(c.due, due)
        }
        c.lastReview = last
        if k.m.inSteps { c.phase = k.m.phase; c.step = k.m.step } else if k.m.phase == .new || started.contains(where: { k[$0].inSteps }) { c.phase = .learning }
        return c
    }

    /// The way that's due now, or nil: learning steps first; nothing else on a day the word was already answered;
    /// otherwise the due way you're most likely to have forgotten. Ties go to the harder way.
    func dueWay(_ k: Ways, at now: Date, startOfDay sod: Date) -> Side? {
        if k.m.phase == .new { return nil }
        var best: Side?
        var bestDue = Date.distantFuture
        for x in Side.allCases {
            let c = k[x]
            if c.inSteps, c.due <= now, c.due < bestDue { best = x; bestDue = c.due }
        }
        if best != nil || k.answered(since: sod) { return best }
        var lo = Double.infinity
        for x in [Side.produce, .context, .meaning] {
            let c = k[x]
            guard c.phase == .review, c.due <= now else { continue }
            let r = retrievability(c, at: now)
            if r < lo - 1e-9 { lo = r; best = x }
        }
        return best
    }

    /// The started way with the lowest recall now.
    func weakestWay(_ k: Ways, at now: Date) -> Side {
        var best = Side.meaning
        var lo = Double.infinity
        for x in [Side.produce, .context, .meaning] where k[x].phase != .new {
            let r = retrievability(k[x], at: now)
            if r < lo - 1e-9 { lo = r; best = x }
        }
        return best
    }

    /// The lowest recall of the started ways.
    func recall(_ k: Ways, at now: Date) -> Double {
        let s = k.started
        guard !s.isEmpty else { return 0 }
        return s.map { retrievability(k[$0], at: now) }.min() ?? 0
    }
}

// MARK: - Saving cards in the web app's compact form

public enum WayPacking {
    static let phases: [CardPhase] = [.new, .learning, .review, .relearning]
    static func ms(_ d: Date?) -> Double { d.map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? 0 }
    static func r4(_ v: Double) -> Double { (v * 1e4).rounded() / 1e4 }

    /// [phase, S, D, due ms, last ms, reps, lapses, step?]
    public static func pack(_ c: CardState) -> [Double] {
        var a = [Double(phases.firstIndex(of: c.phase) ?? 0), r4(c.stability), r4(c.difficulty), ms(c.due), ms(c.lastReview), Double(c.reps), Double(c.lapses)]
        if c.step != 0 { a.append(Double(c.step)) }
        return a
    }

    public static func unpack(_ any: Any?) -> CardState {
        guard let a = any as? [Any], let p = (a.first as? NSNumber)?.intValue, phases.indices.contains(p), p != 0 else { return CardState() }
        func n(_ i: Int) -> Double { i < a.count ? ((a[i] as? NSNumber)?.doubleValue ?? 0) : 0 }
        var c = CardState()
        c.phase = phases[p]
        c.stability = max(0, n(1))
        c.difficulty = n(2)
        c.due = Date(timeIntervalSince1970: n(3) / 1000)
        c.lastReview = n(4) > 0 ? Date(timeIntervalSince1970: n(4) / 1000) : nil
        c.reps = max(0, Int(n(5)))
        c.lapses = max(0, Int(n(6)))
        c.step = max(0, Int(n(7)))
        return c
    }

    /// A way not started is left out.
    public static func pack(_ k: Ways) -> [String: [Double]] {
        var o: [String: [Double]] = [:]
        for x in Side.allCases where k[x].phase != .new { o[x.rawValue] = pack(k[x]) }
        return o
    }

    public static func unpack(ways any: Any?) -> Ways {
        let d = any as? [String: Any] ?? [:]
        return Ways(m: unpack(d["m"]), c: unpack(d["c"]), r: unpack(d["r"]))
    }
}

// MARK: - The record of answers

/// One answer: when (seconds), the kind of question as one letter, the grade (1...4) and the answer time in tenths of
/// a second (for "I knew it": the first gap in days). Saved as `[t, code, g, x]`, as in the web app.
public struct RecordEntry: Codable, Hashable, Sendable {
    public var t: Int
    public var code: String
    public var g: Int
    public var x: Int

    public init(t: Int, code: String, g: Int, x: Int = 0) {
        self.t = t
        self.code = code
        self.g = g
        self.x = x
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        t = try c.decode(Int.self)
        code = try c.decode(String.self)
        g = try c.decode(Int.self)
        x = (try? c.decodeIfPresent(Int.self)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(t)
        try c.encode(code)
        try c.encode(g)
        try c.encode(x)
    }

    /// The question kinds as one letter. Not tests of memory: x your own sentence, u used in real life, k "I knew it".
    public static func code(for kind: QuestionKind?, widget: Bool = false, use: Bool = false) -> String {
        if kind == .sentence { return "x" }
        if use { return "u" }
        if widget { return "w" }
        switch kind {
        case .recognize: return "r"
        case .trueFalse: return "f"
        case .listen: return "l"
        case .pickHebrew: return "p"
        case .context: return "c"
        case .read: return "d"
        case .build: return "b"
        case .type: return "t"
        case .speak: return "s"
        default: return "u"
        }
    }

    public static func side(of code: String) -> Side? {
        switch code {
        case "r", "f", "l", "p", "w": return .meaning
        case "c", "d": return .context
        case "b", "t", "s": return .produce
        default: return nil
        }
    }
}

/// Where a record starts: the word's cards just before its first kept answer. `reset`: the word was started over.
public struct RecordBase: Codable, Hashable, Sendable {
    public var t: Int
    public var ways: Ways
    public var reset: Bool

    public init(t: Int, ways: Ways, reset: Bool = false) {
        self.t = t
        self.ways = ways
        self.reset = reset
    }
}

public enum AnswerRecord {
    /// Long records keep their last `keep` answers; the earlier ones fold into the base.
    public static let limit = 80
    public static let keep = 60

    /// The cards a record leads to. `onReview` gets every answer given half a day or more after the way's last answer
    /// while it was in long-term review: predicted recall, and whether it was right.
    public static func replay(_ L: [RecordEntry], base: RecordBase?, scheduler: Scheduler, onReview: ((Double, Bool) -> Void)? = nil) -> Ways {
        var k = base?.ways ?? Ways()
        let from = base?.t ?? Int.min
        for e in L where e.t >= from {
            let t = Date(timeIntervalSince1970: TimeInterval(e.t))
            if e.code == "k" {
                let d = e.x > 0 ? Double(e.x) : 180
                for x in Side.allCases {
                    var c = CardState()
                    c.phase = .review
                    c.stability = d
                    c.difficulty = k[x].difficulty == 0 ? 3 : k[x].difficulty
                    c.due = t + d * Scheduler.day
                    c.lastReview = t
                    c.reps = k[x].reps + 1
                    k[x] = c
                }
                continue
            }
            guard let x = RecordEntry.side(of: e.code), (1...4).contains(e.g), let g = Grade(rawValue: e.g) else { continue }
            let c = k[x]
            if let onReview, c.phase == .review, let last = c.lastReview {
                let el = t.timeIntervalSince(last) / Scheduler.day
                if el >= 0.5 { onReview(FSRS.retrievability(elapsedDays: el, stability: Swift.max(c.stability, 0.1)), g != .again) }
            }
            k = scheduler.answer(k, way: x, grade: g, at: t, seed: 0)
        }
        return k
    }

    /// Adds an answer. `before`: the word's cards just before it (the base, when the record starts now and the word
    /// already had history).
    public static func log(_ entry: RecordEntry, to L: inout [RecordEntry], base: inout RecordBase?, before: Ways, scheduler: Scheduler) {
        if L.isEmpty, base == nil, !before.started.isEmpty { base = RecordBase(t: entry.t, ways: before) }
        L.append(entry)
        cap(&L, base: &base, scheduler: scheduler)
    }

    public static func cap(_ L: inout [RecordEntry], base: inout RecordBase?, scheduler: Scheduler) {
        guard L.count > limit else { return }
        let cut = L.count - keep
        let k = replay(Array(L[..<cut]), base: base, scheduler: scheduler)
        base = RecordBase(t: L[cut].t, ways: k)
        L = Array(L[cut...])
    }

    /// Two copies of a record (from two devices): every answer once, in time order.
    public static func merge(_ a: [RecordEntry], _ b: [RecordEntry]) -> [RecordEntry] {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        var seen = Set<String>()
        var out: [RecordEntry] = []
        for e in a + b where seen.insert("\(e.t)\(e.code)\(e.g)").inserted { out.append(e) }
        return out.sorted { $0.t < $1.t }
    }

    /// Of two starting states, the earlier one, unless the word was started over: then the latest start-over.
    public static func merge(_ a: RecordBase?, _ b: RecordBase?) -> RecordBase? {
        guard let a else { return b }
        guard let b else { return a }
        if a.reset || b.reset {
            if a.reset && b.reset { return a.t >= b.t ? a : b }
            return a.reset ? a : b
        }
        return a.t <= b.t ? a : b
    }
}
