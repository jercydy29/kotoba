import AppIntents

@available(iOS 16.0, *)
struct StartRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Recording"
    static var description = IntentDescription("Opens the app and immediately starts recording audio for transcription.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if SpeechRecognizer.shared.isRecording {
            SpeechRecognizer.shared.shouldAutoStop = true
        } else {
            SpeechRecognizer.shared.shouldAutoRecord = true
        }
        return .result()
    }
}

@available(iOS 16.4, *)
struct AudioTranscriberShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Start recording with \(.applicationName)",
                "Record audio with \(.applicationName)",
                "Transcribe with \(.applicationName)"
            ],
            shortTitle: "Start Recording",
            systemImageName: "mic.fill"
        )
    }
}
