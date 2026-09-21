import AVFoundation

@MainActor
final class SpeechPlaybackService: NSObject, ObservableObject {
    @Published private(set) var isSpeaking = false
    @Published private(set) var activeText: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var activeUtterance: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggleJapaneseSpeech(for text: String) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        if isSpeaking, activeText == trimmedText {
            stop()
            return
        }

        speakJapanese(trimmedText)
    }

    func speakJapanese(_ text: String) {
        stop()
        configureAudioSession()

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.86
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0

        activeUtterance = utterance
        activeText = text
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard activeUtterance != nil else { return }
        finishSpeech()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func configureAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try audioSession.setActive(true)
        } catch {
            print("Speech playback audio session setup failed: \(error.localizedDescription)")
        }
    }

    private func finishSpeech() {
        activeUtterance = nil
        isSpeaking = false
        activeText = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension SpeechPlaybackService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard activeUtterance === utterance else { return }
            finishSpeech()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard activeUtterance === utterance else { return }
            finishSpeech()
        }
    }
}
