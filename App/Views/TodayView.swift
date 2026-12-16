import SwiftUI
import HebrewCore

/// The home screen: one big button to start, today's missions, and where you are right now.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var missionForSentence: Mission? = nil

    var body: some View {
        let stats = model.stats
        let g = model.mastery
        // A brand-new learner sorts first, so lessons skip the words they already know.
        let sortFirst = g.unsorted > 0 && g.knew == 0 && g.toLearn == 0 && model.library.logs.isEmpty
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header(stats)
                    if sortFirst { SortCard(stats: g, first: true) }
                    HeroCard(stats: stats)
                    if g.unsorted > 0, !sortFirst { SortCard(stats: g, first: false) }
                    UseItCard(ids: model.wordsNeedingUse)
                    SpotlightCard()
                    missions
                    situations
                    ForecastCard(forecast: stats.forecast)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarHidden(true)
            .refreshable { model.reload() }
            .sheet(item: $missionForSentence) { mission in
                SentenceMissionSheet(mission: mission)
            }
        }
    }

    // MARK: header

    private func header(_ stats: Stats) -> some View {
        let greeting = Greeting.now()
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting.hebrew)
                    .font(Theme.hebrew(30))
                Text(greeting.english + " · " + Date.now.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StreakBadge(streak: stats.streak, reviewedToday: stats.reviewedToday)
        }
        .padding(.top, 12)
    }

    // MARK: missions

    @ViewBuilder
    private var missions: some View {
        let lib = model.library
        let list = lib.missions.filter { lib.word($0.wordID) != nil }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Use it today", trailing: "\(list.filter(\.done).count) of \(list.count) done")
                Text("A word you use in real life sticks far better than one you only tap.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ForEach(list) { mission in
                    MissionRow(mission: mission) {
                        if mission.kind == .sentence || mission.kind == .write {
                            missionForSentence = mission
                        } else {
                            complete(mission)
                        }
                    }
                }
            }
        }
    }

    private func complete(_ mission: Mission) {
        Haptics.right()
        let sched = model.scheduler
        model.mutate { $0.completeMission(mission.id, at: Date(), scheduler: sched) }
        if model.library.missions.allSatisfy(\.done) {
            model.flash("All missions done. כׇּל הַכָּבוֹד!")
        }
    }

    // MARK: situations

    private var situations: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Where are you?")
            Text("Practise the words for the place you're in.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Situation.all) { s in
                        let count = model.library.activeWords.filter { s.matches($0) }.count
                        Button {
                            Haptics.tap()
                            model.startSession(.situation(s.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: s.symbol)
                                    .font(.title2)
                                    .foregroundStyle(Theme.sea)
                                Text(s.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(count == 0 ? "Add a pack" : "\(count) words")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 128, alignment: .leading)
                            .padding(14)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                        .disabled(count == 0)
                        .opacity(count == 0 ? 0.5 : 1)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

// MARK: - Hero

private struct HeroCard: View {
    @Environment(AppModel.self) private var model
    var stats: Stats

    var body: some View {
        let waiting = stats.dueNow + stats.newLeftToday
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 18) {
                TodayRing(done: stats.reviewsToday, waiting: waiting)
                VStack(alignment: .leading, spacing: 4) {
                    if waiting > 0 {
                        Text("\(waiting) words waiting")
                            .font(.title2.bold())
                        Text(detail)
                            .font(.subheadline)
                            .opacity(0.85)
                        if let note = newWordsNote {
                            Text(note)
                                .font(.footnote)
                                .opacity(0.8)
                        }
                    } else {
                        Text("All caught up")
                            .font(.title2.bold())
                        Text(nextText)
                            .font(.subheadline)
                            .opacity(0.85)
                    }
                }
                Spacer(minLength: 0)
            }

            if waiting > 0 {
                Button {
                    Haptics.tap()
                    model.startSession(.standard)
                } label: {
                    Label("Start · \(model.settings.sessionSeconds) seconds", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.led))
                if waiting > 8 {
                    Button {
                        Haptics.tap()
                        model.startSession(.all)
                    } label: {
                        Text("Do all \(waiting), no timer")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: .white.opacity(0.18)))
                }
            } else {
                Button {
                    Haptics.tap()
                    model.startSession(.extra)
                } label: {
                    Label("Extra practice: weakest words", systemImage: "bolt.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: .white.opacity(0.22)))
                .disabled(model.library.words.allSatisfy { $0.card.phase == .new })
            }

            GoalBar(stats: model.mastery)
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Theme.seaGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        var parts: [String] = []
        if stats.dueNow > 0 { parts.append("\(stats.dueNow) to review") }
        if stats.newLeftToday > 0 { parts.append("\(stats.newLeftToday) new") }
        return parts.joined(separator: " · ") + (stats.reviewsToday > 0 ? " · \(stats.reviewsToday) done today" : "")
    }

    /// Why fewer new words than your setting today.
    private var newWordsNote: String? {
        switch stats.newWordsWhy {
        case .backlog: return "Fewer new words today: reviews come first, so they don't pile up."
        case .accuracy: return "Fewer new words today: recent words are slipping, so they get the time."
        default: return nil
        }
    }

    private var nextText: String {
        if let next = stats.nextDue { return "Next word comes back \(next.relativeComeback())." }
        return "Add words to get started."
    }
}

/// Today's progress: answered vs still waiting.
private struct TodayRing: View {
    var done: Int
    var waiting: Int

    var body: some View {
        let total = max(done + waiting, 1)
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 9)
            Circle()
                .trim(from: 0, to: CGFloat(done) / CGFloat(total))
                .stroke(Theme.sun, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(done)").font(Theme.number(22))
                Text("today").font(.caption2).opacity(0.8)
            }
        }
        .frame(width: 78, height: 78)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) answered today, \(waiting) waiting")
    }
}

struct StreakBadge: View {
    var streak: Int
    var reviewedToday: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .foregroundStyle(reviewedToday ? Theme.led : .secondary)
            Text("\(streak)").font(Theme.number(18))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reviewedToday ? "\(streak)-day streak" : "\(streak)-day streak. Practise today to keep it.")
    }
}

// MARK: - Spotlight (the in-app twin of the lock-screen widget)

private struct SpotlightCard: View {
    @Environment(AppModel.self) private var model
    @State private var revealed = false
    @State private var answeredID: String? = nil
    @State private var lastResult: (correct: Bool, due: Date)?

    var body: some View {
        if let word = model.library.spotlightWord(at: Date(), scheduler: model.scheduler) {
            Card {
                HStack {
                    Label("Quick check", systemImage: "lock.iphone")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    MaturityBadge(maturity: word.maturity(knownThreshold: model.settings.knownThresholdDays))
                }
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(word.display(fadeAfterDays: model.settings.niqqudFadeDays))
                            .font(Theme.hebrew(34))
                            .hebrewText()
                        if revealed {
                            Text(word.meaning).font(.headline)
                            if !word.transliteration.isEmpty {
                                Text(word.transliteration).font(.subheadline.italic()).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Do you know it? Say it in your head, then check.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    SpeakButton(text: word.unvocalized)
                }
                if word.card.phase == .new {
                    Text("A new word. It's introduced properly in your next session.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if !revealed {
                    Button("Check") {
                        withAnimation(.snappy) { revealed = true }
                    }
                    .buttonStyle(.bordered)
                } else {
                    HStack(spacing: 10) {
                        Button { answer(word, knew: false) } label: {
                            Label("Didn't know", systemImage: "xmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.led)
                        Button { answer(word, knew: true) } label: {
                            Label("Knew it", systemImage: "checkmark").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.sea)
                    }
                }
                if let r = lastResult {
                    Text(r.correct ? "Nice. That one comes back \(r.due.relativeComeback())." : "No problem: it comes back \(r.due.relativeComeback()).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                }
            }
        }
    }

    private func answer(_ word: Word, knew: Bool) {
        knew ? Haptics.right() : Haptics.wrong()
        let sched = model.scheduler
        let outcome = model.mutate {
            // A self-report: reschedules the word but isn't a mastery check.
            $0.review(word.id, grade: knew ? .good : .again, correct: knew, kind: nil, surface: .widget, seconds: nil, at: Date(), scheduler: sched)
        }
        withAnimation(.snappy) {
            revealed = false
            if let o = outcome { lastResult = (knew, o.card.due) }
        }
    }
}

// MARK: - Missions

private struct MissionRow: View {
    @Environment(AppModel.self) private var model
    var mission: Mission
    var onComplete: () -> Void

    var body: some View {
        if let word = model.library.word(mission.wordID) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: mission.kind.symbol)
                    .font(.title3)
                    .foregroundStyle(mission.done ? Color.secondary : Theme.sea)
                    .frame(width: 34, height: 34)
                    .background((mission.done ? Color.gray : Theme.sea).opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(mission.kind.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(mission.text(for: word, fadeAfterDays: model.settings.niqqudFadeDays))
                        .font(.subheadline)
                        .strikethrough(mission.done, color: .secondary)
                        .foregroundStyle(mission.done ? Color.secondary : Color.primary)
                    Text("\(word.meaning)\(word.transliteration.isEmpty ? "" : " · " + word.transliteration)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if mission.done {
                    Button {
                        model.mutate { $0.undoMission(mission.id) }
                    } label: {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.right)
                    }
                    .accessibilityLabel("Done. Tap to undo")
                } else {
                    Button(action: onComplete) {
                        Image(systemName: "circle").font(.title2).foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Mark done")
                }
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            .contextMenu {
                if !mission.done {
                    Button { model.mutate { $0.swapMission(mission.id, at: Date()) } } label: {
                        Label("Different word", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                Button { model.speak(word.unvocalized) } label: {
                    Label("Say it", systemImage: "speaker.wave.2")
                }
            }
        }
    }
}

/// Writing missions: type your sentence (it becomes the word's first example),
/// and copy a prompt to check it with Claude.
private struct SentenceMissionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var mission: Mission
    @State private var sentence = ""
    @State private var copied = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            if let word = model.library.word(mission.wordID) {
                Form {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(word.display(fadeAfterDays: model.settings.niqqudFadeDays)).font(Theme.hebrew(30)).hebrewText()
                            Text(word.meaning).font(.headline)
                            if let ex = word.examples.first {
                                Text(ex.hebrew).font(.subheadline).hebrewText().foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Section {
                        TextField("כִּתְבוּ כָּאן…", text: $sentence, axis: .vertical)
                            .lineLimit(2...5)
                            .font(.title3)
                            .multilineTextAlignment(.trailing)
                            .environment(\.layoutDirection, .rightToLeft)
                            .focused($focused)
                    } header: {
                        Text(mission.kind == .write ? "What did you write?" : "Your sentence")
                    } footer: {
                        Text("It becomes this word's first example, so you'll practise with your own sentence. Not sure it's right? Copy it and ask Claude.")
                    }
                    Section {
                        Button {
                            UIPasteboard.general.string = "Check my Hebrew sentence with the word \(word.unvocalized) (\(word.meaning)). Correct it if needed and explain briefly:\n\n\(sentence)"
                            copied = true
                            Haptics.tap()
                        } label: {
                            Label(copied ? "Copied. Paste it into Claude" : "Copy to check with Claude", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .disabled(sentence.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .navigationTitle(mission.kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let sched = model.scheduler
                            let text = sentence
                            model.mutate { $0.completeMission(mission.id, sentence: text, at: Date(), scheduler: sched) }
                            Haptics.right()
                            dismiss()
                        }
                        .disabled(!HebrewText.containsHebrew(sentence))
                    }
                }
                .onAppear { focused = true }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Forecast

private struct ForecastCard: View {
    var forecast: [Int]

    var body: some View {
        Card {
            SectionTitle(text: "Coming up", trailing: "next 7 days")
            let maxValue = max(forecast.max() ?? 1, 1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(forecast.enumerated()), id: \.offset) { i, n in
                    VStack(spacing: 6) {
                        Text("\(n)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 5)
                            .fill(i == 0 ? Theme.led : Theme.seaLight.opacity(0.7))
                            .frame(height: max(4, 70 * CGFloat(n) / CGFloat(maxValue)))
                        Text(i == 0 ? "Today" : Calendar.current.date(byAdding: .day, value: i, to: .now)!.shortDay)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 110, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Reviews coming up: " + forecast.enumerated().map { "\($0.offset == 0 ? "today" : "day \($0.offset)") \($0.element)" }.joined(separator: ", "))
            Text("Words come back just before you'd forget them, so most days stay light.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - The goal

/// Mastered words out of the 4,000, split into learned and already known.
struct GoalBar: View {
    var stats: MasteryStats

    var body: some View {
        let top = max(stats.top, 1)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Mastered")
                Spacer()
                Text("\(stats.done.formatted()) of \(stats.top.formatted())")
                    .font(Theme.number(15))
            }
            .font(.subheadline.weight(.semibold))
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Capsule().fill(.white.opacity(0.6))
                        .frame(width: geo.size.width * CGFloat(stats.knew) / CGFloat(top))
                    Capsule().fill(Theme.sun)
                        .frame(width: geo.size.width * CGFloat(stats.mastered) / CGFloat(top))
                    Capsule().fill(.white.opacity(0.18))
                }
            }
            .frame(height: 8)
            if stats.done > 0 {
                Text("\(stats.mastered.formatted()) learned here · \(stats.knew.formatted()) you already knew")
                    .font(.caption)
                    .opacity(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Sort the 4,000": mark the words you already know, one tap each.
private struct SortCard: View {
    @Environment(AppModel.self) private var model
    var stats: MasteryStats
    var first: Bool

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("Sort the 4,000").font(.title3.bold())
                Spacer()
                Text("\(stats.unsorted.formatted()) left").font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Mark the words you already know, one tap each: they count as mastered right away, and your lessons only teach what's new.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                Haptics.tap()
                model.showSort = true
            } label: {
                Text(stats.knew + stats.toLearn > 0 ? "Keep sorting" : "Start sorting")
            }
            .buttonStyle(PrimaryButtonStyle())
            if first {
                Text("Start here: a few minutes of sorting means your lessons skip the words you already know.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Words that are right on earlier days and only need to be used in a sentence.
private struct UseItCard: View {
    @Environment(AppModel.self) private var model
    var ids: [String]

    var body: some View {
        if !ids.isEmpty {
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text("Ready for your own sentence").font(.title3.bold())
                    Spacer()
                    Text("\(ids.count)").font(Theme.number(17)).foregroundStyle(.secondary)
                }
                Text("These words have shown 2 or more ways already. Writing a sentence of your own is the step that makes a word yours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    model.startSession(.sentences(Array(ids.prefix(10))))
                } label: {
                    Label("Write \(min(ids.count, 10)) sentences", systemImage: "text.bubble")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}
