import Foundation

/// A pop quiz to deliver as a notification: one word, three possible meanings.
public struct PlannedQuiz: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var fireDate: Date
    public var wordID: String
    public var hebrew: String
    public var transliteration: String
    public var choices: [String]
    public var correctIndex: Int
}

/// Plans pop quizzes inside the learner's waking hours, each aimed at a word that is about to
/// drop below the target recall around the time it fires.
public struct NotificationPlanner: Sendable {
    public var days: Int

    public init(days: Int = 2) { self.days = days }

    public func plan(_ library: Library, at now: Date, scheduler: Scheduler, calendar: Calendar = .current) -> [PlannedQuiz] {
        let s = library.settings
        guard s.popQuizzesPerDay > 0, s.popQuizEndHour > s.popQuizStartHour else { return [] }
        let candidates = library.words.filter { !$0.suspended && $0.card.phase != .new }
        guard candidates.count >= 3 else { return [] }

        var out: [PlannedQuiz] = []
        var used: Set<String> = []
        var rng = SplitMix64(seed: DayKey.of(now, calendar: calendar).stableSeed)
        let startOfToday = calendar.startOfDay(for: now)

        for dayOffset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
            let windowStart = day.addingTimeInterval(Double(s.popQuizStartHour) * 3600)
            let windowEnd = day.addingTimeInterval(Double(s.popQuizEndHour) * 3600)
            let span = windowEnd.timeIntervalSince(windowStart)
            let n = s.popQuizzesPerDay
            for k in 0..<n {
                // Evenly spaced, with up to ±20 min of jitter so it doesn't feel like an alarm.
                let base = windowStart.addingTimeInterval(span * (Double(k) + 0.5) / Double(n))
                let jitter = Double(Int.random(in: -1200...1200, using: &rng))
                let fire = min(max(base.addingTimeInterval(jitter), windowStart), windowEnd)
                guard fire > now.addingTimeInterval(120) else { continue }

                // The word with the lowest predicted recall at fire time that isn't used yet.
                let pick = candidates
                    .filter { !used.contains($0.id) }
                    .min { scheduler.retrievability($0.card, at: fire) < scheduler.retrievability($1.card, at: fire) }
                guard let w = pick else { continue }
                used.insert(w.id)

                // Two wrong meanings, picked at random: different from each other, and sharing no
                // meaning word with the right one (both could be right). A few random picks are
                // enough; going through every word would cost far more.
                var seen: Set<String> = [HebrewText.key(w.meaning)]
                let gloss = QuizEngine.glossWords(w.meaning)
                var others: [String] = []
                var tries = 0
                while others.count < 2, tries < 200 {
                    tries += 1
                    let o = candidates[Int.random(in: 0..<candidates.count, using: &rng)]
                    guard o.id != w.id, seen.insert(HebrewText.key(o.meaning)).inserted,
                          gloss.isDisjoint(with: QuizEngine.glossWords(o.meaning)) else { continue }
                    others.append(o.meaning)
                }
                var choices = [w.meaning] + others
                choices.shuffle(using: &rng)
                let quizID = "pop-\(DayKey.of(fire, calendar: calendar))-\(k)"
                out.append(PlannedQuiz(
                    id: quizID,
                    fireDate: fire,
                    wordID: w.id,
                    hebrew: w.display(fadeAfterDays: s.niqqudFadeDays),
                    transliteration: w.transliteration,
                    choices: choices,
                    correctIndex: choices.firstIndex(of: w.meaning) ?? 0
                ))
            }
        }
        return out
    }
}
