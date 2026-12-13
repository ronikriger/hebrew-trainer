import Foundation

/// FSRS-4.5 memory model (Free Spaced Repetition Scheduler) with its published default weights.
///
/// Stability S: days until predicted recall drops to 90%.
/// Difficulty D: 1...10, how hard the word is for this learner.
/// Retrievability R: predicted chance of recall right now.
public struct FSRSParameters: Codable, Hashable, Sendable {
    public var w: [Double]

    public static let defaultWeights: [Double] = [
        0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031,
        1.6474, 0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755
    ]

    public init(w: [Double] = FSRSParameters.defaultWeights) {
        precondition(w.count == 17, "FSRS-4.5 needs 17 weights")
        self.w = w
    }
}

public enum FSRS {
    public static let decay: Double = -0.5
    /// Chosen so that R = 90% exactly when elapsed time equals stability.
    public static let factor: Double = pow(0.9, 1 / decay) - 1 // 19/81

    public static func retrievability(elapsedDays t: Double, stability s: Double) -> Double {
        guard s > 0 else { return 0 }
        return pow(1 + factor * max(t, 0) / s, decay)
    }

    /// Days until recall drops to `retention`.
    public static func interval(stability s: Double, retention r: Double) -> Double {
        s / factor * (pow(r, 1 / decay) - 1)
    }

    public static func initialStability(_ g: Grade, _ p: FSRSParameters) -> Double {
        max(p.w[g.rawValue - 1], 0.1)
    }

    public static func initialDifficulty(_ g: Grade, _ p: FSRSParameters) -> Double {
        clamp(p.w[4] - p.w[5] * Double(g.rawValue - 3))
    }

    public static func nextDifficulty(_ d: Double, _ g: Grade, _ p: FSRSParameters) -> Double {
        let next = d - p.w[6] * Double(g.rawValue - 3)
        // Mean reversion towards the difficulty of a first "good".
        return clamp(p.w[7] * initialDifficulty(.good, p) + (1 - p.w[7]) * next)
    }

    /// Stability after a successful recall.
    public static func recallStability(d: Double, s: Double, r: Double, g: Grade, _ p: FSRSParameters) -> Double {
        let hardPenalty = g == .hard ? p.w[15] : 1
        let easyBonus = g == .easy ? p.w[16] : 1
        let growth = exp(p.w[8]) * (11 - d) * pow(s, -p.w[9]) * (exp(p.w[10] * (1 - r)) - 1) * hardPenalty * easyBonus
        return s * (1 + growth)
    }

    /// Stability after forgetting. Never above the old stability.
    public static func forgetStability(d: Double, s: Double, r: Double, _ p: FSRSParameters) -> Double {
        let next = p.w[11] * pow(d, -p.w[12]) * (pow(s + 1, p.w[13]) - 1) * exp(p.w[14] * (1 - r))
        return min(max(next, 0.1), s)
    }

    static func clamp(_ d: Double) -> Double { min(max(d, 1), 10) }
}
