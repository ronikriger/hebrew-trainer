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

    /// With the memory weights fitted to your own answers, when there are some.
    public init(library: Library) {
        self.init(settings: library.settings)
        if let p = library.memoryFit { parameters = p }
    }

    /// Predicted chance of recalling the word right now.
    public func retrievability(_ card: CardState, at now: Date) -> Double {
        guard card.phase != .new, let last = card.lastReview, card.stability > 0 else { return 0 }
        return FSRS.retrievability(elapsedDays: now.timeIntervalSince(last) / Self.day, stability: card.stability)
    }

    /// Applies one review to the meaning's card (see `step` for any way) and returns the new card state.
    public func review(_ card: CardState, grade: Grade, at now: Date, seed: UInt64 = 0) -> CardState {
        step(card, grade: grade, at: now, seed: seed, way: .meaning)
    }

    /// Where each grade would send this card. Useful for showing "next: in 3 days".
    public func preview(_ card: CardState, at now: Date) -> [Grade: Date] {
        var out: [Grade: Date] = [:]
        for g in Grade.allCases { out[g] = review(card, grade: g, at: now).due }
        return out
    }

    /// Whole days, at least 1, spread a little (by the seed) so words learned together don't stay together.
    /// The same formula as the web app's.
    func intervalDays(_ stability: Double, seed: UInt64) -> Double {
        var days = FSRS.interval(stability: stability, retention: retention)
        days = min(max(days.rounded(), 1), maximumIntervalDays)
        if fuzz, days >= 3 {
            let spread = max(1, (days * 0.05).rounded())
            days = min(max(days + Double(seed % UInt64(2 * spread + 1)) - spread, 2), maximumIntervalDays)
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
