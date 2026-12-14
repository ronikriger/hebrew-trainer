import SwiftUI
import HebrewCore

/// One quiz round: about 30 seconds of mixed questions, then a summary.
///
/// The timer is soft. When it runs out you finish the question you're on, then see the summary,
/// where "Another 30 seconds" keeps you going.
struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let request: SessionRequest

    enum Phase: Equatable {
        case loading, asking, feedback, summary, empty
    }

    @State private var runner: SessionRunner? = nil
    @State private var question: Question? = nil
    @State private var phase: Phase = .loading
    @State private var result: AnswerResult? = nil
    @State private var askedAt = Date()
    @State private var deadline = Date().addingTimeInterval(30)
    @State private var timeUp = false
    @State private var rng = SplitMix64(seed: UInt64(Date().timeIntervalSince1970 * 1000))
    @State private var rounds = 1
    @State private var autoAdvance: Task<Void, Never>?

    private var timed: Bool {
        if case .words(let ids) = request.mode { return ids.count > 3 }
        if case .all = request.mode { return false }
        if case .sentences = request.mode { return false }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                switch phase {
                case .loading:
                    ProgressView()
                case .empty:
                    EmptySessionView(mode: request.mode) { dismiss() }
                case .asking, .feedback:
                    if let q = question {
                        QuestionContainer(
                            question: q,
                            result: phase == .feedback ? result : nil,
                            onAnswer: { answer, hinted in submit(answer, hinted: hinted) },
                            onMeetDone: { advance() },
                            onAlreadyKnown: { alreadyKnown() },
                            onNext: { advance() },
                            onSkip: { skipSentence() }
                        )
                        .id(q.id)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                removal: .move(edge: .leading).combined(with: .opacity)))
                    }
                case .summary:
                    if let runner {
                        SessionSummaryView(
                            runner: runner,
                            canContinue: timed,
                            onMore: { keepGoing() },
                            onMissed: { ids in
                                model.activeSession = SessionRequest(mode: .words(ids), title: "Missed words")
                            },
                            onDone: { dismiss() }
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.snappy(duration: 0.3), value: question?.id)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .onAppear(perform: start)
        .onDisappear {
            autoAdvance?.cancel()
            model.speech.stop()
        }
    }

    // MARK: top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                if phase == .summary || phase == .empty || (runner?.results.isEmpty ?? true) {
                    dismiss()
                } else {
                    finish()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .padding(10)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(phase == .summary ? "Close" : "End session")

            if timed, phase == .asking || phase == .feedback {
                TimerBar(deadline: deadline, total: Double(model.settings.sessionSeconds), timeUp: $timeUp)
            } else {
                Text(request.title)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }

            if let runner, phase != .summary {
                Text("\(runner.correctCount)")
                    .font(Theme.number(17))
                    .foregroundStyle(Theme.right)
                    .frame(minWidth: 28)
                    .accessibilityLabel("\(runner.correctCount) right")
            } else {
                Color.clear.frame(width: 28, height: 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: flow

    private func start() {
        guard runner == nil else { return }
        let r = SessionRunner(library: model.library, mode: request.mode, at: Date(), scheduler: model.scheduler)
        runner = r
        deadline = Date().addingTimeInterval(Double(model.settings.sessionSeconds))
        if r.isEmpty {
            phase = .empty
        } else {
            nextQuestion()
        }
    }

    private func nextQuestion() {
        guard var r = runner else { return }
        if timeUp && timed {
            runner = r
            finish()
            return
        }
        let q = r.next(library: model.library, engine: model.engine, using: &rng)
        runner = r
        guard let q else {
            finish()
            return
        }
        question = q
        result = nil
        askedAt = Date()
        phase = .asking
        if q.kind == .meet || q.kind == .listen {
            model.speak(q.word.unvocalized)
        }
    }

    private func submit(_ answer: Answer, hinted: Bool) {
        guard phase == .asking, var r = runner else { return }
        let seconds = Date().timeIntervalSince(askedAt)
        let engine = model.engine
        let scheduler = model.scheduler
        let res: AnswerResult? = model.mutate { lib in
            r.answer(answer, seconds: seconds, hinted: hinted, library: &lib, engine: engine, scheduler: scheduler, at: Date())
        }
        runner = r
        guard let res else { return }
        result = res
        withAnimation(.snappy) { phase = .feedback }
        if res.correct {
            Haptics.right()
            // Right answers move on by themselves; wrong ones wait so you can read the answer.
            autoAdvance?.cancel()
            autoAdvance = Task {
                try? await Task.sleep(for: .seconds(res.becameMastered ? 2.2 : res.becameKnown ? 1.8 : 1.1))
                if !Task.isCancelled, phase == .feedback, result?.question.id == res.question.id { advance() }
            }
        } else {
            Haptics.wrong()
            model.speak(res.question.word.unvocalized)
        }
    }

    private func advance() {
        autoAdvance?.cancel()
        withAnimation(.snappy) { nextQuestion() }
    }

    private func alreadyKnown() {
        guard var r = runner else { return }
        let scheduler = model.scheduler
        model.mutate { lib in r.markCurrentAsKnown(library: &lib, scheduler: scheduler, at: Date()) }
        runner = r
        model.flash("Mastered: you already knew it. It comes back in a few months to check.")
        advance()
    }

    private func skipSentence() {
        guard var r = runner else { return }
        model.mutate { lib in r.skipSentence(library: &lib, at: Date()) }
        runner = r
        advance()
    }

    private func finish() {
        autoAdvance?.cancel()
        model.speech.stop()
        withAnimation(.snappy) { phase = .summary }
        if let r = runner, !r.results.isEmpty { Haptics.right() }
    }

    private func keepGoing() {
        guard var r = runner else { return }
        r.topUp(library: model.library, at: Date(), scheduler: model.scheduler)
        runner = r
        rounds += 1
        timeUp = false
        deadline = Date().addingTimeInterval(Double(model.settings.sessionSeconds))
        if r.isEmpty {
            phase = .empty
        } else {
            nextQuestion()
        }
    }
}

// MARK: - Timer bar

private struct TimerBar: View {
    var deadline: Date
    var total: Double
    @Binding var timeUp: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1)) { context in
            let left = max(0, deadline.timeIntervalSince(context.date))
            let fraction = total > 0 ? left / total : 0
            HStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule()
                            .fill(left < 6 ? Theme.led : Theme.sea)
                            .frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 8)
                Text(left > 0 ? "\(Int(left.rounded(.up)))" : "Last one")
                    .font(Theme.number(14))
                    .foregroundStyle(left < 6 ? Theme.led : .secondary)
                    .frame(minWidth: 26, alignment: .trailing)
                    .fixedSize()
            }
            .onChange(of: left == 0) { _, isZero in
                if isZero && !timeUp { timeUp = true }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timer")
    }
}

// MARK: - Empty state

private struct EmptySessionView: View {
    @Environment(AppModel.self) private var model
    var mode: SessionMode
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(Theme.right)
            Text(title).font(.title2.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if model.library.words.contains(where: { $0.card.phase != .new }), mode != .extra {
                Button("Extra practice: weakest words") {
                    model.activeSession = SessionRequest(mode: .extra, title: "Extra practice")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Button("Add words") {
                onClose()
                model.addWordsPrefill = ""
                model.selectedTab = .words
                model.showAddWords = true
            }
            .buttonStyle(.bordered)
            Button("Close", action: onClose)
                .padding(.top, 4)
        }
        .padding(32)
    }

    private var title: String {
        if case .situation = mode { return "No words for this place yet" }
        return "All caught up"
    }

    private var message: String {
        switch mode {
        case .situation:
            return "Turn on a matching pack in Settings, or add your own words with a tag for it."
        default:
            if let next = model.stats.nextDue { return "Your next word comes back \(next.relativeComeback()). Reviewing early won't help much; extra practice on weak words will." }
            return "Add words from your Claude practice or turn on a starter pack."
        }
    }
}
