import SwiftUI
import HebrewCore

/// Lays out one question: its title, the question itself, and the feedback panel once answered.
struct QuestionContainer: View {
    let question: Question
    let result: AnswerResult?
    var onAnswer: (Answer, Bool) -> Void
    var onMeetDone: () -> Void
    var onAlreadyKnown: () -> Void
    var onNext: () -> Void
    var onSkip: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    Text(question.kind.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .padding(.top, 8)
                    content
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)

            if let result {
                FeedbackPanel(result: result, onNext: onNext)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let answered = result != nil
        switch question.kind {
        case .meet:
            MeetCard(word: question.word, onDone: onMeetDone, onAlreadyKnown: onAlreadyKnown)
        case .recognize, .listen, .pickHebrew, .context, .read:
            ChoiceQuestionView(question: question, answered: answered) { onAnswer($0, false) }
        case .trueFalse:
            TrueFalseView(question: question, answered: answered) { onAnswer($0, false) }
        case .build:
            BuildWordView(question: question, answered: answered, onAnswer: onAnswer)
        case .type:
            TypeWordView(question: question, answered: answered, onAnswer: onAnswer)
        case .speak:
            SpeakQuestionView(question: question, answered: answered, onAnswer: onAnswer)
        case .sentence:
            SentenceQuestionView(question: question, answered: answered, onAnswer: onAnswer, onSkip: onSkip)
        }
    }
}

// MARK: - Meet

/// First exposure. Everything about the word at once, with niqqud and sound.
struct MeetCard: View {
    @Environment(AppModel.self) private var model
    var word: Word
    var onDone: () -> Void
    var onAlreadyKnown: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 14) {
                Pill(text: word.isOwn ? "From your practice" : (word.pack.flatMap { StarterPacks.pack($0)?.title } ?? "New"), symbol: "sparkle", tint: Theme.sun)
                HebrewWordView(word: word, size: 56, forceNiqqud: true)
                Text(word.meaning)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if !word.notes.isEmpty {
                    Text(word.notes)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))

            if !word.memoryHook.isEmpty {
                HookView(text: word.memoryHook)
            }

            if let ex = word.examples.first {
                ExampleView(example: ex)
            }

            Text("You'll be asked this word in a moment, then again over the next days, each time a little later.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Got it", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.return, modifiers: [])
            Button("I already know this word", action: onAlreadyKnown)
                .font(.subheadline)
        }
    }
}

struct ExampleView: View {
    var example: Example
    var highlight: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(alignment: .top) {
                SpeakButton(text: HebrewText.stripNiqqud(example.hebrew), size: .body)
                Spacer(minLength: 0)
                Text(example.hebrew)
                    .font(Theme.hebrew(20, weight: .medium))
                    .multilineTextAlignment(.trailing)
                    .hebrewText()
            }
            Text(example.english)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}

// MARK: - Multiple choice (recognize, listen, pick Hebrew, context)

struct ChoiceQuestionView: View {
    @Environment(AppModel.self) private var model
    let question: Question
    let answered: Bool
    var onAnswer: (Answer) -> Void
    @State private var chosen: String? = nil

    var body: some View {
        VStack(spacing: 22) {
            prompt
                .frame(minHeight: 150)
            VStack(spacing: 10) {
                ForEach(Array(question.options.enumerated()), id: \.element.id) { i, option in
                    OptionButton(
                        option: option,
                        number: i + 1,
                        state: state(for: option)
                    ) {
                        guard !answered, chosen == nil else { return }
                        chosen = option.id
                        onAnswer(.option(option.id))
                    }
                    .disabled(answered)
                }
            }
        }
    }

    private func state(for option: Option) -> OptionButton.Look {
        guard answered else { return .idle }
        if option.id == question.word.id { return .right }
        if option.id == chosen { return .wrong }
        return .dimmed
    }

    @ViewBuilder
    private var prompt: some View {
        switch question.kind {
        case .listen:
            VStack(spacing: 14) {
                Button {
                    model.speak(question.word.unvocalized)
                } label: {
                    Image(systemName: "speaker.wave.3.fill")
                        .font(.system(size: 40))
                        .frame(width: 110, height: 110)
                        .background(Theme.sea.opacity(0.12), in: Circle())
                        .foregroundStyle(Theme.sea)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play the word again")
                if answered {
                    HebrewWordView(word: question.word, size: 34, speaks: false)
                } else {
                    Text("Tap to hear it again").font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .pickHebrew:
            VStack(spacing: 8) {
                Text(question.word.meaning)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                if answered, !question.word.transliteration.isEmpty {
                    Text(question.word.transliteration).font(.callout.italic()).foregroundStyle(.secondary)
                }
            }
        case .read:
            if let cloze = question.cloze {
                VStack(spacing: 12) {
                    (Text(cloze.before) + Text(cloze.answer).bold().underline(true, color: Theme.sun) + Text(cloze.after))
                        .font(Theme.hebrew(26, weight: .regular))
                        .multilineTextAlignment(.center)
                        .hebrewText()
                        .accessibilityLabel("\(cloze.full). The marked word: \(cloze.answer)")
                    if answered {
                        if !cloze.translation.isEmpty {
                            Text(cloze.translation)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        SpeakButton(text: cloze.full)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            }
        case .context:
            if let cloze = question.cloze {
                VStack(spacing: 12) {
                    Text(answered ? cloze.full : cloze.masked("_____"))
                        .font(Theme.hebrew(26, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .hebrewText()
                    if !cloze.translation.isEmpty {
                        Text(cloze.translation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    if cloze.isOtherForm, !answered {
                        Text("The word may be in another form here. Pick its base form.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            }
        default:
            Text(question.promptHebrew)
                .font(Theme.hebrew(54))
                .minimumScaleFactor(0.5)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .hebrewText()
                .overlay(alignment: .bottom) {
                    SpeakButton(text: question.word.unvocalized)
                        .offset(y: 44)
                }
                .padding(.bottom, 30)
        }
    }
}

struct OptionButton: View {
    enum Look { case idle, right, wrong, dimmed }

    var option: Option
    var number: Int
    var state: Look
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text("\(number)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color.secondary.opacity(0.12), in: Circle())
                Group {
                    if option.isHebrew {
                        Text(option.text)
                            .font(Theme.hebrew(26, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .hebrewText()
                    } else {
                        Text(option.text)
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .multilineTextAlignment(option.isHebrew ? .center : .leading)
                symbol
            }
            .padding(.horizontal, 16)
            .padding(.vertical, option.isHebrew ? 12 : 16)
            .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(border, lineWidth: 2))
            .opacity(state == .dimmed ? 0.45 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .accessibilityLabel(option.text)
        .accessibilityValue(state == .right ? "Correct answer" : state == .wrong ? "Your answer, wrong" : "")
    }

    @ViewBuilder private var symbol: some View {
        switch state {
        case .right: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.right)
        case .wrong: Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.led)
        default: Color.clear.frame(width: 20, height: 20)
        }
    }

    private var background: Color {
        switch state {
        case .right: return Theme.rightSoft
        case .wrong: return Theme.wrongSoft
        default: return Color(uiColor: .secondarySystemGroupedBackground)
        }
    }

    private var border: Color {
        switch state {
        case .right: return Theme.right
        case .wrong: return Theme.led
        default: return .clear
        }
    }
}

// MARK: - True or false

struct TrueFalseView: View {
    let question: Question
    let answered: Bool
    var onAnswer: (Answer) -> Void
    @State private var chosen: Bool? = nil

    var body: some View {
        VStack(spacing: 26) {
            VStack(spacing: 14) {
                Text(question.promptHebrew)
                    .font(Theme.hebrew(52))
                    .minimumScaleFactor(0.5)
                    .hebrewText()
                Image(systemName: "equal")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(question.statement?.text ?? "")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
            }
            .frame(minHeight: 220)

            HStack(spacing: 14) {
                choice(false, title: "No", symbol: "xmark", key: "n")
                choice(true, title: "Yes", symbol: "checkmark", key: "y")
            }
        }
    }

    private func choice(_ value: Bool, title: String, symbol: String, key: Character) -> some View {
        let isTruth = question.statement?.isTrue == value
        let picked = chosen == value
        return Button {
            guard !answered, chosen == nil else { return }
            chosen = value
            onAnswer(.truth(value))
        } label: {
            Label(title, systemImage: symbol)
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(
                    answered ? (isTruth ? Theme.rightSoft : (picked ? Theme.wrongSoft : Color(uiColor: .secondarySystemGroupedBackground)))
                             : Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 18)
                )
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(answered && isTruth ? Theme.right : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(answered)
        .keyboardShortcut(KeyEquivalent(key), modifiers: [])
    }
}

// MARK: - Build the word from letter tiles

struct BuildWordView: View {
    let question: Question
    let answered: Bool
    var onAnswer: (Answer, Bool) -> Void
    @State private var placed: [Tile] = []
    @State private var hinted = false

    private var target: [String] { question.targetLetters }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text(question.word.meaning)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                if hinted || answered, !question.word.transliteration.isEmpty {
                    Text(question.word.transliteration).font(.callout.italic()).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 110)

            // Slots, right to left.
            HStack(spacing: 6) {
                ForEach(0..<target.count, id: \.self) { i in
                    let tile = i < placed.count ? placed[i] : nil
                    Button {
                        guard !answered, let tile else { return }
                        Haptics.select()
                        placed.removeAll { $0.id == tile.id }
                    } label: {
                        Text(tile?.letter ?? " ")
                            .font(Theme.hebrew(28))
                            .frame(width: slotWidth, height: 52)
                            .background(slotColor(i), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(i == placed.count && !answered ? Theme.sea : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your word: \(placed.map(\.letter).joined())")

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(question.tiles) { tile in
                    let used = placed.contains { $0.id == tile.id }
                    Button {
                        guard !answered, !used, placed.count < target.count else { return }
                        Haptics.select()
                        placed.append(tile)
                        checkIfComplete()
                    } label: {
                        Text(tile.letter)
                            .font(Theme.hebrew(28))
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            .opacity(used ? 0.2 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(used || answered)
                }
            }
            .environment(\.layoutDirection, .rightToLeft)

            if !answered {
                HStack {
                    Button {
                        hint()
                    } label: {
                        Label("Next letter", systemImage: "lightbulb")
                    }
                    Spacer()
                    Button("I don't know") { onAnswer(.tiles([]), true) }
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
    }

    private var slotWidth: CGFloat { target.count > 7 ? 34 : 42 }

    private func slotColor(_ i: Int) -> Color {
        guard answered, i < placed.count else { return Color(uiColor: .secondarySystemGroupedBackground) }
        let ok = HebrewText.normalizeFinals(placed[i].letter) == HebrewText.normalizeFinals(target[i])
        return ok ? Theme.rightSoft : Theme.wrongSoft
    }

    private func hint() {
        hinted = true
        Haptics.tap()
        // Remove anything wrong, then place the next correct letter.
        var keep: [Tile] = []
        for (i, t) in placed.enumerated() where i < target.count {
            if keep.count == i, t.letter == target[i] { keep.append(t) } else { break }
        }
        placed = keep
        guard placed.count < target.count else { return }
        let needed = target[placed.count]
        if let tile = question.tiles.first(where: { $0.letter == needed && !placed.contains($0) }) {
            placed.append(tile)
        }
        checkIfComplete()
    }

    private func checkIfComplete() {
        guard placed.count == target.count else { return }
        let letters = placed.map(\.letter)
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            onAnswer(.tiles(letters), hinted)
        }
    }
}

// MARK: - Type it (with an on-screen Hebrew keyboard, so no keyboard setup is needed)

struct TypeWordView: View {
    let question: Question
    let answered: Bool
    var onAnswer: (Answer, Bool) -> Void
    @State private var typed = ""
    @State private var hinted = false

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(question.word.meaning)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                if hinted || answered, !question.word.transliteration.isEmpty {
                    Text(question.word.transliteration).font(.callout.italic()).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 100)

            Text(typed.isEmpty ? "הַקְלִידוּ" : typed)
                .font(Theme.hebrew(34))
                .foregroundStyle(typed.isEmpty ? Color.secondary.opacity(0.5) : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .overlay(alignment: .trailing) {
                    if !typed.isEmpty, !answered {
                        Button {
                            typed = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .padding(.trailing, 12)
                        .accessibilityLabel("Clear")
                    }
                }
                .hebrewText()
                .accessibilityLabel(typed.isEmpty ? "Nothing typed yet" : typed)

            if !answered {
                HebrewKeyboard(text: $typed, onSubmit: submit)

                HStack {
                    Button {
                        hinted = true
                        if let first = question.targetLetters.first, !typed.hasPrefix(first) { typed = first }
                    } label: {
                        Label("First letter", systemImage: "lightbulb")
                    }
                    Spacer()
                    Button("I don't know") { onAnswer(.text(""), true) }
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
    }

    private func submit() {
        guard !typed.isEmpty else { return }
        onAnswer(.text(typed), hinted)
    }
}

/// The standard Israeli keyboard layout, drawn in the app.
struct HebrewKeyboard: View {
    @Binding var text: String
    var onSubmit: () -> Void

    private let rows: [[String]] = [
        ["ק", "ר", "א", "ט", "ו", "ן", "ם", "פ"],
        ["ש", "ד", "ג", "כ", "ע", "י", "ח", "ל", "ך", "ף"],
        ["ז", "ס", "ב", "ה", "נ", "מ", "צ", "ת", "ץ"]
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            UIDevice.current.playInputClick()
                            Haptics.select()
                            text.append(key)
                        } label: {
                            Text(key)
                                .font(.system(size: 22, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                                .shadow(color: .black.opacity(0.12), radius: 0, y: 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 6) {
                Button {
                    if !text.isEmpty { text.removeLast() }
                } label: {
                    Image(systemName: "delete.left")
                        .frame(width: 64, height: 46)
                        .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Delete")
                Button {
                    text.append(" ")
                } label: {
                    Text("רווח")
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityLabel("Space")
                Button(action: onSubmit) {
                    Text("Check")
                        .font(.headline)
                        .frame(width: 92, height: 46)
                        .background(Theme.sea, in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }
                .keyboardShortcut(.return, modifiers: [])
            }
            .buttonStyle(.plain)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Use it in a sentence

/// Write your own sentence with the word, compare it with an example, and say whether it's right.
/// "Not sure" asks again another day; "Check with Claude" copies it for a quick correction.
struct SentenceQuestionView: View {
    let question: Question
    let answered: Bool
    var onAnswer: (Answer, Bool) -> Void
    var onSkip: () -> Void
    @State private var text = ""
    @State private var written = false
    @State private var copied = false
    @FocusState private var focused: Bool

    var body: some View {
        let word = question.word
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                HebrewWordView(word: word, size: 44, forceNiqqud: true)
                Text(word.meaning).font(.title3.bold()).multilineTextAlignment(.center)
            }
            .padding(.vertical, 10)

            if !written {
                Text("Write a short sentence of your own with this word. Any form of it is fine.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                TextField("כִּתְבוּ מִשְׁפָּט קָצָר…", text: $text, axis: .vertical)
                    .font(Theme.hebrew(22))
                    .lineLimit(2...5)
                    .multilineTextAlignment(.trailing)
                    .environment(\.layoutDirection, .rightToLeft)
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    .focused($focused)
                    .submitLabel(.done)
                    .accessibilityLabel("Your sentence")
                Button("Check my sentence") { written = true; focused = false }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!isSentence)
                Button("Skip for now", action: onSkip)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .trailing, spacing: 6) {
                    Text("Your sentence").font(.caption).foregroundStyle(.secondary)
                    Text(text).font(Theme.hebrew(22, weight: .medium)).multilineTextAlignment(.trailing).hebrewText()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(16)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                if let ex = word.examples.first(where: { HebrewText.stripNiqqud($0.hebrew) != HebrewText.stripNiqqud(text) }) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("An example to compare").font(.caption).foregroundStyle(.secondary)
                        ExampleView(example: ex)
                    }
                }

                if !answered {
                    Text("Is your sentence right?").font(.headline)
                    HStack(spacing: 12) {
                        Button("Not sure", action: onSkip)
                            .buttonStyle(SecondaryButtonStyle())
                        Button {
                            onAnswer(.sentence(text, true), false)
                        } label: {
                            Label("Yes", systemImage: "checkmark")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                    Button(copied ? "Copied. Paste it to Claude" : "Copy it to check with Claude first") {
                        UIPasteboard.general.string = "Check my Hebrew sentence with the word \(word.unvocalized) (\(word.meaning)). Correct it if needed and explain briefly:\n\n\(text)"
                        copied = true
                    }
                    .font(.subheadline)
                    Button("Edit") { written = false }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { focused = true }
    }

    /// At least two words, with Hebrew in it.
    private var isSentence: Bool {
        HebrewText.containsHebrew(text) && text.split(whereSeparator: { $0.isWhitespace }).count >= 2
    }
}
