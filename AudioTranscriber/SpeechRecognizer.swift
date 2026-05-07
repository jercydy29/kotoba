import AVFoundation
import Speech

@MainActor
class SpeechRecognizer: ObservableObject {
    static let shared = SpeechRecognizer()

    @Published var transcribedText = ""
    @Published var isRecording = false
    @Published var isFinalizing = false
    @Published var errorMessage: String?
    @Published var shouldAutoRecord = false
    @Published var shouldAutoStop = false

    private var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    @Published var currentLocale: String = "en-US" {
        didSet {
            speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLocale))
        }
    }
    private var speechRecognizer: SFSpeechRecognizer?
    private var finalizeContinuation: CheckedContinuation<Void, Never>?

    private init() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLocale))
    }

    func requestPermissions() async -> Bool {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        guard speechStatus == .authorized else {
            errorMessage = "Speech recognition permission denied."
            return false
        }

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "Audio session setup failed: \(error.localizedDescription)"
            return false
        }

        let micGranted: Bool
        if #available(iOS 17.0, *) {
            micGranted = await AVAudioApplication.requestRecordPermission()
        } else {
            micGranted = await withCheckedContinuation { continuation in
                audioSession.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }

        guard micGranted else {
            errorMessage = "Microphone permission denied."
            return false
        }

        return true
    }

    func toggleRecording() async {
        if isRecording {
            stopRecording()
        } else {
            await startRecording()
        }
    }

    func startRecording() async {
        guard await requestPermissions() else { return }
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Speech recognizer not available."
            return
        }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest else { return }
        recognitionRequest.shouldReportPartialResults = true
        recognitionRequest.taskHint = .dictation

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: recordingFormat) { buffer, _ in
            recognitionRequest.append(buffer)
        }

        recognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.transcribedText = result.bestTranscription.formattedString

                    if result.isFinal {
                        self.finalizeContinuation?.resume()
                        self.finalizeContinuation = nil
                    }
                }
                if let error = error as? NSError, error.code != 216 {
                    // 216 = recognition cancelled, not a real error
                    self.finalizeContinuation?.resume()
                    self.finalizeContinuation = nil
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
            errorMessage = nil
        } catch {
            errorMessage = "Audio engine failed to start: \(error.localizedDescription)"
            stopRecording()
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        isFinalizing = true

        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)

        // Signal end of audio — lets the recognizer finish processing remaining buffers
        recognitionRequest?.endAudio()

        // Wait for the final result before cleaning up
        Task {
            // Give the recognizer time to return the final transcription
            await withCheckedContinuation { continuation in
                self.finalizeContinuation = continuation

                // Timeout after 2 seconds in case final result never comes
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if self.finalizeContinuation != nil {
                        self.finalizeContinuation?.resume()
                        self.finalizeContinuation = nil
                    }
                }
            }

            recognitionTask = nil
            recognitionRequest = nil
            isFinalizing = false
        }
    }

    func cancelRecording() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        finalizeContinuation?.resume()
        finalizeContinuation = nil
        isRecording = false
        isFinalizing = false
    }
}
