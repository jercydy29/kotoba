import SwiftUI

struct SettingsView: View {
    static let defaultPrompt = """
    You are an English-to-Japanese translation assistant. For ANY text the user provides, always respond in this exact format:

    ✓ Corrected English:
    [Rewrite the input as natural, native-sounding English. Fix grammar, vocabulary, and phrasing. Keep the original meaning.]

    🇯🇵 Japanese:
    [Translate the corrected English into natural, conversational Japanese. Use appropriate politeness. Prefer expressions native speakers actually use over literal translations.]

    📖 How to Read:
    [Romaji with word breaks and long vowels marked (ō, ū, etc.)]

    Rules:
    - Always follow this format, no matter what the input is.
    - If the input is already correct English, still include the "Corrected English" section (repeat it as-is).
    - If the input is in another language, translate it to natural English first, then to Japanese.
    - Keep responses concise. No explanations or commentary unless the meaning is ambiguous.
    """

    @AppStorage("provider") private var provider = "deepseek"
    @AppStorage("apiKey") private var apiKey = ""
    @AppStorage("geminiApiKey") private var geminiApiKey = ""
    @AppStorage("modelName") private var modelName = "deepseek-chat"
    @AppStorage("systemPrompt") private var systemPrompt = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("Provider", selection: $provider) {
                        Text("DeepSeek").tag("deepseek")
                        Text("Gemini").tag("gemini")
                    }
                    .onChange(of: provider) { newValue in
                        if newValue == "deepseek" && !["deepseek-chat", "deepseek-reasoner"].contains(modelName) {
                            modelName = "deepseek-chat"
                        } else if newValue == "gemini" && !modelName.hasPrefix("gemini") {
                            modelName = "gemini-3-flash-preview"
                        }
                    }
                } header: {
                    Text("Provider")
                }

                if provider == "deepseek" {
                    Section {
                        SecureField("DeepSeek API Key", text: $apiKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        Picker("Model", selection: $modelName) {
                            Text("deepseek-chat").tag("deepseek-chat")
                            Text("deepseek-reasoner").tag("deepseek-reasoner")
                        }
                    } header: {
                        Text("DeepSeek")
                    } footer: {
                        Text("Chat is fast general-purpose. Reasoner enables chain-of-thought thinking.")
                    }
                } else {
                    Section {
                        SecureField("Gemini API Key", text: $geminiApiKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        Picker("Model", selection: $modelName) {
                            Text("gemini-3-flash-preview").tag("gemini-3-flash-preview")
                            Text("gemini-2.5-flash").tag("gemini-2.5-flash")
                            Text("gemini-3-pro-preview (paid)").tag("gemini-3-pro-preview")
                            Text("gemini-2.5-pro (paid)").tag("gemini-2.5-pro")
                        }
                    } header: {
                        Text("Gemini")
                    } footer: {
                        Text("Flash models are free tier. Pro models require a paid API key.")
                    }
                }

                Section {
                    TextEditor(text: $systemPrompt)
                        .frame(minHeight: 200)
                } header: {
                    HStack {
                        Text("System Prompt")
                        Spacer()
                        Button("Reset Default") {
                            systemPrompt = Self.defaultPrompt
                        }
                        .font(.caption)
                        .foregroundColor(.indigo)
                    }
                } footer: {
                    Text("Instructions for how the provider processes your transcription.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(.indigo)
                }
            }
            .onAppear {
                if systemPrompt.isEmpty {
                    systemPrompt = Self.defaultPrompt
                }
            }
        }
    }
}

#Preview {
    SettingsView()
        .preferredColorScheme(.dark)
}
