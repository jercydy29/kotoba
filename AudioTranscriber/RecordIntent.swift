import AppIntents

@available(iOS 16.0, *)
struct ToggleRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Recording"
    static var description = IntentDescription("Opens the app and toggles audio recording: starts if idle, stops if recording.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        if SpeechRecognizer.shared.isRecordingOrStarting {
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
            intent: ToggleRecordingIntent(),
            phrases: [
                "Toggle recording with \(.applicationName)",
                "Start recording with \(.applicationName)",
                "Stop recording with \(.applicationName)",
                "Record audio with \(.applicationName)",
                "Transcribe with \(.applicationName)"
            ],
            shortTitle: "Toggle Recording",
            systemImageName: "mic.fill"
        )
    }
}
