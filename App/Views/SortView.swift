import SwiftUI
import HebrewCore

/// Sort the 4,000: one tap per word. "I know it" counts as mastered right away (and comes back
/// in a few months for a check); "Don't know" puts it in your lessons, in order of frequency.
/// Some words you mark as known get a quick check first, so the count stays honest: harder words
/// more often, and every word more often if your checks go wrong (see SpotCheck in HebrewCore).
struct SortView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private struct Step {
        var snapshot: WordSnapshot
        var spot: Bool?
    }

    private struct Last {
        var wordID: String
        var known: Bool
        var message: String
    }

    @State private var queue: [String] = []
    @State private var position = 0
    @State private var check: Question? = nil
    @State private var history: [Step] = []
    @State private var last: Last? = nil
    @State private var spotChecks = 0
    @State private var spotRight = 0
    /// Quick checks from earlier sessions: how many, and how many were missed.
    @State private var past = (checks: 0, misses: 0)
    @State private var drag: CGFloat = 0
    @State private var rng = SplitMix64(seed: UInt64(Date().timeIntervalSince1970 * 1000))

    private var current: Word? {
        guard position < queue.count else { return nil }
        return model.library.word(queue[position])
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let word = current {
                VStack(spacing: 16) {
                    Spacer(minLength: 8)
                    Text(check == nil ? "Do you know this word?" : "Quick check: what does it mean?")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text("#\(word.rank ?? 0) of the 4,000 most common")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    wordCard(word)
                    if let last { lastRow(last) }
                    countsLine
                    if history.isEmpty {
                        Text("Words you know count as mastered and skip the lessons. Swipe right for “I know it”, left for “Don't know”. It saves as you go.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                    Spacer(minLength: 8)
                    buttons(word)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            } else {
                done
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            if queue.isEmpty {
                queue = model.library.sortQueue()
                past = model.library.spotCheckRecord()
            }
        }
    }

    // MARK: pieces

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .padding(10)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            Spacer()
            Text("Sort the 4,000").font(.headline)
            Spacer()
            Text("\(model.mastery.knew.formatted())")
                .font(Theme.number(17))
                .foregroundStyle(Theme.right)
                .frame(minWidth: 40, alignment: .trailing)
                .accessibilityLabel("\(model.mastery.knew) known")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func wordCard(_ word: Word) -> some View {
        VStack(spacing: 10) {
            Text(word.hebrew)
                .font(Theme.hebrew(58))
                .minimumScaleFactor(0.4)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .hebrewText()
            SpeakButton(text: word.unvocalized)
        }
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(alignment: .topLeading) { swipeHint }
        .offset(x: drag)
        .rotationEffect(.degrees(Double(drag) / 25))
        .gesture(check == nil ? swipe(word) : nil)
        .animation(.snappy(duration: 0.2), value: drag)
    }

    @ViewBuilder
    private var swipeHint: some View {
        if abs(drag) > 30 {
            Text(drag > 0 ? "I know it" : "Don't know")
                .font(.headline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background((drag > 0 ? Theme.right : Theme.led).opacity(0.9), in: Capsule())
                .foregroundStyle(.white)
                .padding(12)
        }
    }

    private func swipe(_ word: Word) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { drag = $0.translation.width }
            .onEnded { v in
                let x = v.translation.width
                drag = 0
                if x > 90 { know(word) } else if x < -90 { dontKnow(word) }
            }
    }

    private func lastRow(_ l: Last) -> some View {
        HStack(spacing: 10) {
            Image(systemName: l.known ? "checkmark.circle.fill" : "book.fill")
                .foregroundStyle(l.known ? Theme.right : Theme.sun)
            VStack(alignment: .leading, spacing: 1) {
                if let w = model.library.word(l.wordID) {
                    HStack(spacing: 6) {
                        Text(w.unvocalized).font(Theme.hebrew(17, weight: .semibold))
                        Text(w.meaning).font(.subheadline).lineLimit(1)
                    }
                }
                Text(l.message).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Undo", action: undo).font(.subheadline.weight(.semibold))
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var countsLine: some View {
        let g = model.mastery
        var text = "\(g.knew.formatted()) known · \(g.unsorted.formatted()) left to sort"
        if spotChecks > 0 { text += " · quick checks: \(spotRight) of \(spotChecks) right" }
        return Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func buttons(_ word: Word) -> some View {
        if let q = check {
            VStack(spacing: 10) {
                ForEach(Array(q.options.enumerated()), id: \.element.id) { i, option in
                    OptionButton(option: option, number: i + 1, state: .idle) { checked(word, picked: option.id) }
                }
            }
        } else {
            HStack(spacing: 12) {
                Button("Don't know") { dontKnow(word) }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.seaDeep))
                Button {
                    know(word)
                } label: {
                    Label("I know it", systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private var done: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 54)).foregroundStyle(Theme.sea)
            Text("All sorted").font(.largeTitle.bold())
            Text("\(model.mastery.knew.formatted()) words you knew count as mastered. \((model.mastery.top - model.mastery.done).formatted()) are left to learn, in order, \(model.settings.newWordsPerDay) a day.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
                .padding(20)
        }
    }

    // MARK: actions

    private func know(_ word: Word) {
        // Harder words, and every word after missed checks, are more likely to get a quick check first.
        let chance = SpotCheck.chance(difficulty: SpotCheck.difficulty(of: word),
                                      checks: past.checks + spotChecks,
                                      misses: past.misses + spotChecks - spotRight)
        if Double.random(in: 0..<1, using: &rng) < chance {
            let q = model.engine.makeQuestion(for: word, kind: .recognize, pool: model.library.words, using: &rng)
            if q.options.count == 4 {
                Haptics.select()
                withAnimation(.snappy) { check = q }
                return
            }
        }
        record(word, known: true, spot: nil, message: "Known: it skips the lessons.")
    }

    private func dontKnow(_ word: Word) {
        record(word, known: false, spot: nil, message: "Goes into your lessons, in order.")
    }

    private func checked(_ word: Word, picked: String) {
        let right = picked == word.id
        spotChecks += 1
        if right { spotRight += 1 }
        record(word, known: right, spot: right, mixedUpWith: right ? nil : picked,
               message: right ? "Quick check right. Known." : "Not quite: it's “\(word.meaning)”. It goes into your lessons.")
    }

    private func record(_ word: Word, known: Bool, spot: Bool?, mixedUpWith: String? = nil, message: String) {
        guard let snap = model.library.snapshot(word.id) else { return }
        model.mutate { lib in
            if let spot { lib.recordSpotCheck(word.id, right: spot) }
            if let other = mixedUpWith { lib.noteConfusion(word.id, with: other) }
            if known { lib.markKnew(word.id) } else { lib.markToLearn(word.id) }
        }
        known ? Haptics.right() : Haptics.tap()
        history.append(Step(snapshot: snap, spot: spot))
        if history.count > 50 { history.removeFirst() }
        withAnimation(.snappy) {
            check = nil
            last = Last(wordID: word.id, known: known, message: message)
            advance()
        }
    }

    private func advance() {
        position += 1
        // Skip words that changed elsewhere (sorted from another screen, or started in a lesson).
        while position < queue.count, let w = model.library.word(queue[position]),
              w.card.phase != .new || w.mastery.sortedUnknown || w.mastery.knew || w.suspended {
            position += 1
        }
    }

    private func undo() {
        guard let step = history.popLast() else { return }
        model.mutate { $0.restore(step.snapshot) }
        if let spot = step.spot {
            spotChecks -= 1
            if spot { spotRight -= 1 }
        }
        withAnimation(.snappy) {
            check = nil
            last = nil
            if let i = queue.firstIndex(of: step.snapshot.id) { position = i } else { queue.insert(step.snapshot.id, at: position) }
        }
    }
}
