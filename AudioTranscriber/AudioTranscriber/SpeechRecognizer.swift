import AVFoundation
import Speech

struct RecordingStartPolicy {
    typealias Attempt = UInt

    private(set) var activeAttempt: Attempt?
    private var nextAttempt: Attempt = 0

    mutating func begin(isRecording: Bool) -> Attempt? {
        guard !isRecording, activeAttempt == nil else { return nil }
        nextAttempt &+= 1
        activeAttempt = nextAttempt
        return nextAttempt
    }

    func allowsContinuation(for attempt: Attempt) -> Bool {
        activeAttempt == attempt
    }

    mutating func finish(_ attempt: Attempt) {
        guard activeAttempt == attempt else { return }
        activeAttempt = nil
    }

    mutating func cancel() {
        activeAttempt = nil
    }
}

struct HoldToRecordGestureState {
    enum Phase: Equatable {
        case idle
        case arming
        case recording
    }

    enum EndAction: Equatable {
        case none
        case showHoldHint
        case cancel
        case finish
    }

    private(set) var phase: Phase = .idle
    private var hasReachedHoldThreshold = false
    private var hasReceivedAudio = false

    mutating func pressBegan() -> Bool {
        guard phase == .idle else { return false }
        phase = .arming
        hasReachedHoldThreshold = false
        hasReceivedAudio = false
        return true
    }

    mutating func holdThresholdReached() -> Bool {
        guard phase == .arming else { return false }
        hasReachedHoldThreshold = true
        return promoteToRecordingIfReady()
    }

    mutating func audioCaptureStarted() -> Bool {
        guard phase == .arming else { return false }
        hasReceivedAudio = true
        return promoteToRecordingIfReady()
    }

    mutating func release() -> EndAction {
        let action: EndAction
        switch phase {
        case .idle:
            action = .none
        case .arming:
            action = hasReachedHoldThreshold ? .cancel : .showHoldHint
        case .recording:
            action = .finish
        }
        reset()
        return action
    }

    mutating func cancel() -> EndAction {
        guard phase != .idle else { return .none }
        reset()
        return .cancel
    }

    private mutating func promoteToRecordingIfReady() -> Bool {
        guard hasReachedHoldThreshold, hasReceivedAudio else { return false }
        phase = .recording
        return true
    }

    private mutating func reset() {
        phase = .idle
        hasReachedHoldThreshold = false
        hasReceivedAudio = false
    }
}

private final class RecordingBufferRouter {
    private let lock = NSLock()
    private let onFirstBuffer: () -> Void
    private var pendingBuffers: [AVAudioPCMBuffer] = []
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var isActive = true
    private var hasReceivedBuffer = false

    init(onFirstBuffer: @escaping () -> Void) {
        self.onFirstBuffer = onFirstBuffer
    }

    func receive(_ buffer: AVAudioPCMBuffer) {
        var shouldReportFirstBuffer = false

        lock.lock()
        guard isActive else {
            lock.unlock()
            return
        }

        if !hasReceivedBuffer {
            hasReceivedBuffer = true
            shouldReportFirstBuffer = true
        }

        if let recognitionRequest {
            recognitionRequest.append(buffer)
        } else if pendingBuffers.count < 32, let copy = Self.copy(buffer) {
            pendingBuffers.append(copy)
        }
        lock.unlock()

        if shouldReportFirstBuffer {
            onFirstBuffer()
        }
    }

    func attach(to request: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock()
        guard isActive else {
            lock.unlock()
            return
        }

        recognitionRequest = request
        pendingBuffers.forEach { request.append($0) }
        pendingBuffers.removeAll(keepingCapacity: false)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        isActive = false
        pendingBuffers.removeAll(keepingCapacity: false)
        recognitionRequest = nil
        lock.unlock()
    }

    private static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(
            pcmFormat: buffer.format,
            frameCapacity: buffer.frameLength
        ) else { return nil }

        copy.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(
            UnsafeMutablePointer(mutating: buffer.audioBufferList)
        )
        let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard source.count == destination.count else { return nil }

        for index in source.indices {
            guard let sourceData = source[index].mData,
                  let destinationData = destination[index].mData else { continue }
            let byteCount = min(
                Int(source[index].mDataByteSize),
                Int(destination[index].mDataByteSize)
            )
            memcpy(destinationData, sourceData, byteCount)
            destination[index].mDataByteSize = UInt32(byteCount)
        }

        return copy
    }
}

@MainActor
class SpeechRecognizer: ObservableObject {
    static let shared = SpeechRecognizer()

    @Published var transcribedText = ""
    @Published var isRecording = false
    @Published var isFinalizing = false
    @Published private(set) var isAudioReady = false
    @Published private(set) var lastRecordingProducedSpeech = false
    @Published var errorMessage: String?
    @Published var shouldAutoRecord = false
    @Published var shouldAutoStop = false

    private var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recordingStartPolicy = RecordingStartPolicy()
    private var recordingStartTask: Task<Void, Never>?
    private var permissionsRequest: Task<Bool, Never>?
    private var hasPreparedRecordingPermissions = false
    private var activeSession: RecordingStartPolicy.Attempt?
    private var bufferRouter: RecordingBufferRouter?
    private var hasInstalledInputTap = false
    private var isRecordingAccepted = false
    @Published var currentLocale: String = "en-US" {
        didSet {
            speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLocale))
        }
    }
    private var speechRecognizer: SFSpeechRecognizer?
    private var finalizeContinuation: CheckedContinuation<Void, Never>?

    var isRecordingOrStarting: Bool {
        activeSession != nil
    }

    private init() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLocale))
    }

    /// Prepares the audio session ahead of the first recording, but only when both permissions
    /// were already granted. Kotoba asks for them the first time someone holds the microphone,
    /// not when the app opens.
    func prepareForRecording() async {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized, hasRecordPermission else { return }
        hasPreparedRecordingPermissions = true
        _ = configureAudioSession(activate: false)
    }

    private var hasRecordPermission: Bool {
        if #available(iOS 17.0, *) {
            return AVAudioApplication.shared.recordPermission == .granted
        }
        return AVAudioSession.sharedInstance().recordPermission == .granted
    }

    private func ensurePermissions() async -> Bool {
        if hasPreparedRecordingPermissions {
            return true
        }
        if let permissionsRequest {
            return await permissionsRequest.value
        }

        let request = Task { @MainActor [weak self] in
            await self?.requestPermissions() ?? false
        }
        permissionsRequest = request
        let granted = await request.value
        permissionsRequest = nil
        hasPreparedRecordingPermissions = granted
        return granted
    }

    private func requestPermissions() async -> Bool {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        guard speechStatus == .authorized else {
            errorMessage = "Speech recognition permission denied."
            return false
        }

        let micGranted: Bool
        if #available(iOS 17.0, *) {
            micGranted = await AVAudioApplication.requestRecordPermission()
        } else {
            micGranted = await withCheckedContinuation { continuation in
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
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

    private func configureAudioSession(activate: Bool) -> Bool {
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            if activate {
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            }
            return true
        } catch {
            errorMessage = "Audio session setup failed: \(error.localizedDescription)"
            return false
        }
    }

    func toggleRecording() async {
        if isRecordingOrStarting {
            stopRecording()
        } else {
            await startRecording()
        }
    }

    func startRecording() async {
        guard let attempt = beginRecording(acceptedImmediately: true) else { return }
        await startAudioCapture(for: attempt)
    }

    @discardableResult
    func beginHoldRecording() -> Bool {
        guard let attempt = beginRecording(acceptedImmediately: false) else { return false }
        recordingStartTask = Task { @MainActor [weak self] in
            await self?.startAudioCapture(for: attempt)
        }
        return true
    }

    func acceptHoldRecording() {
        guard activeSession != nil, !isRecordingAccepted else { return }
        isRecordingAccepted = true

        if bufferRouter != nil, !beginRecognitionSessionIfNeeded() {
            cancelRecording()
            return
        }

        if isAudioReady {
            isRecording = true
        }
    }

    private func beginRecording(acceptedImmediately: Bool) -> RecordingStartPolicy.Attempt? {
        guard let attempt = recordingStartPolicy.begin(
            isRecording: isRecording || activeSession != nil
        ) else { return nil }

        activeSession = attempt
        isRecordingAccepted = acceptedImmediately
        isAudioReady = false
        lastRecordingProducedSpeech = false
        errorMessage = nil
        return attempt
    }

    private func startAudioCapture(for attempt: RecordingStartPolicy.Attempt) async {
        defer {
            recordingStartPolicy.finish(attempt)
            if activeSession == attempt {
                recordingStartTask = nil
            }
        }

        guard await ensurePermissions() else {
            if activeSession == attempt {
                cancelRecording()
            }
            return
        }
        guard canContinue(attempt) else {
            if activeSession == attempt {
                cancelRecording()
            }
            return
        }
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Speech recognizer not available."
            cancelRecording()
            return
        }

        guard configureAudioSession(activate: true) else {
            cancelRecording()
            return
        }
        guard canContinue(attempt) else {
            if activeSession == attempt {
                cancelRecording()
            }
            return
        }

        stopAudioEngineAndRemoveTap()
        let router = RecordingBufferRouter { [weak self] in
            Task { @MainActor in
                self?.receivedFirstAudioBuffer(for: attempt)
            }
        }
        bufferRouter = router

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: recordingFormat) { buffer, _ in
            router.receive(buffer)
        }
        hasInstalledInputTap = true

        if isRecordingAccepted, !beginRecognitionSessionIfNeeded(using: speechRecognizer) {
            cancelRecording()
            return
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            guard canContinue(attempt) else {
                cancelRecording()
                return
            }
        } catch {
            guard canContinue(attempt) else { return }
            errorMessage = "Audio engine failed to start: \(error.localizedDescription)"
            cancelRecording()
        }
    }

    private func beginRecognitionSessionIfNeeded(
        using recognizer: SFSpeechRecognizer? = nil
    ) -> Bool {
        if recognitionRequest != nil {
            return true
        }

        guard let activeSession,
              let bufferRouter,
              let recognizer = recognizer ?? speechRecognizer,
              recognizer.isAvailable else { return false }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest else { return false }
        recognitionRequest.shouldReportPartialResults = true
        recognitionRequest.taskHint = .dictation

        recognitionTask = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.activeSession == activeSession else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.lastRecordingProducedSpeech = true
                        self.transcribedText = text
                    }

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
        bufferRouter.attach(to: recognitionRequest)
        return true
    }

    private func receivedFirstAudioBuffer(for attempt: RecordingStartPolicy.Attempt) {
        guard activeSession == attempt else { return }
        isAudioReady = true
        if isRecordingAccepted {
            isRecording = true
        }
    }

    private func canContinue(_ attempt: RecordingStartPolicy.Attempt) -> Bool {
        !Task.isCancelled
            && activeSession == attempt
            && recordingStartPolicy.allowsContinuation(for: attempt)
    }

    func stopRecording() {
        guard activeSession != nil else { return }
        guard isRecording else {
            cancelRecording()
            return
        }
        let finishingSession = activeSession
        isRecording = false
        isAudioReady = false
        isFinalizing = true
        isRecordingAccepted = false

        stopAudioEngineAndRemoveTap()
        bufferRouter?.cancel()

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

            guard self.activeSession == finishingSession else { return }
            recognitionTask = nil
            recognitionRequest = nil
            bufferRouter = nil
            activeSession = nil
            isFinalizing = false
            if !lastRecordingProducedSpeech {
                errorMessage = "No speech detected."
            }
            deactivateAudioSession()
        }
    }

    func cancelRecording() {
        recordingStartPolicy.cancel()
        recordingStartTask?.cancel()
        recordingStartTask = nil
        activeSession = nil
        isRecordingAccepted = false
        stopAudioEngineAndRemoveTap()
        bufferRouter?.cancel()
        bufferRouter = nil
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        finalizeContinuation?.resume()
        finalizeContinuation = nil
        isRecording = false
        isAudioReady = false
        isFinalizing = false
        deactivateAudioSession()
    }

    private func stopAudioEngineAndRemoveTap() {
        audioEngine.stop()
        if hasInstalledInputTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasInstalledInputTap = false
        }
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }
}
