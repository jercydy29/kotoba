import Foundation

struct TranslationServerWarmupPolicy {
    static let defaultRefreshInterval: TimeInterval = 5 * 60

    private(set) var lastCompletedAt: Date?
    private(set) var isInProgress = false

    mutating func begin(
        at date: Date,
        refreshInterval: TimeInterval = Self.defaultRefreshInterval
    ) -> Bool {
        guard !isInProgress else { return false }

        if let lastCompletedAt {
            let elapsed = date.timeIntervalSince(lastCompletedAt)
            if elapsed >= 0, elapsed < refreshInterval {
                return false
            }
        }

        isInProgress = true
        return true
    }

    mutating func finish(success: Bool, at date: Date) {
        guard isInProgress else { return }
        isInProgress = false
        if success {
            lastCompletedAt = date
        }
    }
}

@MainActor
class TranslationService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?
    /// The shown error when it came from a free-plan limit, so buying Pro can clear it.
    private var planLimitErrorMessage: String?

    func showServerError(_ message: String, detail: Any?) {
        errorMessage = message
        planLimitErrorMessage = StoreKitManager.isPlanLimitError(detail: detail) ? message : nil
    }

    /// Clears the error if it is still the free-plan limit message.
    func clearPlanLimitError() {
        if let message = planLimitErrorMessage, errorMessage == message { errorMessage = nil }
        planLimitErrorMessage = nil
    }

    private let serverURL = "https://transcriber-gamma.vercel.app/api/translate"
    private var activeRequestID = UUID()
    private var serverWarmupPolicy = TranslationServerWarmupPolicy()
    var currentTask: Task<Void, Never>?

    func prewarmServer() async {
        guard let url = URL(string: serverURL) else { return }
        guard serverWarmupPolicy.begin(at: Date()) else { return }

        var succeeded = false
        defer {
            serverWarmupPolicy.finish(success: succeeded, at: Date())
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: ["warmup": true])

            let (_, response) = try await AppAttestClient.shared.data(for: request, body: request.httpBody ?? Data())
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                return
            }
            succeeded = true
        } catch is CancellationError {
            return
        } catch {
            // Warmup is best-effort. A later activation can retry silently.
        }
    }

    func cancelTranslation(clearOutput: Bool = true) {
        activeRequestID = UUID()
        currentTask?.cancel()
        currentTask = nil
        isTranslating = false
        errorMessage = nil
        if clearOutput {
            translatedText = ""
        }
    }

    func translate(
        text: String,
        tone: String = "",
        context: String = "",
        showVocabulary: Bool = false,
        sourceLanguage: String = "en-US",
        resetOutput: Bool = true
    ) async {
        guard !text.isEmpty else { return }
        let requestID = UUID()
        activeRequestID = requestID

        isTranslating = true
        errorMessage = nil
        if resetOutput {
            translatedText = ""
        }
        defer {
            if activeRequestID == requestID {
                isTranslating = false
            }
        }

        guard let url = URL(string: serverURL) else {
            if activeRequestID == requestID {
                errorMessage = "Invalid server URL."
            }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120

        var body: [String: Any] = ["text": text]
        let trimmedTone = tone.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTone.isEmpty {
            body["tone"] = trimmedTone
        }
        let trimmedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
        body["customContext"] = trimmedContext
        let legacyGuidance = [
            trimmedTone.isEmpty ? "" : "Tone: \(trimmedTone)",
            trimmedContext.isEmpty ? "" : "Context: \(trimmedContext)"
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        if !legacyGuidance.isEmpty {
            body["context"] = legacyGuidance
        }
        if showVocabulary {
            body["showVocabulary"] = true
        }
        body["sourceLanguage"] = sourceLanguage

        // Request streaming SSE responses for faster perceived latency.
        body["stream"] = true

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            if activeRequestID == requestID {
                errorMessage = error.localizedDescription
            }
            return
        }

        do {
            let (bytes, response) = try await AppAttestClient.shared.bytes(for: request, body: request.httpBody ?? Data())

            guard !Task.isCancelled, activeRequestID == requestID else { return }

            guard let httpResponse = response as? HTTPURLResponse else {
                if activeRequestID == requestID {
                    errorMessage = "Invalid response."
                }
                return
            }

            if httpResponse.statusCode == 200 {
                // SSE streaming response — read events line by line.
                var accumulatedContent = ""
                var receivedCompleteEvent = false

                for try await line in bytes.lines {
                    guard !Task.isCancelled, activeRequestID == requestID else { return }

                    guard line.hasPrefix("data: ") else { continue }
                    let dataStr = String(line.dropFirst(6))
                    guard !dataStr.isEmpty else { continue }

                    if dataStr == "[DONE]" { break }

                    guard let eventData = dataStr.data(using: .utf8),
                          let event = try? JSONSerialization.jsonObject(with: eventData) as? [String: Any] else {
                        continue
                    }

                    switch event["type"] as? String {
                    case "delta":
                        // Accumulate content — we don't set translatedText yet since
                        // the raw JSON fragments aren't human-readable.
                        if let content = event["content"] as? String {
                            accumulatedContent += content
                        }

                    case "complete":
                        // Final parsed translation payload (JSON-stringified).
                        if let translation = event["translation"] as? String {
                            receivedCompleteEvent = true
                            if activeRequestID == requestID {
                                translatedText = translation
                            }
                        }

                    case "preview":
                        if let translation = event["translation"] as? String {
                            if activeRequestID == requestID {
                                translatedText = translation
                            }
                        }

                    case "error":
                        if let errorMsg = event["error"] as? String {
                            if activeRequestID == requestID {
                                errorMessage = errorMsg
                            }
                        }

                    default:
                        break
                    }
                }

                // Stream ended without a complete or error event.
                if activeRequestID == requestID && !receivedCompleteEvent && errorMessage == nil {
                    if accumulatedContent.isEmpty {
                        errorMessage = "No response from server."
                    } else {
                        errorMessage = "Translation response was incomplete. Please try again."
                    }
                }
            } else {
                // Error status code — read the full body as error JSON.
                var errorData = Data()
                for try await byte in bytes {
                    errorData.append(byte)
                }

                let json = try? JSONSerialization.jsonObject(with: errorData) as? [String: Any]
                StoreKitManager.noteServerError(detail: json?["detail"])
                if let errorMsg = json?["error"] as? String {
                    if activeRequestID == requestID {
                        showServerError(errorMsg, detail: json?["detail"])
                    }
                } else {
                    if activeRequestID == requestID {
                        errorMessage = "Unexpected error (\(httpResponse.statusCode))."
                    }
                }
            }
        } catch is CancellationError {
            return
        } catch {
            if activeRequestID == requestID {
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    errorMessage = "The server is taking longer than expected. Please try again."
                } else {
                    errorMessage = "Connection failed. Check your internet and try again."
                }
            }
        }
    }
}
