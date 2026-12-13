import WidgetKit
import SwiftUI
import AppIntents
import HebrewCore

@main
struct HebrewWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WordWidget()
        MissionsWidget()
    }
}

// MARK: - Entry

struct WidgetWord: Hashable {
    var id: String
    var display: String
    var hebrew: String
    var transliteration: String
    var meaning: String
    var isNew: Bool
}

struct WidgetChoice: Hashable, Identifiable {
    var id: String
    var text: String
}

struct WordEntry: TimelineEntry {
    var date: Date
    var word: WidgetWord?
    var choices: [WidgetChoice]
    var dueCount: Int
    var reviewsToday: Int
    var streak: Int
    var revealed: Bool
    var result: WidgetState.LastResult?
    var situationTitle: String?
    var nextDue: Date?

    static let sample = WordEntry(
        date: Date(),
        word: WidgetWord(id: "line.1", display: "תּוֹר", hebrew: "תּוֹר", transliteration: "tor", meaning: "line (queue)", isNew: false),
        choices: [WidgetChoice(id: "line.1", text: "line (queue)"), WidgetChoice(id: "x", text: "wallet")],
        dueCount: 3, reviewsToday: 12, streak: 4, revealed: false, result: nil, situationTitle: nil, nextDue: nil
    )

    /// Show answer feedback for 20 seconds after a tap.
    var recentResult: WidgetState.LastResult? {
        guard let r = result, date.timeIntervalSince(r.at) < 20 else { return nil }
        return r
    }
}

// MARK: - Provider

struct WordProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WordEntry { .sample }

    func snapshot(for configuration: WordWidgetConfiguration, in context: Context) async -> WordEntry {
        context.isPreview ? .sample : makeEntry(configuration, at: Date())
    }

    func timeline(for configuration: WordWidgetConfiguration, in context: Context) async -> Timeline<WordEntry> {
        let now = Date()
        var entries = [makeEntry(configuration, at: now)]
        // Clear the answer feedback after it has been seen.
        if let r = entries[0].recentResult {
            entries.append(makeEntry(configuration, at: r.at.addingTimeInterval(21)))
        }
        // Refresh when the next word falls due, or in 30 minutes.
        let next = min(entries[0].nextDue ?? .distantFuture, now.addingTimeInterval(30 * 60))
        return Timeline(entries: entries, policy: .after(max(next, now.addingTimeInterval(60))))
    }

    func makeEntry(_ configuration: WordWidgetConfiguration, at now: Date) -> WordEntry {
        let lib = SharedStore.store.load()
        let scheduler = SharedStore.scheduler(for: lib)
        let situation = configuration.situation?.situation
        var word: Word?
        if let situation {
            for tag in situation.tags {
                if let w = lib.spotlightWord(at: now, scheduler: scheduler, tag: tag) { word = w; break }
            }
        }
        if word == nil { word = lib.spotlightWord(at: now, scheduler: scheduler) }
        let stats = lib.stats(at: now, scheduler: scheduler)

        var choices: [WidgetChoice] = []
        if let w = word {
            var rng = SplitMix64(seed: w.id.stableSeed &+ UInt64(w.card.reps))
            let other = lib.activeWords
                .filter { $0.id != w.id && HebrewText.key($0.meaning) != HebrewText.key(w.meaning) }
                .randomElement(using: &rng)
            choices = [WidgetChoice(id: w.id, text: w.meaning)]
            if let other { choices.append(WidgetChoice(id: other.id, text: other.meaning)) }
            choices.shuffle(using: &rng)
        }

        let revealedID = WidgetState.revealedWordID
        return WordEntry(
            date: now,
            word: word.map {
                WidgetWord(
                    id: $0.id,
                    display: $0.display(fadeAfterDays: lib.settings.niqqudFadeDays),
                    hebrew: $0.hebrew,
                    transliteration: $0.transliteration,
                    meaning: $0.meaning,
                    isNew: $0.card.phase == .new
                )
            },
            choices: choices,
            dueCount: stats.dueNow,
            reviewsToday: stats.reviewsToday,
            streak: stats.streak,
            revealed: word != nil && revealedID == word?.id,
            result: WidgetState.lastResult,
            situationTitle: situation?.title,
            nextDue: stats.nextDue
        )
    }
}

// MARK: - Word widget

struct WordWidget: Widget {
    let kind = "WordWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: WordWidgetConfiguration.self, provider: WordProvider()) { entry in
            WordWidgetView(entry: entry)
        }
        .configurationDisplayName("Hebrew word")
        .description("The word you're closest to forgetting. Tap to reveal, then say if you knew it.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .systemSmall, .systemMedium])
    }
}

struct WordWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WordEntry

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var statusLine: String {
        if entry.dueCount > 0 { return "Hebrew · \(entry.dueCount) due" }
        if entry.word?.isNew == true { return "Hebrew · new word" }
        return "Hebrew · practice"
    }

    // MARK: lock screen

    private var inline: some View {
        Group {
            if let w = entry.word {
                Text("\(w.display) · \(entry.dueCount) due")
            } else {
                Text("Hebrew: add words")
            }
        }
        .widgetURL(DeepLink.session)
    }

    private var circular: some View {
        let total = max(entry.reviewsToday + entry.dueCount, 1)
        return Gauge(value: Double(entry.reviewsToday), in: 0...Double(total)) {
            Image(systemName: "character.book.closed")
        } currentValueLabel: {
            Text("\(entry.dueCount)")
                .font(.system(.title3, design: .rounded).weight(.semibold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetURL(DeepLink.session)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    private var rectangular: some View {
        Group {
            if let r = entry.recentResult {
                VStack(alignment: .leading, spacing: 1) {
                    Label(r.correct ? "Right" : "It means", systemImage: r.correct ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                        .font(.caption2.weight(.semibold))
                    Text(r.hebrew).font(.headline)
                    Text(r.correct ? "Back \(r.nextDue.relativeComeback())" : r.meaning)
                        .font(.caption2).lineLimit(1)
                }
            } else if let w = entry.word {
                if entry.revealed {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(w.hebrew).font(.headline).lineLimit(1)
                            Text(w.meaning).font(.caption).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Button(intent: AnswerWordIntent(wordID: w.id, knew: false)) {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("I didn't know it")
                        Button(intent: AnswerWordIntent(wordID: w.id, knew: true)) {
                            Image(systemName: "checkmark")
                        }
                        .accessibilityLabel("I knew it")
                    }
                    .buttonStyle(.plain)
                    .font(.title3.weight(.semibold))
                } else {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(statusLine).font(.caption2).foregroundStyle(.secondary)
                            Text(w.display).font(.system(size: 26, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Button(intent: RevealWordIntent(wordID: w.id)) {
                            Image(systemName: "eye")
                                .font(.title3.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show the meaning")
                    }
                }
            } else {
                Text("Add Hebrew words to start").font(.caption)
            }
        }
        .widgetURL(DeepLink.session)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    // MARK: home screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.situationTitle ?? statusLine)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
            Spacer(minLength: 0)
            if let r = entry.recentResult {
                resultBlock(r)
            } else if let w = entry.word {
                Text(w.display)
                    .font(Theme.hebrew(34))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if entry.revealed {
                    Text(w.meaning).font(.footnote.weight(.medium)).lineLimit(2)
                    HStack(spacing: 8) {
                        Button(intent: AnswerWordIntent(wordID: w.id, knew: false)) {
                            Label("Didn't", systemImage: "xmark").labelStyle(.iconOnly).frame(maxWidth: .infinity)
                        }
                        .tint(Theme.led)
                        Button(intent: AnswerWordIntent(wordID: w.id, knew: true)) {
                            Label("Knew it", systemImage: "checkmark").labelStyle(.iconOnly).frame(maxWidth: .infinity)
                        }
                        .tint(Theme.right)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button(intent: RevealWordIntent(wordID: w.id)) {
                        Text("Show").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            } else {
                Text("Add words in the app").font(.footnote)
            }
        }
        .foregroundStyle(.white)
        .widgetURL(DeepLink.session)
        .containerBackground(for: .widget) { Theme.skyGradient }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.situationTitle ?? statusLine)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer(minLength: 0)
                if let w = entry.word {
                    Text(w.display)
                        .font(Theme.hebrew(40))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text(entry.streak > 0 ? "\(entry.streak)-day streak" : "Start a streak today")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 8) {
                if let r = entry.recentResult {
                    resultBlock(r)
                } else if let w = entry.word {
                    ForEach(entry.choices) { choice in
                        Button(intent: PickMeaningIntent(wordID: w.id, chosenID: choice.id)) {
                            Text(choice.text)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white.opacity(0.92))
                        .foregroundStyle(Theme.seaDeep)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(.white)
        .widgetURL(DeepLink.session)
        .containerBackground(for: .widget) { Theme.skyGradient }
    }

    @ViewBuilder
    private func resultBlock(_ r: WidgetState.LastResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(r.correct ? "Right" : "Not quite", systemImage: r.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(r.correct ? Theme.rightSoft : Theme.wrongSoft)
            Text(r.hebrew).font(Theme.hebrew(24))
            Text(r.meaning).font(.footnote).lineLimit(2)
            Text("Back \(r.nextDue.relativeComeback())").font(.caption2).foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Missions widget

struct CompleteMissionIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark a mission done"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Mission ID") var missionID: String

    init() {}
    init(missionID: String) { self.missionID = missionID }

    func perform() async throws -> some IntentResult {
        SharedStore.store.update { lib in
            lib.completeMission(missionID, at: Date(), scheduler: SharedStore.scheduler(for: lib))
        }
        return .result()
    }
}

struct MissionItem: Hashable, Identifiable {
    var id: String
    var kind: MissionKind
    var text: String
    var done: Bool
}

struct MissionEntry: TimelineEntry {
    var date: Date
    var items: [MissionItem]
}

struct MissionProvider: TimelineProvider {
    func placeholder(in context: Context) -> MissionEntry {
        MissionEntry(date: Date(), items: [
            MissionItem(id: "1", kind: .say, text: "Use “מִי אַחֲרוֹן?” while you wait in a line today.", done: false),
            MissionItem(id: "2", kind: .write, text: "Use “לְחַכּוֹת” in a WhatsApp message today.", done: true),
            MissionItem(id: "3", kind: .spot, text: "Spot “מִבְצָע” today: on a sign or in a shop.", done: false)
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (MissionEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MissionEntry>) -> Void) {
        let now = Date()
        let tomorrow = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)).addingTimeInterval(60)
        completion(Timeline(entries: [entry(at: now)], policy: .after(min(tomorrow, now.addingTimeInterval(3600)))))
    }

    private func entry(at now: Date) -> MissionEntry {
        let lib = SharedStore.store.update { $0.refreshMissions(at: now) }
        let items = lib.missions.compactMap { m -> MissionItem? in
            guard let w = lib.word(m.wordID) else { return nil }
            return MissionItem(id: m.id, kind: m.kind, text: m.text(for: w, fadeAfterDays: lib.settings.niqqudFadeDays), done: m.done)
        }
        return MissionEntry(date: now, items: items)
    }
}

struct MissionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MissionsWidget", provider: MissionProvider()) { entry in
            MissionsWidgetView(entry: entry)
        }
        .configurationDisplayName("Use it today")
        .description("Three small missions to use your Hebrew words in real life.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct MissionsWidgetView: View {
    let entry: MissionEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Use it today").font(.headline)
                Spacer()
                Text("\(entry.items.filter(\.done).count)/\(entry.items.count)")
                    .font(Theme.number(15))
                    .foregroundStyle(Theme.led)
            }
            if entry.items.isEmpty {
                Text("Learn a few words first. Missions appear the next morning.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(entry.items) { item in
                Button(intent: CompleteMissionIntent(missionID: item.id)) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.done ? Theme.right : .secondary)
                            .font(.body)
                        Text(item.text)
                            .font(.footnote)
                            .strikethrough(item.done)
                            .foregroundStyle(item.done ? Color.secondary : Color.primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .disabled(item.done)
            }
            Spacer(minLength: 0)
        }
        .containerBackground(.background, for: .widget)
    }
}
