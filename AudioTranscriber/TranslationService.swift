import Foundation

@MainActor
class TranslationService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?
    #if DEBUG
    @Published var debugModelUsed: String?
    #endif

    private let serverURL = "https://transcriber-gamma.vercel.app/api/translate"
    private let appSecret = "transcriber-app-2026"
    private var activeRequestID = UUID()
    private var isServerWarmupInProgress = false
    private var hasCompletedServerWarmup = false
    var currentTask: Task<Void, Never>?

    func prewarmServer() async {
        guard !hasCompletedServerWarmup, !isServerWarmupInProgress else { return }
        guard let url = URL(string: serverURL) else { return }

        isServerWarmupInProgress = true
        defer { isServerWarmupInProgress = false }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(appSecret)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: ["warmup": true])
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                return
            }
            hasCompletedServerWarmup = true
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
        #if DEBUG
        debugModelUsed = nil
        #endif
        if clearOutput {
            translatedText = ""
        }
    }

    func translate(
        text: String,
        context: String = "",
        showVocabulary: Bool = false,
        sourceLanguage: String = "en-US",
        model: String? = nil,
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
        request.setValue("Bearer \(appSecret)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        var body: [String: Any] = ["text": text]
        let trimmedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            body["context"] = trimmedContext
        }
        if showVocabulary {
            body["showVocabulary"] = true
        }
        body["sourceLanguage"] = sourceLanguage
        if let model, !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["model"] = model
        }
        #if DEBUG
        body["includeDebug"] = true
        #endif

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            if activeRequestID == requestID {
                errorMessage = "Failed to encode request."
            }
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard !Task.isCancelled, activeRequestID == requestID else { return }

            guard let httpResponse = response as? HTTPURLResponse else {
                if activeRequestID == requestID {
                    errorMessage = "Invalid response."
                }
                return
            }

            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if httpResponse.statusCode == 200, let translation = json?["translation"] as? String {
                if activeRequestID == requestID {
                    translatedText = translation
                    #if DEBUG
                    debugModelUsed = (json?["debug"] as? [String: Any])?["model"] as? String
                    #endif
                }
            } else if httpResponse.statusCode == 200,
                      let translationPayload = json?["translation"] as? [String: Any],
                      JSONSerialization.isValidJSONObject(translationPayload),
                      let payloadData = try? JSONSerialization.data(withJSONObject: translationPayload),
                      let payloadText = String(data: payloadData, encoding: .utf8) {
                if activeRequestID == requestID {
                    translatedText = payloadText
                    #if DEBUG
                    debugModelUsed = (json?["debug"] as? [String: Any])?["model"] as? String
                    #endif
                }
            } else if let errorMsg = json?["error"] as? String {
                if activeRequestID == requestID {
                    errorMessage = errorMsg
                }
            } else {
                if activeRequestID == requestID {
                    errorMessage = "Unexpected error (\(httpResponse.statusCode))."
                }
            }
        } catch is CancellationError {
            return
        } catch {
            if activeRequestID == requestID {
                errorMessage = "Connection failed. Check your internet and try again."
            }
        }
    }
}
