import AVFoundation

/// Hebrew pronunciation with the iPhone's built-in Hebrew voice. Works offline, costs nothing.
@MainActor
final class Speech {
    private let synthesizer = AVSpeechSynthesizer()

    /// Some devices have no Hebrew voice installed; listening questions are skipped then.
    let hasHebrewVoice: Bool = AVSpeechSynthesisVoice.speechVoices().contains { $0.language.hasPrefix("he") }

    nonisolated static func configureAudioSession() {
        // Speak even with the silent switch on, and duck music instead of stopping it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    }

    func speak(_ text: String, rate: Double) {
        guard hasHebrewVoice else { return }
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "he-IL")
        utterance.rate = Float(min(max(rate, 0.2), 0.6))
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
