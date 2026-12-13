import Foundation

/// Decides when each word comes back.
///
/// New words go through short learning steps on day one (1 min, 10 min, 1 h, 4 h), then FSRS spaces
/// them out so each review lands when predicted recall falls to the target retention (90%).
/// Missed review words go through relearning steps (10 min, 1 h) and lose stability.
public struct Scheduler: Sendable {
    public var parameters = FSRSParameters()
    public var retention: Double
    public var learningSteps: [TimeInterval]
    public var relearningSteps: [TimeInterval]
    public var maximumIntervalDays: Double
    public var fuzz: Bool

    public static let day: TimeInterval = 86_400

    public init(
        retention: Double = 0.9,
        learningSteps: [TimeInterval] = [60, 600, 3_600, 4 * 3_600],
        relearningSteps: [TimeInterval] = [600, 3_600],
        maximumIntervalDays: Double = 3 * 365,
        fuzz: Bool = true
    ) {
        self.retention = retention
        self.learningSteps = learningSteps
        self.relearningSteps = relearningSteps
        self.maximumIntervalDays = maximumIntervalDays
        self.fuzz = fuzz
    }

    public init(settings: LearnerSettings) {
        self.init(retention: settings.desiredRetention)
    }

    /// Predicted chance of recalling the word right now.
    public func retrievability(_ card: CardState, at now: Date) -> Double {
        guard card.phase != .new, let last = card.lastReview, card.stability > 0 else { return 0 }
        return FSRS.retrievability(elapsedDays: now.timeIntervalSince(last) / Self.day, stability: card.stability)
    }

    /// Applies one review and returns the new card state.
    public func review(_ card: CardState, grade: Grade, at now: Date, seed: UInt64 = 0) -> CardState {
        var c = card
        let p = parameters

        switch c.phase {
        case .new:
            c.stability = FSRS.initialStability(grade, p)
            c.difficulty = FSRS.initialDifficulty(grade, p)
            switch grade {
            case .again:
                enterSteps(&c, phase: .learning, step: 0, now: now)
            case .hard:
                c.phase = .learning
                c.step = 0
                c.due = now + hardDelay(learningSteps, step: 0)
            case .good:
                enterSteps(&c, phase: .learning, step: 1, now: now)
            case .easy:
                graduate(&c, now: now, seed: seed)
            }

        case .learning, .relearning:
            let steps = c.phase == .learning ? learningSteps : relearningSteps
            c.difficulty = FSRS.nextDifficulty(c.difficulty, grade, p)
            switch grade {
            case .again:
                if c.phase == .learning {
                    c.stability = min(c.stability, FSRS.initialStability(.again, p))
                }
                enterSteps(&c, phase: c.phase, step: 0, now: now)
            case .hard:
                c.due = now + hardDelay(steps, step: c.step)
            case .good:
                enterSteps(&c, phase: c.phase, step: c.step + 1, now: now)
            case .easy:
                if c.phase == .learning {
                    c.stability = max(c.stability, FSRS.initialStability(.easy, p))
                }
                graduate(&c, now: now, seed: seed)
            }

        case .review:
            let elapsed = c.lastReview.map { max(0, now.timeIntervalSince($0) / Self.day) } ?? 0
            let r = FSRS.retrievability(elapsedDays: elapsed, stability: max(c.stability, 0.1))
            let oldD = c.difficulty
            if grade == .again {
                c.lapses += 1
                c.stability = FSRS.forgetStability(d: oldD, s: max(c.stability, 0.1), r: r, p)
                c.difficulty = FSRS.nextDifficulty(oldD, grade, p)
                if relearningSteps.isEmpty {
                    graduate(&c, now: now, seed: seed)
                } else {
                    enterSteps(&c, phase: .relearning, step: 0, now: now)
                }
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

    /// Where each grade would send this card. Useful for showing "next: in 3 days".
    public func preview(_ card: CardState, at now: Date) -> [Grade: Date] {
        var out: [Grade: Date] = [:]
        for g in Grade.allCases { out[g] = review(card, grade: g, at: now).due }
        return out
    }

    // MARK: helpers

    private func enterSteps(_ c: inout CardState, phase: CardPhase, step: Int, now: Date) {
        let steps = phase == .learning ? learningSteps : relearningSteps
        if step >= steps.count {
            graduate(&c, now: now, seed: 0)
        } else {
            c.phase = phase
            c.step = step
            c.due = now + steps[step]
        }
    }

    private func hardDelay(_ steps: [TimeInterval], step: Int) -> TimeInterval {
        guard !steps.isEmpty else { return 600 }
        let current = steps[min(step, steps.count - 1)]
        if step == 0, steps.count > 1 { return (steps[0] + steps[1]) / 2 }
        return current
    }

    private func graduate(_ c: inout CardState, now: Date, seed: UInt64) {
        c.phase = .review
        c.step = 0
        c.due = now + intervalDays(c.stability, seed: seed) * Self.day
    }

    /// Whole days, at least 1, with a little deterministic fuzz so reviews don't bunch up.
    func intervalDays(_ stability: Double, seed: UInt64) -> Double {
        var days = FSRS.interval(stability: stability, retention: retention)
        days = min(max(days.rounded(), 1), maximumIntervalDays)
        if fuzz, days >= 3 {
            var rng = SplitMix64(seed: seed &+ UInt64(days))
            let spread = max(1, (days * 0.05).rounded())
            let offset = Double(Int.random(in: -Int(spread)...Int(spread), using: &rng))
            days = min(max(days + offset, 2), maximumIntervalDays)
        }
        return days
    }
}

/// Small, fast, seedable random generator, so scheduling and tests are repeatable.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

public extension String {
    /// A stable 64-bit seed from a string (FNV-1a), for deterministic per-word randomness.
    var stableSeed: UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for b in utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01B3 }
        return h
    }
}
