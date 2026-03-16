import Foundation

@MainActor
class DeepSeekService: ObservableObject {
    @Published var translatedText = ""
    @Published var isTranslating = false
    @Published var errorMessage: String?

    func translate(text: String, context: String = "", showVocabulary: Bool = false) async {
        let provider = UserDefaults.standard.string(forKey: "provider") ?? "deepseek"
        var systemPrompt = UserDefaults.standard.string(forKey: "systemPrompt") ?? ""
        let modelName = UserDefaults.standard.string(forKey: "modelName") ?? "deepseek-chat"

        if showVocabulary {
            systemPrompt += SettingsView.vocabularyPrompt
        }

        guard !text.isEmpty else { return }

        guard !systemPrompt.isEmpty else {
            errorMessage = "System prompt not set. Go to Settings."
            return
        }

        let userMessage = context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? text
            : "Context: \(context.trimmingCharacters(in: .whitespacesAndNewlines))\n\nText: \(text)"

        if provider == "gemini" {
            await translateWithGemini(text: userMessage, systemPrompt: systemPrompt, modelName: modelName)
        } else if provider == "openai" {
            await translateWithOpenAI(text: userMessage, systemPrompt: systemPrompt, modelName: modelName)
        } else {
            await translateWithDeepSeek(text: userMessage, systemPrompt: systemPrompt, modelName: modelName)
        }
    }

    // MARK: - DeepSeek

    private func translateWithDeepSeek(text: String, systemPrompt: String, modelName: String) async {
        let apiKey = UserDefaults.standard.string(forKey: "apiKey") ?? ""

        guard !apiKey.isEmpty else {
            errorMessage = "DeepSeek API key not set. Go to Settings."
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

    // MARK: - OpenAI

    private func translateWithOpenAI(text: String, systemPrompt: String, modelName: String) async {
        await translateWithOpenAIChatCompletions(text: text, systemPrompt: systemPrompt, modelName: modelName)
    }

    private func translateWithOpenAIChatCompletions(text: String, systemPrompt: String, modelName: String) async {
        let apiKey = UserDefaults.standard.string(forKey: "openaiApiKey") ?? ""

        guard !apiKey.isEmpty else {
            errorMessage = "OpenAI API key not set. Go to Settings."
            return
        }

        isTranslating = true
        errorMessage = nil
        translatedText = ""

        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ]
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
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let error = json["error"] as? [String: Any],
                   let message = error["message"] as? String {
                    errorMessage = "API error (\(httpResponse.statusCode)): \(message)"
                } else {
                    let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
                    errorMessage = "API error (\(httpResponse.statusCode)): \(errorBody)"
                }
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

    // MARK: - Gemini

    private func translateWithGemini(text: String, systemPrompt: String, modelName: String) async {
        let apiKey = UserDefaults.standard.string(forKey: "geminiApiKey") ?? ""

        guard !apiKey.isEmpty else {
            errorMessage = "Gemini API key not set. Go to Settings."
            return
        }

        isTranslating = true
        errorMessage = nil
        translatedText = ""

        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent?key=\(apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "parts": [["text": text]]
                ]
            ],
            "generationConfig": [
                "thinkingConfig": [
                    "thinkingBudget": 0
                ]
            ]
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
                if httpResponse.statusCode == 429 {
                    errorMessage = "Rate limit exceeded. The free tier may not support \(modelName) — try switching models in Settings."
                } else if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let error = json["error"] as? [String: Any],
                          let message = error["message"] as? String {
                    errorMessage = "API error (\(httpResponse.statusCode)): \(message)"
                } else {
                    let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
                    errorMessage = "API error (\(httpResponse.statusCode)): \(errorBody)"
                }
                isTranslating = false
                return
            }

            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let candidates = json?["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]],
               let text = parts.first?["text"] as? String {
                translatedText = text
            } else {
                errorMessage = "Unexpected response format."
            }
        } catch {
            errorMessage = "Request failed: \(error.localizedDescription)"
        }

        isTranslating = false
    }
}
