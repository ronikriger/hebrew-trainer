import SwiftUI
import Speech
import AVFoundation
import HebrewCore

/// Listens for Hebrew with Apple's speech recognition and reports what it hears.
///
/// Everything here is optional: if the person says no to the microphone or speech recognition,
/// or Hebrew recognition isn't available, the question falls back to "say it, then check yourself".
@MainActor
@Observable
final class SpeechListener {
    enum Status: Equatable {
        case idle
        case listening
        case unavailable(String)
    }

    private(set) var status: Status = .idle
    /// The best guess so far.
    private(set) var heard = ""
    /// Every guess for the latest result, best first.
    private(set) var alternatives: [String] = []

    @ObservationIgnored private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "he-IL"))
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    var canTry: Bool {
        if case .unavailable = status { return false }
        return recognizer != nil
    }

    func start() async {
        guard status != .listening else { return }
        let speechAllowed = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speechAllowed else {
            status = .unavailable("Speech recognition is off for this app. Say it anyway and check yourself, or turn it on in Settings.")
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            status = .unavailable("The microphone is off for this app. Say it anyway and check yourself.")
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            status = .unavailable("Hebrew speech recognition isn't available right now. Check yourself instead.")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .search
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()

            heard = ""
            alternatives = []
            status = .listening
            task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                // Copy out plain values before hopping to the main actor.
                let best = result?.bestTranscription.formattedString
                let all = result?.transcriptions.map(\.formattedString) ?? []
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    if let best {
                        self.heard = best
                        self.alternatives = all
                    }
                    if isFinal || failed { self.stop() }
                }
            }
            // A word takes a few seconds to say; don't keep the microphone open.
            timeout?.cancel()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        } catch {
            stop()
            status = .unavailable("The microphone couldn't start. Say it and check yourself.")
        }
    }

    func stop() {
        timeout?.cancel()
        timeout = nil
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        if status == .listening { status = .idle }
        // Back to playback so the Hebrew voice can speak again.
        Speech.configureAudioSession()
    }
}

/// "Say it in Hebrew": the meaning is shown, you say the word out loud.
/// Speech recognition checks it when it can; otherwise you reveal the answer and say whether you got it.
struct SpeakQuestionView: View {
    @Environment(AppModel.self) private var model
    let question: Question
    let answered: Bool
    var onAnswer: (Answer, Bool) -> Void

    @State private var listener = SpeechListener()
    @State private var revealed = false
    @State private var submitted = false

    private var word: Word { question.word }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(word.meaning)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text("Say the Hebrew word out loud.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 100)

            if answered || revealed {
                VStack(spacing: 8) {
                    HebrewWordView(word: word, size: 46, forceNiqqud: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            }

            if !answered {
                if revealed {
                    Text("Did you say it right?")
                        .font(.headline)
                    HStack(spacing: 12) {
                        Button { finish(false) } label: { Label("Not yet", systemImage: "xmark") }
                            .buttonStyle(PrimaryButtonStyle(tint: Theme.led))
                            .keyboardShortcut("n", modifiers: [])
                        Button { finish(true) } label: { Label("Yes", systemImage: "checkmark") }
                            .buttonStyle(PrimaryButtonStyle())
                            .keyboardShortcut("y", modifiers: [])
                    }
                } else {
                    listening
                    Button(listener.canTry ? "Check myself instead" : "I said it. Show me the answer") {
                        reveal()
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: listener.canTry ? Theme.seaDeep : Theme.sea))
                    .keyboardShortcut(.return, modifiers: [])
                }
            }
        }
        .onChange(of: listener.alternatives) { _, alts in
            guard !answered, !revealed, !submitted else { return }
            if alts.contains(where: { HebrewText.heardMatches($0, target: word.unvocalized) }) {
                listener.stop()
                Haptics.right()
                finish(true)
            }
        }
        .onDisappear { listener.stop() }
    }

    @ViewBuilder
    private var listening: some View {
        VStack(spacing: 12) {
            if listener.canTry {
                Button {
                    if listener.status == .listening { listener.stop() } else { Task { await listener.start() } }
                } label: {
                    Image(systemName: listener.status == .listening ? "waveform" : "mic.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: listener.status == .listening)
                        .frame(width: 120, height: 120)
                        .foregroundStyle(.white)
                        .background(listener.status == .listening ? Theme.led : Theme.sea, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(listener.status == .listening ? "Stop listening" : "Tap, then say the word")

                Text(listener.status == .listening ? "Listening…" : (listener.heard.isEmpty ? "Tap the microphone, then say it." : "Not quite. Try again, or check yourself."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.sea)
                    .frame(width: 110, height: 110)
                    .background(Theme.sea.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
            }

            if !listener.heard.isEmpty {
                VStack(spacing: 2) {
                    Text("I heard").font(.caption).foregroundStyle(.secondary)
                    Text(listener.heard).font(Theme.hebrew(26)).hebrewText()
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            }

            if case .unavailable(let why) = listener.status {
                Text(why)
                    .font(.footnote)
                    .foregroundStyle(Theme.led)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func reveal() {
        listener.stop()
        revealed = true
        model.speak(word.unvocalized)
    }

    private func finish(_ said: Bool) {
        guard !submitted else { return }
        submitted = true
        onAnswer(.selfReport(said), false)
    }
}

// MARK: - Memory hooks

func claudeHookPrompt(for word: Word) -> String {
    let sound = word.transliteration.isEmpty ? "" : " (\(word.transliteration))"
    return "Give me 2 short, vivid memory hooks (keyword mnemonics) for the Hebrew word \(word.unvocalized)\(sound), meaning \"\(word.meaning)\". Use a sound-alike in English and a funny picture. One line each."
}

struct HookView: View {
    let text: String

    var body: some View {
        Label {
            Text("Memory hook: ").bold() + Text(text)
        } icon: {
            Image(systemName: "lightbulb.fill").foregroundStyle(Theme.sun)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Shown after a miss on a word that keeps slipping: write a hook on the spot, or ask Claude for one.
struct HookPrompt: View {
    @Environment(AppModel.self) private var model
    let word: Word
    @State private var text = ""
    @State private var saved: String? = nil

    var body: some View {
        if let saved {
            HookView(text: saved)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label("This one keeps slipping. A memory hook helps it stick: a sound-alike or a funny picture.", systemImage: "lightbulb.fill")
                    .font(.subheadline)
                TextField("\(word.transliteration.isEmpty ? word.unvocalized : word.transliteration) sounds like…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .onSubmit(save)
                HStack {
                    Button("Save hook", action: save)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    Button("Ask Claude for one") {
                        UIPasteboard.general.string = claudeHookPrompt(for: word)
                        model.flash("Copied. Paste it into Claude, then add the hook to the word.")
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            .padding(12)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func save() {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        guard !t.isEmpty else { return }
        let id = word.id
        model.mutate { lib in
            if let i = lib.words.firstIndex(where: { $0.id == id }) { lib.words[i].memoryHook = t }
        }
        saved = t
        Haptics.right()
    }
}
