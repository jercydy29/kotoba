import Foundation

@MainActor
class DeepSeekService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?

    func translate(text: String) async {
        let apiKey = UserDefaults.standard.string(forKey: "apiKey") ?? ""
        let modelName = UserDefaults.standard.string(forKey: "modelName") ?? "deepseek-chat"
        let systemPrompt = UserDefaults.standard.string(forKey: "systemPrompt") ?? ""

        guard !apiKey.isEmpty else {
            errorMessage = "API key not set. Go to Settings."
            return
        }

        guard !text.isEmpty else { return }

        guard !systemPrompt.isEmpty else {
            errorMessage = "System prompt not set. Go to Settings."
            return
        }

        isTranslating = true
        errorMessage = nil
        translatedText = ""

        let url = URL(string: "https://api.deepseek.com/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ],
            "stream": false
        ]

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

            guard httpResponse.statusCode == 200 else {
                let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
                errorMessage = "API error (\(httpResponse.statusCode)): \(errorBody)"
                isTranslating = false
                return
            }

            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let choices = json?["choices"] as? [[String: Any]],
               let message = choices.first?["message"] as? [String: Any],
               let content = message["content"] as? String {
                translatedText = content
            } else {
                errorMessage = "Unexpected response format."
            }
        } catch {
            errorMessage = "Request failed: \(error.localizedDescription)"
        }

        isTranslating = false
    }
}
