import Foundation

@MainActor
class TranslationService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?

    private let serverURL = "https://transcriber-gamma.vercel.app/api/translate"
    private var activeRequestID = UUID()
    var currentTask: Task<Void, Never>?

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
        context: String = "",
        showVocabulary: Bool = false,
        sourceLanguage: String = "en-US",
        tier: String = "standard",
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
        request.timeoutInterval = 45

        var body: [String: Any] = ["text": text]
        let trimmedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            body["context"] = trimmedContext
        }
        if showVocabulary {
            body["showVocabulary"] = true
        }
        body["sourceLanguage"] = sourceLanguage
        if tier == "mini" {
            body["tier"] = tier
        }

        do {
            let authenticatedRequest = try await AppAttestClient.shared.authenticatedBody(for: body)
            request.httpBody = authenticatedRequest.data
            authenticatedRequest.headers.forEach { field, value in
                request.setValue(value, forHTTPHeaderField: field)
            }
        } catch {
            if activeRequestID == requestID {
                errorMessage = error.localizedDescription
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
                }
            } else if httpResponse.statusCode == 200,
                      let translationPayload = json?["translation"] as? [String: Any],
                      JSONSerialization.isValidJSONObject(translationPayload),
                      let payloadData = try? JSONSerialization.data(withJSONObject: translationPayload),
                      let payloadText = String(data: payloadData, encoding: .utf8) {
                if activeRequestID == requestID {
                    translatedText = payloadText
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
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    errorMessage = "The server is taking longer than expected. Please try again."
                } else {
                    errorMessage = "Connection failed. Check your internet and try again."
                }
            }
        }
    }
}
