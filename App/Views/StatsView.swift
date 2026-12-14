import SwiftUI
import Charts
import HebrewCore

/// Progress: the goal, words growing from new to known, and where the practice happens.
struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedDay: Date? = nil

    var body: some View {
        let now = Date()
        let lib = model.library
        let scheduler = model.scheduler
        let stats = model.stats
        let history = model.stageHistory

        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    GoalCard(stats: model.mastery, daysToGoal: lib.daysToGoal(at: now, scheduler: scheduler), practisedDays: lib.practisedDays())

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatTile(value: "\(stats.streak)", unit: stats.streak == 1 ? "day" : "days", label: "Streak", symbol: "flame.fill")
                        StatTile(value: stats.retention30.map { "\(Int(($0 * 100).rounded()))" } ?? "–", unit: "%", label: "Remembered when asked (30 days)", symbol: "brain.head.profile")
                        StatTile(value: "\(stats.reviewsToday)", unit: "answers", label: "Today", symbol: "checkmark.circle")
                        StatTile(value: "\(lib.words.reduce(0) { $0 + $1.realLifeUses })", unit: "times", label: "Used in real life", symbol: "bubble.left.and.bubble.right.fill")
                    }

                    StageChartCard(history: history, selected: $selectedDay)
                    HeatmapCard(days: lib.heatmap(days: 7 * 17, at: now))
                    ForecastChartCard(forecast: lib.forecast(days: 14, at: now))
                    SurfacesCard(breakdown: lib.surfaceBreakdown(days: 30, at: now))
                    TrickyWordsCard(words: lib.hardestWords(limit: 6))
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Progress")
        }
    }
}

// MARK: - Goal

private struct GoalCard: View {
    var stats: MasteryStats
    var daysToGoal: Int?
    var practisedDays: Int

    var body: some View {
        let fraction = min(Double(stats.done) / Double(max(stats.top, 1)), 1)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: max(fraction, 0.004))
                        .stroke(Theme.sun, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(fraction < 0.1 ? String(format: "%.1f%%", fraction * 100) : "\(Int((fraction * 100).rounded(.down)))%")
                        .font(Theme.number(18))
                }
                .frame(width: 92, height: 92)

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(stats.done.formatted()) of \(stats.top.formatted()) mastered")
                        .font(.title2.bold())
                    Text("\(stats.mastered.formatted()) learned here · \(stats.knew.formatted()) you already knew")
                        .font(.subheadline)
                        .opacity(0.85)
                    Text(paceText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.sun)
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            // Knew · mastered · learning · not started.
            GeometryReader { geo in
                let w = geo.size.width
                let top = CGFloat(max(stats.top, 1))
                HStack(spacing: 2) {
                    Rectangle().fill(.white.opacity(0.7)).frame(width: w * CGFloat(stats.knew) / top)
                    Rectangle().fill(Theme.sun).frame(width: w * CGFloat(stats.mastered) / top)
                    Rectangle().fill(.white.opacity(0.35)).frame(width: w * CGFloat(stats.learning) / top)
                    Rectangle().fill(.white.opacity(0.12))
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                legend(.white.opacity(0.7), "Knew it", stats.knew)
                legend(Theme.sun, "Mastered", stats.mastered)
                legend(.white.opacity(0.35), "Learning", stats.learning)
            }
            .font(.caption)
            if stats.almost > 0 {
                Text("\(stats.almost) words have shown 2 or 3 of the 3 ways.")
                    .font(.caption)
                    .opacity(0.85)
            }
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Theme.seaGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func legend(_ color: Color, _ label: String, _ n: Int) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(label) \(n.formatted())")
        }
    }

    private var paceText: String {
        if daysToGoal == 0 { return "All 4,000 mastered. Remarkable." }
        guard let d = daysToGoal else {
            return practisedDays < 21
                ? "Words take about 3 weeks to master. Your pace shows after 3 weeks of practice (\(practisedDays) so far)."
                : "Master a few words a day to see when you'll finish."
        }
        let date = Calendar.current.date(byAdding: .day, value: d, to: Date()) ?? Date()
        return "At this pace: all mastered by \(date.formatted(.dateTime.month(.wide).year()))."
    }
}

private struct StatTile: View {
    var value: String
    var unit: String
    var label: String
    var symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(Theme.seaLight)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(Theme.number(26))
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Words by stage

private struct StageChartCard: View {
    var history: [StageDay]
    @Binding var selected: Date?

    struct Point: Identifiable {
        var id: String { "\(stage)-\(date.timeIntervalSince1970)" }
        var date: Date
        var stage: String
        var count: Int
    }

    private static let stages = ["Known", "Young", "Learning"]

    var body: some View {
        Card {
            SectionTitle(text: "Words by stage", trailing: "30 days")
            if history.allSatisfy({ $0.total == 0 }) {
                Text("Your first answers will show up here.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    ForEach(points) { p in
                        AreaMark(
                            x: .value("Day", p.date, unit: .day),
                            y: .value("Words", p.count),
                            stacking: .standard
                        )
                        .foregroundStyle(by: .value("Stage", p.stage))
                        .interpolationMethod(.monotone)
                    }
                    if let day = selectedPoint {
                        RuleMark(x: .value("Day", day.date, unit: .day))
                            .foregroundStyle(Color.secondary.opacity(0.5))
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(day.date.formatted(.dateTime.day().month())).font(.caption.bold())
                                    Text("Known \(day.known)")
                                    Text("Young \(day.young)")
                                    Text("Learning \(day.learning)")
                                }
                                .font(.caption2)
                                .padding(8)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            }
                    }
                }
                .chartForegroundStyleScale(domain: Self.stages, range: [Theme.stageKnown, Theme.stageYoung, Theme.stageLearning])
                .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                        AxisValueLabel()
                    }
                }
                .frame(height: 200)
                Text("Words move from learning to young to known as the gaps between reviews grow. Known means you'd still remember it after 3 weeks.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var points: [Point] {
        history.flatMap { d in
            [Point(date: d.date, stage: "Known", count: d.known),
             Point(date: d.date, stage: "Young", count: d.young),
             Point(date: d.date, stage: "Learning", count: d.learning)]
        }
    }

    private var selectedPoint: StageDay? {
        guard let selected else { return nil }
        return history.first { Calendar.current.isDate($0.date, inSameDayAs: selected) }
    }
}

// MARK: - Heatmap

private struct HeatmapCard: View {
    var days: [(date: Date, count: Int)]

    var body: some View {
        let maxCount = max(days.map(\.count).max() ?? 1, 1)
        let active = days.filter { $0.count > 0 }.count
        Card {
            SectionTitle(text: "Practice days", trailing: "\(active) of last \(days.count)")
            // Columns are weeks, rows are weekdays.
            let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 3) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: 3) {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(color(day.count, max: maxCount))
                                    .frame(width: 14, height: 14)
                                    .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted)): \(day.count) answers")
                            }
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
            HStack(spacing: 4) {
                Text("Less").font(.caption2).foregroundStyle(.secondary)
                RoundedRectangle(cornerRadius: 3).fill(Theme.heatEmpty).frame(width: 12, height: 12)
                ForEach(0..<Theme.heatScale.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(Theme.heatScale[i]).frame(width: 12, height: 12)
                }
                Text("More").font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
        }
    }

    private func color(_ count: Int, max: Int) -> Color {
        guard count > 0 else { return Theme.heatEmpty }
        let level = min(Int((Double(count) / Double(max)) * Double(Theme.heatScale.count - 1) + 0.999), Theme.heatScale.count - 1)
        return Theme.heatScale[Swift.max(level, 0)]
    }
}

// MARK: - Forecast

private struct ForecastChartCard: View {
    var forecast: [Int]

    var body: some View {
        Card {
            SectionTitle(text: "Coming up", trailing: "\(forecast.reduce(0, +)) in 2 weeks")
            Chart {
                ForEach(Array(forecast.enumerated()), id: \.offset) { i, n in
                    BarMark(
                        x: .value("Day", Calendar.current.date(byAdding: .day, value: i, to: Calendar.current.startOfDay(for: .now))!, unit: .day),
                        y: .value("Reviews", n),
                        width: .ratio(0.6)
                    )
                    .cornerRadius(4)
                    .foregroundStyle(i == 0 ? Theme.stageKnown : Theme.stageLearning)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks { _ in
                    AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                    AxisValueLabel()
                }
            }
            .frame(height: 140)
            Text("Reviews due each day if you keep up. The first bar is today.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Where you practise

private struct SurfacesCard: View {
    var breakdown: [(surface: Surface, count: Int)]

    var body: some View {
        if !breakdown.isEmpty {
            let total = max(breakdown.reduce(0) { $0 + $1.count }, 1)
            Card {
                SectionTitle(text: "Where you practise", trailing: "30 days")
                ForEach(breakdown, id: \.surface) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label(Self.title(item.surface), systemImage: Self.symbol(item.surface))
                                .font(.subheadline)
                            Spacer()
                            Text("\(item.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.heatEmpty)
                                Capsule().fill(Theme.stageYoung)
                                    .frame(width: max(4, geo.size.width * CGFloat(item.count) / CGFloat(total)))
                            }
                        }
                        .frame(height: 6)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("The more places a word shows up, the better it sticks.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    static func title(_ s: Surface) -> String {
        switch s {
        case .session: return "Quick sessions"
        case .situation: return "Situations"
        case .extra: return "Extra practice"
        case .widget: return "Lock screen & widgets"
        case .notification: return "Pop quizzes"
        case .mission: return "Real-life missions"
        case .shortcut: return "Shortcuts"
        }
    }

    static func symbol(_ s: Surface) -> String {
        switch s {
        case .session: return "timer"
        case .situation: return "mappin.and.ellipse"
        case .extra: return "bolt"
        case .widget: return "lock.iphone"
        case .notification: return "bell"
        case .mission: return "bubble.left.and.bubble.right"
        case .shortcut: return "square.stack.3d.up"
        }
    }
}

// MARK: - Tricky words

private struct TrickyWordsCard: View {
    @Environment(AppModel.self) private var model
    var words: [Word]

    var body: some View {
        if !words.isEmpty {
            Card {
                SectionTitle(text: "Tricky words")
                Text("The ones you've missed most. A focused round on these helps a lot.")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(words) { w in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.meaning).font(.subheadline.weight(.medium))
                            Text("Missed \(w.card.lapses) \(w.card.lapses == 1 ? "time" : "times")").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(w.display(fadeAfterDays: model.settings.niqqudFadeDays)).font(Theme.hebrew(20, weight: .semibold)).hebrewText()
                    }
                }
                Button {
                    model.startSession(.words(words.map(\.id)))
                } label: {
                    Label("Practise these", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}
