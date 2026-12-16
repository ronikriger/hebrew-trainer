import Foundation

/// Numbers for the Today and Progress screens.
public struct Stats: Sendable {
    public var dueNow: Int
    public var newLeftToday: Int
    /// Why there are fewer new words today than your setting: reviews piling up, or recent words slipping.
    public var newWordsWhy: NewWordPlan.Why = .none
    public var newCount: Int
    public var learningCount: Int
    public var youngCount: Int
    public var knownCount: Int
    public var reviewsToday: Int
    public var correctToday: Int
    public var streak: Int
    public var reviewedToday: Bool
    /// Correct answers on words that were already in review, last 30 days.
    public var retention30: Double?
    /// Next 7 days, today first (overdue counted today).
    public var forecast: [Int]
    public var nextDue: Date?

    public var total: Int { newCount + learningCount + youngCount + knownCount }
}

public extension Library {

    func stats(at now: Date, scheduler: Scheduler, calendar: Calendar = .current) -> Stats {
        let active = activeWords
        var counts: [Maturity: Int] = [:]
        for w in active { counts[w.maturity(knownThreshold: settings.knownThresholdDays), default: 0] += 1 }

        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let todayLogs = logs.filter { $0.date >= dayStart && $0.date < dayEnd }
        let monthAgo = now.addingTimeInterval(-30 * Scheduler.day)
        let reviewLogs = logs.filter { $0.date >= monthAgo && $0.phaseBefore == .review && $0.surface != .mission }
        let retention = reviewLogs.count >= 10 ? Double(reviewLogs.filter(\.correct).count) / Double(reviewLogs.count) : nil

        let plan = newWordPlan(at: now, calendar: calendar)
        var stats = Stats(
            dueNow: active.reduce(0) { $1.card.isDue(at: now) ? $0 + 1 : $0 },
            newLeftToday: min(plan.count, active.filter { $0.card.phase == .new }.count),
            newCount: counts[.new] ?? 0,
            learningCount: counts[.learning] ?? 0,
            youngCount: counts[.young] ?? 0,
            knownCount: counts[.known] ?? 0,
            reviewsToday: todayLogs.count,
            correctToday: todayLogs.filter(\.correct).count,
            streak: streak(at: now, calendar: calendar),
            reviewedToday: !todayLogs.isEmpty,
            retention30: retention,
            forecast: forecast(days: 7, at: now, calendar: calendar),
            nextDue: active.filter { $0.card.phase != .new && $0.card.due > now }.map(\.card.due).min()
        )
        stats.newWordsWhy = plan.why
        return stats
    }

    /// Days in a row with at least one review. The rest weekday never breaks it,
    /// and today doesn't break it until it's over.
    func streak(at now: Date, calendar: Calendar = .current) -> Int {
        // Days with answers on any of your devices.
        let days = Set(answersByDay(calendar: calendar).filter { $0.value > 0 }.keys)
        var day = calendar.startOfDay(for: now)
        var count = 0
        var number = MasteryDay.number(of: day, calendar: calendar)
        if !days.contains(number) {
            day = calendar.date(byAdding: .day, value: -1, to: day)!
            number -= 1
        }
        var guardDays = 0
        while guardDays < 3650 {
            guardDays += 1
            defer { number -= 1 }
            if days.contains(number) {
                count += 1
            } else if let rest = settings.restWeekday, calendar.component(.weekday, from: day) == rest {
                // Rest day: skip without breaking or counting.
            } else {
                break
            }
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    func forecast(days: Int, at now: Date, calendar: Calendar = .current) -> [Int] {
        var out = Array(repeating: 0, count: days)
        guard days > 0 else { return out }
        let start = calendar.startOfDay(for: now)
        // The end of each day, worked out once.
        let ends: [Date] = (1...days).map { calendar.date(byAdding: .day, value: $0, to: start)! }
        for w in words where !w.suspended && w.card.phase != .new {
            let due = w.card.due
            guard due < ends[days - 1] else { continue }
            if let i = ends.firstIndex(where: { due < $0 }) { out[i] += 1 }
        }
        return out
    }

    /// Reviews per day for the last `days` days, oldest first.
    func heatmap(days: Int, at now: Date, calendar: Calendar = .current) -> [(date: Date, count: Int)] {
        let counts = answersByDay(calendar: calendar)
        let start = calendar.startOfDay(for: now)
        let today = MasteryDay.number(of: start, calendar: calendar)
        return (0..<days).reversed().map { back in
            let d = calendar.date(byAdding: .day, value: -back, to: start)!
            return (d, counts[today - back] ?? 0)
        }
    }

    /// Words you miss most: lapses first, then difficulty.
    func hardestWords(limit: Int = 8) -> [Word] {
        activeWords
            .filter { $0.card.phase != .new && ($0.card.lapses > 0 || $0.card.difficulty > 6) }
            .sorted { ($0.card.lapses, $0.card.difficulty) > ($1.card.lapses, $1.card.difficulty) }
            .prefix(limit)
            .map { $0 }
    }

    func history(of wordID: String) -> [ReviewLog] {
        logs.filter { $0.wordID == wordID }
    }
}

// MARK: - Progress over time

public struct StageDay: Sendable, Hashable {
    public var date: Date
    public var learning: Int
    public var young: Int
    public var known: Int
    public var total: Int { learning + young + known }
}

public extension Library {
    /// How many words were in each stage at the end of each of the last `days` days.
    /// Rebuilt by replaying the review log, so it needs no stored snapshots.
    func stageHistory(days: Int, at now: Date, scheduler: Scheduler, calendar: Calendar = .current) -> [StageDay] {
        let start = calendar.startOfDay(for: now)
        let ends: [Date] = (0..<days).reversed().map { back in
            back == 0 ? now : calendar.date(byAdding: .day, value: 1 - back, to: start)!
        }
        var learning = Array(repeating: 0, count: days)
        var young = Array(repeating: 0, count: days)
        var known = Array(repeating: 0, count: days)
        let threshold = settings.knownThresholdDays
        let active = Set(activeWords.map(\.id))

        var byWord: [String: [ReviewLog]] = [:]
        for l in logs where active.contains(l.wordID) { byWord[l.wordID, default: []].append(l) }

        for (id, wordLogs) in byWord {
            let sorted = wordLogs.sorted { $0.date < $1.date }
            var card = CardState()
            var li = 0
            for (d, end) in ends.enumerated() {
                while li < sorted.count, sorted[li].date <= end {
                    card = scheduler.review(card, grade: sorted[li].grade, at: sorted[li].date, seed: id.stableSeed &+ UInt64(li))
                    li += 1
                }
                switch card.phase {
                case .new: break
                case .learning, .relearning: learning[d] += 1
                case .review:
                    if card.stability >= threshold { known[d] += 1 } else { young[d] += 1 }
                }
            }
        }
        return ends.enumerated().map { StageDay(date: $0.element, learning: learning[$0.offset], young: young[$0.offset], known: known[$0.offset]) }
    }

    /// Reviews by where they happened (session, lock screen, pop quiz...), last `days` days.
    func surfaceBreakdown(days: Int, at now: Date) -> [(surface: Surface, count: Int)] {
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        var counts: [Surface: Int] = [:]
        for l in logs where l.date >= from { counts[l.surface, default: 0] += 1 }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count > $1.count }
    }

    /// Days until every word on the 4,000 list is mastered, at the pace of the last `window` days.
    /// nil until there are three weeks of practice: a word takes about that long to master, so an
    /// earlier guess would be wild.
    func daysToGoal(at now: Date, scheduler: Scheduler, window: Int = 14, calendar: Calendar = .current) -> Int? {
        let g = masteryStats()
        let left = g.top - g.done
        guard left > 0 else { return 0 }
        guard practisedDays(calendar: calendar) >= max(window, 21) else { return nil }
        let since = now.addingTimeInterval(-Double(window) * Scheduler.day)
        let earned = words.reduce(0) { n, w in
            w.isMastered && !w.mastery.knew && (w.mastery.masteredAt ?? .distantPast) >= since ? n + 1 : n
        }
        let perDay = Double(earned) / Double(window)
        guard perDay > 0.05 else { return nil }
        return Int((Double(left) / perDay).rounded(.up))
    }
}
