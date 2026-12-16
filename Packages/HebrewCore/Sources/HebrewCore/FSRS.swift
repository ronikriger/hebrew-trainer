import Foundation

/// FSRS-4.5 memory model (Free Spaced Repetition Scheduler) with its published default weights.
///
/// Stability S: days until predicted recall drops to 90%.
/// Difficulty D: 1...10, how hard the word is for this learner.
/// Retrievability R: predicted chance of recall right now.
public struct FSRSParameters: Codable, Hashable, Sendable {
    public var w: [Double]
    /// How strong understanding it in a sentence, and producing it, start after their first answer (Again, Hard,
    /// Good, Easy). The meaning uses w[0...3].
    public var s0c: [Double]
    public var s0r: [Double]

    public static let defaultWeights: [Double] = [
        0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031,
        1.6474, 0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755
    ]

    public init(w: [Double] = FSRSParameters.defaultWeights, s0c: [Double]? = nil, s0r: [Double]? = nil) {
        precondition(w.count == 17, "FSRS-4.5 needs 17 weights")
        self.w = w
        self.s0c = s0c ?? Array(w[0..<4])
        self.s0r = s0r ?? Array(w[0..<4])
    }

    /// Weights fitted to your own answers by the web app (its META.fit.P: { w: [17], s0: { c: [4], r: [4] } }), or nil
    /// when they're missing or out of shape.
    public init?(webFit any: Any?) {
        guard let d = any as? [String: Any], let w = (d["w"] as? [Any])?.compactMap({ ($0 as? NSNumber)?.doubleValue }), w.count == 17,
              let s0 = d["s0"] as? [String: Any],
              let c = (s0["c"] as? [Any])?.compactMap({ ($0 as? NSNumber)?.doubleValue }), c.count == 4,
              let r = (s0["r"] as? [Any])?.compactMap({ ($0 as? NSNumber)?.doubleValue }), r.count == 4,
              (w + c + r).allSatisfy(\.isFinite) else { return nil }
        self.init(w: w, s0c: c, s0r: r)
    }

    public var webFit: [String: Any] { ["w": w, "s0": ["c": s0c, "r": s0r]] }

    enum CodingKeys: String, CodingKey { case w, s0c, s0r }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let w = try c.decode([Double].self, forKey: .w)
        self.init(w: w.count == 17 ? w : FSRSParameters.defaultWeights,
                  s0c: (try? c.decodeIfPresent([Double].self, forKey: .s0c)).flatMap { $0?.count == 4 ? $0 : nil },
                  s0r: (try? c.decodeIfPresent([Double].self, forKey: .s0r)).flatMap { $0?.count == 4 ? $0 : nil })
    }

    /// Stability after a way's first answer.
    public func initialStability(_ g: Grade, way: Side) -> Double {
        let i = g.rawValue - 1
        switch way {
        case .meaning: return max(w[i], 0.1)
        case .context: return max(s0c[i], 0.1)
        case .produce: return max(s0r[i], 0.1)
        }
    }
}

public enum FSRS {
    public static let decay: Double = -0.5
    /// Chosen so that R = 90% exactly when elapsed time equals stability.
    public static let factor: Double = 19.0 / 81.0 // = 0.9^(1/decay) - 1, written exactly as in the web engine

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
