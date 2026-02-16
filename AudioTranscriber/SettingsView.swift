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

    @AppStorage("apiKey") private var apiKey = ""
    @AppStorage("modelName") private var modelName = "deepseek-chat"
    @AppStorage("systemPrompt") private var systemPrompt = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section {
                    SecureField("API Key", text: $apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                    Picker("Model", selection: $modelName) {
                        Text("deepseek-chat").tag("deepseek-chat")
                        Text("deepseek-reasoner").tag("deepseek-reasoner")
                    }
                } header: {
                    Text("Provider")
                } footer: {
                    Text("Chat is fast general-purpose. Reasoner enables chain-of-thought thinking.")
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
                    Text("Instructions for how DeepSeek processes your transcription.")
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
