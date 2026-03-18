import Foundation

@MainActor
class TranslationService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?

    private let serverURL = "https://transcriber-gamma.vercel.app/api/translate"
    private let appSecret = "transcriber-app-2026"

    func translate(text: String, context: String = "", showVocabulary: Bool = false) async {
        guard !text.isEmpty else { return }

        isTranslating = true
        errorMessage = nil
        translatedText = ""

        guard let url = URL(string: serverURL) else {
            errorMessage = "Invalid server URL."
            isTranslating = false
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

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            errorMessage = "Failed to encode request."
            isTranslating = false
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                errorMessage = "Invalid response."
                isTranslating = false
                return
            }

            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if httpResponse.statusCode == 200, let translation = json?["translation"] as? String {
                translatedText = translation
            } else if let errorMsg = json?["error"] as? String {
                errorMessage = errorMsg
            } else {
                errorMessage = "Unexpected error (\(httpResponse.statusCode))."
            }
        } catch {
            errorMessage = "Connection failed. Check your internet and try again."
        }

        isTranslating = false
    }
}
