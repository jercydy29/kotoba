import Foundation

enum ReplyCoachSpeaker: String {
    case them
    case me
}

struct ReplyCoachMessage: Identifiable, Hashable {
    /// A practice conversation ends by the server's judgment, or at this many messages
    /// at the latest, so it can't drift into unrelated topics.
    static let maxThreadMessages = 10

    let id: UUID
    let speaker: ReplyCoachSpeaker
    let japanese: String
    let translation: String?
    let createdAt: Date
    /// True when this message closes the practice conversation.
    let endsConversation: Bool

    init(
        id: UUID = UUID(),
        speaker: ReplyCoachSpeaker,
        japanese: String,
        translation: String? = nil,
        createdAt: Date = Date(),
        endsConversation: Bool = false
    ) {
        self.id = id
        self.speaker = speaker
        self.japanese = japanese
        self.translation = translation
        self.createdAt = createdAt
        self.endsConversation = endsConversation
    }
}

struct ReplyCoachSuggestion {
    let reply: String
    let translation: String
    var endsConversation = false
}

@MainActor
class SuggestReplyService: ObservableObject {
    @Published var suggestedReply = ""
    @Published var suggestedTranslation = ""
    @Published var isLoading = false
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

    private let serverURL = "https://transcriber-gamma.vercel.app/api/suggest-reply"
    private var activeRequestID = UUID()
    var currentTask: Task<Void, Never>?

    func cancel(clearOutput: Bool = true) {
        activeRequestID = UUID()
        currentTask?.cancel()
        currentTask = nil
        isLoading = false
        errorMessage = nil
        if clearOutput {
            suggestedReply = ""
            suggestedTranslation = ""
        }
    }

    func suggest(
        japanese: String,
        tone: String = "",
        context: String = "",
        previousReplies: [String] = []
    ) async -> String? {
        guard !japanese.isEmpty else { return nil }
        let requestID = UUID()
        activeRequestID = requestID

        isLoading = true
        errorMessage = nil
        suggestedReply = ""
        suggestedTranslation = ""
        defer {
            if activeRequestID == requestID {
                isLoading = false
            }
        }

        guard let url = URL(string: serverURL) else {
            if activeRequestID == requestID {
                errorMessage = "Invalid server URL."
            }
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45

        var body: [String: Any] = ["japanese": japanese]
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
        let trimmedPreviousReplies = previousReplies
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(3)
        if !trimmedPreviousReplies.isEmpty {
            body["previousReplies"] = Array(trimmedPreviousReplies)
        }

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            if activeRequestID == requestID {
                errorMessage = error.localizedDescription
            }
            return nil
        }

        do {
            let (data, response) = try await AppAttestClient.shared.data(for: request, body: request.httpBody ?? Data())

            guard !Task.isCancelled, activeRequestID == requestID else { return nil }

            guard let httpResponse = response as? HTTPURLResponse else {
                if activeRequestID == requestID {
                    errorMessage = "Invalid response."
                }
                return nil
            }

            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if httpResponse.statusCode == 200, let reply = json?["reply"] as? String {
                if activeRequestID == requestID {
                    suggestedReply = reply
                    suggestedTranslation = (json?["translation"] as? String)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                return reply
            } else if let errorMsg = json?["error"] as? String {
                StoreKitManager.noteServerError(detail: json?["detail"])
                if activeRequestID == requestID {
                    showServerError(errorMsg, detail: json?["detail"])
                    suggestedTranslation = ""
                }
            } else {
                if activeRequestID == requestID {
                    errorMessage = "Unexpected error (\(httpResponse.statusCode))."
                    suggestedTranslation = ""
                }
            }
        } catch is CancellationError {
            return nil
        } catch {
            if activeRequestID == requestID {
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    errorMessage = "The server is taking longer than expected. Please try again."
                } else {
                    errorMessage = "Connection failed. Check your internet and try again."
                }
                suggestedTranslation = ""
            }
        }
        return nil
    }
}

@MainActor
class ReplyCoachService: ObservableObject {
    @Published var pendingReply = ""
    @Published var pendingTranslation = ""
    @Published var isLoading = false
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

    private let serverURL = "https://transcriber-gamma.vercel.app/api/suggest-reply"
    private var activeRequestID = UUID()
    var currentTask: Task<Void, Never>?

    func cancel(clearOutput: Bool = true) {
        activeRequestID = UUID()
        currentTask?.cancel()
        currentTask = nil
        isLoading = false
        errorMessage = nil
        if clearOutput {
            clearSuggestion()
        }
    }

    func clearSuggestion() {
        pendingReply = ""
        pendingTranslation = ""
    }

    func suggest(
        thread: [ReplyCoachMessage],
        nextSpeaker: ReplyCoachSpeaker = .me,
        tone: String = "",
        context: String = ""
    ) async -> ReplyCoachSuggestion? {
        let normalizedThread = thread
            .map { message in
                ReplyCoachMessage(
                    id: message.id,
                    speaker: message.speaker,
                    japanese: message.japanese.trimmingCharacters(in: .whitespacesAndNewlines),
                    translation: message.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
                    createdAt: message.createdAt
                )
            }
            .filter { !$0.japanese.isEmpty }
            .suffix(12)

        guard !normalizedThread.isEmpty else { return nil }

        let requestID = UUID()
        activeRequestID = requestID

        isLoading = true
        errorMessage = nil
        clearSuggestion()
        defer {
            if activeRequestID == requestID {
                isLoading = false
            }
        }

        guard let url = URL(string: serverURL) else {
            if activeRequestID == requestID {
                errorMessage = "Invalid server URL."
            }
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45

        var body: [String: Any] = [
            "targetSpeaker": nextSpeaker.rawValue,
            "thread": normalizedThread.map { message in
                [
                    "speaker": message.speaker.rawValue,
                    "text": String(message.japanese.prefix(500))
                ]
            }
        ]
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

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            if activeRequestID == requestID {
                errorMessage = error.localizedDescription
            }
            return nil
        }

        do {
            let (data, response) = try await AppAttestClient.shared.data(for: request, body: request.httpBody ?? Data())

            guard !Task.isCancelled, activeRequestID == requestID else { return nil }

            guard let httpResponse = response as? HTTPURLResponse else {
                if activeRequestID == requestID {
                    errorMessage = "Invalid response."
                }
                return nil
            }

            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if httpResponse.statusCode == 200, let reply = json?["reply"] as? String {
                let translation = (json?["translation"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let suggestion = ReplyCoachSuggestion(
                    reply: reply.trimmingCharacters(in: .whitespacesAndNewlines),
                    translation: translation,
                    endsConversation: json?["done"] as? Bool ?? false
                )
                if activeRequestID == requestID {
                    pendingReply = suggestion.reply
                    pendingTranslation = suggestion.translation
                }
                return suggestion
            } else if let errorMsg = json?["error"] as? String {
                StoreKitManager.noteServerError(detail: json?["detail"])
                if activeRequestID == requestID {
                    showServerError(errorMsg, detail: json?["detail"])
                }
            } else {
                if activeRequestID == requestID {
                    errorMessage = "Unexpected error (\(httpResponse.statusCode))."
                }
            }
        } catch is CancellationError {
            return nil
        } catch {
            if activeRequestID == requestID {
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    errorMessage = "The server is taking longer than expected. Please try again."
                } else {
                    errorMessage = "Connection failed. Check your internet and try again."
                }
            }
        }
        return nil
    }
}
