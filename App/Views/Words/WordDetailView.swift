import SwiftUI
import Charts
import HebrewCore

/// Everything about one word: how strong the memory is, examples, history, and actions.
struct WordDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let wordID: String
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var copied = false
    @State private var copiedHook = false

    var body: some View {
        if let word = model.library.word(wordID) {
            content(word)
        } else {
            ContentUnavailableView("Word deleted", systemImage: "trash")
        }
    }

    private func content(_ word: Word) -> some View {
        let now = Date()
        let scheduler = model.scheduler
        let recall = scheduler.retrievability(word.card, at: now)
        let history = model.library.history(of: word.id)
        let maturity = word.maturity(knownThreshold: model.settings.knownThresholdDays)

        return List {
            Section {
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Pill(text: word.masteryState.label, symbol: word.masteryState == .new ? "circle" : "checkmark.seal.fill", tint: word.masteryState.color)
                        if let rank = word.rank {
                            Pill(text: "#\(rank) most common", symbol: "chart.bar.fill", tint: Theme.dusk)
                        }
                    }
                    if word.card.phase != .new { MaturityBadge(maturity: maturity) }
                    HebrewWordView(word: word, size: 52, forceNiqqud: true)
                    if word.unvocalized != word.hebrew {
                        Text("Written without niqqud: \(word.unvocalized)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text(word.meaning)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    if !word.notes.isEmpty {
                        Text(word.notes)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if !word.memoryHook.isEmpty {
                        HookView(text: word.memoryHook)
                    }
                    Button {
                        model.startSession(.words([word.id]))
                    } label: {
                        Label("Practise now", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            MasterySection(word: word)

            if word.card.phase != .new {
                Section("Memory") {
                    MemoryGauge(recall: recall)
                    LabeledContent("Comes back", value: word.card.isDue(at: now) ? "Now" : word.card.due.formatted(.relative(presentation: .named)))
                    LabeledContent("Memory lasts about", value: Self.days(word.card.stability))
                    LabeledContent("Reviews", value: "\(word.card.reps)")
                    if word.card.lapses > 0 {
                        LabeledContent("Forgotten", value: "\(word.card.lapses) \(word.card.lapses == 1 ? "time" : "times")")
                    }
                    LabeledContent("Used in real life", value: "\(word.realLifeUses) \(word.realLifeUses == 1 ? "time" : "times")")
                    LabeledContent("Niqqud", value: word.showsNiqqud(fadeAfterDays: model.settings.niqqudFadeDays) ? "Shown while it's new" : "Faded: you read it like a native")
                }
            } else {
                Section {
                    Label("New: you'll meet it in a coming session.", systemImage: "sparkle")
                        .foregroundStyle(.secondary)
                }
            }

            if !word.examples.isEmpty {
                Section("Examples") {
                    ForEach(word.examples, id: \.self) { ex in
                        VStack(alignment: .trailing, spacing: 4) {
                            HStack {
                                SpeakButton(text: HebrewText.stripNiqqud(ex.hebrew), size: .body)
                                Spacer()
                                Text(ex.hebrew).font(Theme.hebrew(19, weight: .medium)).multilineTextAlignment(.trailing).hebrewText()
                            }
                            Text(ex.english).font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section {
                Button {
                    UIPasteboard.general.string = "Give me 3 short everyday example sentences with the Hebrew word \(word.unvocalized) (\(word.meaning)), with niqqud, transliteration and English. Format them as a table: Hebrew | Transliteration | Meaning | Example | Example translation."
                    copied = true
                    Haptics.tap()
                } label: {
                    Label(copied ? "Copied. Paste it into Claude" : "Ask Claude for more examples", systemImage: copied ? "checkmark" : "bubble.left.and.text.bubble.right")
                }
                Button {
                    UIPasteboard.general.string = claudeHookPrompt(for: word)
                    copiedHook = true
                    Haptics.tap()
                } label: {
                    Label(copiedHook ? "Copied. Paste it into Claude" : "Ask Claude for a memory hook", systemImage: copiedHook ? "checkmark" : "lightbulb")
                }
            } footer: {
                Text("Copies a request you can paste into your Hebrew practice chat. Add the answer with Edit.")
            }

            if history.count > 1 {
                Section("Strength over time") {
                    StrengthChart(word: word, history: history, scheduler: scheduler)
                        .frame(height: 160)
                        .padding(.vertical, 6)
                }
            }

            if !history.isEmpty {
                Section("History") {
                    ForEach(Array(history.suffix(30).reversed().enumerated()), id: \.offset) { _, log in
                        HStack {
                            Image(systemName: log.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(log.correct ? Theme.right : Theme.led)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Self.surfaceTitle(log)).font(.subheadline)
                                Text(log.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let s = log.seconds {
                                Text(String(format: "%.1f s", s)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                Button(word.suspended ? "Resume this word" : "Pause this word") {
                    model.mutate { lib in
                        if let i = lib.index(of: word.id) { lib.words[i].suspended.toggle() }
                    }
                }
                if word.card.phase != .new {
                    Button("Start this word over") {
                        model.mutate { lib in
                            if let i = lib.index(of: word.id) { lib.words[i].card = CardState() }
                        }
                    }
                }
                Button("Delete word", role: .destructive) { confirmDelete = true }
            } footer: {
                Text(word.isOwn ? "Added \(word.addedAt.formatted(date: .abbreviated, time: .omitted)) from your practice." : "From the \(word.pack.flatMap { StarterPacks.pack($0)?.title } ?? "starter") pack.")
            }
        }
        .navigationTitle(word.unvocalized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Edit") { editing = true }
        }
        .sheet(isPresented: $editing) {
            EditWordView(word: word)
        }
        .confirmationDialog("Delete this word and its history?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                model.mutate { $0.delete(word.id) }
            }
        }
    }

    static func days(_ d: Double) -> String {
        if d < 1 { return "less than a day" }
        if d < 60 { return "\(Int(d.rounded())) days" }
        if d < 730 { return "\(Int((d / 30).rounded())) months" }
        return String(format: "%.1f years", d / 365)
    }

    static func surfaceTitle(_ log: ReviewLog) -> String {
        let place: String
        switch log.surface {
        case .session: place = "Session"
        case .situation: place = "Situation"
        case .extra: place = "Extra practice"
        case .widget: place = "Lock screen"
        case .notification: place = "Pop quiz"
        case .mission: place = "Used in real life"
        case .shortcut: place = "Shortcut"
        }
        if let kind = log.kind, log.surface != .mission, log.surface != .widget, log.surface != .notification {
            return "\(place) · \(kind.title)"
        }
        return place
    }
}

/// "Chance you'd remember it right now."
private struct MemoryGauge: View {
    var recall: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Chance you'd remember it now")
                Spacer()
                Text("\(Int((recall * 100).rounded()))%").font(Theme.number(17))
            }
            Gauge(value: recall) { EmptyView() }
                .gaugeStyle(.accessoryLinear)
                .tint(Gradient(colors: [Theme.led, Theme.sun, Theme.right]))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Recall probability across the word's history: the classic forgetting curve, reset at each review.
private struct StrengthChart: View {
    let word: Word
    let history: [ReviewLog]
    let scheduler: Scheduler

    struct Point: Identifiable {
        var id: Int
        var date: Date
        var recall: Double
        var segment: Int
    }

    var body: some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Recall", p.recall), series: .value("Segment", p.segment))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Theme.sea)
            }
            ForEach(Array(history.enumerated()), id: \.offset) { _, log in
                PointMark(x: .value("Date", log.date), y: .value("Recall", 1.0))
                    .foregroundStyle(log.correct ? Theme.right : Theme.led)
                    .symbolSize(30)
            }
            RuleMark(y: .value("Target", scheduler.retention))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(.secondary)
        }
        .chartYScale(domain: 0...1)
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 0.9, 1]) { v in
                AxisGridLine()
                AxisValueLabel { Text("\(Int((v.as(Double.self) ?? 0) * 100))%") }
            }
        }
        .accessibilityLabel("Memory strength over time")
    }

    /// Replays the reviews to draw the decay between them.
    private var points: [Point] {
        var card = CardState()
        var out: [Point] = []
        var id = 0
        let end = Date()
        for (i, log) in history.enumerated() {
            card = scheduler.review(card, grade: log.grade, at: log.date, seed: word.id.stableSeed &+ UInt64(i))
            let next = i + 1 < history.count ? history[i + 1].date : end
            let span = max(next.timeIntervalSince(log.date), 1)
            for k in 0...8 {
                let t = log.date.addingTimeInterval(span * Double(k) / 8)
                out.append(Point(id: id, date: t, recall: scheduler.retrievability(card, at: t), segment: i))
                id += 1
            }
        }
        return out
    }
}

// MARK: - Mastery

/// The rule, step by step: right on 3 days in 3 kinds of question, and used in a sentence.
private struct MasterySection: View {
    @Environment(AppModel.self) private var model
    var word: Word

    var body: some View {
        let m = word.mastery
        let checks = m.bestChecks
        Section {
            if word.masteryState == .knew {
                Label("You said you already knew it. It counts as mastered, and comes back in a few months to check.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Theme.sea)
                Button("I didn't really know it: teach it to me") {
                    model.mutate { $0.unmarkKnew(word.id) }
                }
            } else {
                ForEach(0..<3, id: \.self) { i in
                    step(done: i < checks.count || word.isMastered,
                         title: i < checks.count ? "Right on \(MasteryDay.date(of: checks[i].day).formatted(.dateTime.weekday(.abbreviated).day().month()))" : "Right on a \(["first", "second", "third"][i]) day",
                         detail: i < checks.count ? Self.kindName(checks[i].kind) : (i == checks.count ? nextKindHint : "A different kind of question"))
                }
                step(done: m.usedOn != nil || word.isMastered,
                     title: "Used in a sentence",
                     detail: m.usedOn.map { "On \(MasteryDay.date(of: $0).formatted(.dateTime.weekday(.abbreviated).day().month()))" }
                        ?? "Fill a gap in a real sentence, write your own, or use it in a mission")
                if m.slippedOn != nil {
                    Label("Missed after it was mastered. Get it right on another day to master it again.", systemImage: "arrow.uturn.backward")
                        .font(.footnote)
                        .foregroundStyle(Theme.led)
                }
                if !word.isMastered {
                    Button("I already know this word") {
                        model.mutate { $0.markKnew(word.id) }
                        model.flash("Mastered: you already knew it.")
                    }
                }
            }
        } header: {
            Text("Mastery")
        } footer: {
            if word.isMastered, let at = m.masteredAt, !m.knew {
                Text("Mastered on \(at.formatted(date: .abbreviated, time: .omitted)). It still comes back now and then so it stays mastered.")
            }
        }
    }

    private var nextKindHint: String {
        let have = Set(word.mastery.checks.map(\.kind))
        let n = word.mastery.checkCount
        let next = Mastery.checkKinds.filter { !have.contains($0) }.min { abs(Mastery.tier($0) - n) < abs(Mastery.tier($1) - n) }
        return next.map { "Next: \(Self.kindName($0).lowercased())" } ?? "A different kind of question"
    }

    private func step(done: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Theme.sea : Color.secondary.opacity(0.4))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "done" : "not yet")
    }

    static func kindName(_ kind: QuestionKind) -> String {
        switch kind {
        case .recognize: return "Meaning"
        case .trueFalse: return "True or false"
        case .listen: return "Listening"
        case .pickHebrew: return "Pick the Hebrew"
        case .build: return "Build it"
        case .type: return "Type it"
        case .speak: return "Say it"
        case .context: return "Fill the gap"
        case .sentence: return "Your sentence"
        case .meet: return "First meeting"
        }
    }
}
