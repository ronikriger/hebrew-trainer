import SwiftUI
import HebrewCore

/// Shown after every answer: right or not, the full word, and when it comes back.
struct FeedbackPanel: View {
    @Environment(AppModel.self) private var model
    let result: AnswerResult
    var onNext: () -> Void

    var body: some View {
        let word = result.question.word
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: result.correct ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                    .font(.title2)
                    .foregroundStyle(result.correct ? Theme.right : Theme.led)
                Text(headline)
                    .font(.headline)
                Spacer()
                Text("Back \(result.nextDue.relativeComeback())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(word.meaning).font(.title3.bold())
                    if !word.transliteration.isEmpty {
                        Text(word.transliteration).font(.subheadline.italic()).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(word.hebrew)
                    .font(Theme.hebrew(30))
                    .hebrewText()
                SpeakButton(text: word.unvocalized)
            }

            if let now = model.library.word(word.id), now.masteryState == .learning {
                MasteryLine(word: now)
            }

            if result.slip, case .text(let typed)? = result.typedAnswer {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("You wrote")
                    Text(typed).font(Theme.hebrew(18, weight: .semibold))
                    Text("· it's")
                    Text(word.unvocalized).font(Theme.hebrew(18, weight: .semibold)).foregroundStyle(Theme.right)
                }
                .font(.footnote)
                .accessibilityElement(children: .combine)
            } else if result.spellingVariant {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Right. Here it's spelled")
                    Text(word.unvocalized).font(Theme.hebrew(17, weight: .semibold))
                    Text("; both spellings are used.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }

            if let id = result.mixedUpWith, let other = model.library.word(id) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Mixed up with")
                    Text(other.unvocalized).font(Theme.hebrew(17, weight: .semibold))
                    Text("“\(other.meaning)”. It will come up next to this word.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }

            if !result.correct {
                if !word.memoryHook.isEmpty {
                    HookView(text: word.memoryHook)
                } else if word.card.lapses >= 2 || (word.card.phase != .review && word.card.reps >= 4) {
                    HookPrompt(word: word)
                }
            }

            if !result.correct, let ex = word.examples.first {
                Text(ex.hebrew)
                    .font(Theme.hebrew(17, weight: .regular))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .hebrewText()
                Text(ex.english).font(.footnote).foregroundStyle(.secondary)
            }

            Button(action: onNext) {
                Text(result.correct ? "Next" : "Got it")
            }
            .buttonStyle(PrimaryButtonStyle(tint: result.correct ? Theme.sea : Theme.seaDeep))
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(20)
        .background {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill((result.correct ? Theme.rightSoft : Theme.wrongSoft).opacity(0.55))
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
    }

    private var headline: String {
        if result.becameMastered { return "Mastered! Three ways, a week apart, and your own sentence 🎉" }
        if result.slip { return "Almost! One letter off. It counts as shaky, and comes back soon" }
        if result.slipped != nil { return "Slipped. Get it right on another day to master it again" }
        if !result.correct {
            if result.wasNew { return "Not yet. That's normal for a new word" }
            if let s = result.wiped { return "Not quite. \(s.wiped)" }
            return "Not quite. It comes back soon"
        }
        if result.question.kind == .sentence { return "Saved. Used in your own sentence" }
        if let s = result.gained {
            let n = model.library.word(result.question.word.id)?.mastery.checkCount ?? 0
            return "Right! \(s.gained): \(n) of 3 ways"
        }
        if result.becameKnown { return "You know this word now 🎉" }
        switch result.grade {
        case .hard: return "Right, but slow. A little extra practice"
        case .easy: return "Fast and right!"
        default: return "Right!"
        }
    }
}

/// End of a round: how it went, what's been learned, and the way to keep going.
struct SessionSummaryView: View {
    @Environment(AppModel.self) private var model
    let runner: SessionRunner
    var canContinue: Bool
    var onMore: () -> Void
    var onMissed: ([String]) -> Void
    var onDone: () -> Void

    var body: some View {
        let results = runner.results
        let stats = model.stats
        let missed = runner.missedWordIDs
        let mastered = results.filter(\.becameMastered).count
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Text(results.isEmpty ? "See you soon" : title(results))
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    if !results.isEmpty {
                        Text("\(runner.correctCount) of \(results.count) right")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 20)

                HStack(spacing: 12) {
                    SummaryTile(value: "\(stats.streak)", label: "day streak", symbol: "flame.fill", tint: Theme.led)
                    SummaryTile(value: "\(runner.newWordsLearned)", label: "new words", symbol: "sparkle", tint: Theme.sun)
                    SummaryTile(value: "\(mastered)", label: "mastered", symbol: "checkmark.seal.fill", tint: Theme.sea)
                }

                if !results.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(lastResultPerWord(results), id: \.question.word.id) { r in
                            HStack(spacing: 12) {
                                Image(systemName: r.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(r.correct ? Theme.right : Theme.led)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.question.word.meaning).font(.subheadline.weight(.medium))
                                    Text("Back \(r.nextDue.relativeComeback())").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(r.question.word.hebrew).font(Theme.hebrew(20, weight: .semibold)).hebrewText()
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 14)
                            Divider().padding(.leading, 44)
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                }

                if let tomorrow = stats.forecast.dropFirst().first {
                    Text("Tomorrow: about \(tomorrow) words to review.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    if canContinue {
                        Button(action: onMore) {
                            Label("Another \(model.settings.sessionSeconds) seconds", systemImage: "goforward.30")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.led))
                    }
                    if !missed.isEmpty {
                        Button {
                            onMissed(missed)
                        } label: {
                            Label("Practise the \(missed.count) missed \(missed.count == 1 ? "word" : "words") again", systemImage: "arrow.counterclockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    Button("Done", action: onDone)
                        .font(.headline)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    private func title(_ results: [AnswerResult]) -> String {
        let rate = Double(runner.correctCount) / Double(max(results.count, 1))
        switch rate {
        case 0.9...: return "מְעוּלֶּה! Excellent"
        case 0.7..<0.9: return "יָפֶה מְאוֹד! Very good"
        case 0.4..<0.7: return "Good work"
        default: return "Tough round. They'll come back"
        }
    }

    private func lastResultPerWord(_ results: [AnswerResult]) -> [AnswerResult] {
        var seen = Set<String>()
        var out: [AnswerResult] = []
        for r in results.reversed() where !seen.contains(r.question.word.id) {
            seen.insert(r.question.word.id)
            out.append(r)
        }
        return out.reversed()
    }
}

private struct SummaryTile: View {
    var value: String
    var label: String
    var symbol: String
    var tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(value).font(Theme.number(24))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
