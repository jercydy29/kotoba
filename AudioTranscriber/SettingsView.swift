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

    static let vocabularyPrompt = """

    📝 Vocabulary:
    [List the key words from the Japanese translation that a learner should know. Format each as: word (reading) — English meaning.]
    """

    @AppStorage("provider") private var provider = "deepseek"
    @AppStorage("apiKey") private var apiKey = ""
    @AppStorage("geminiApiKey") private var geminiApiKey = ""
    @AppStorage("openaiApiKey") private var openaiApiKey = ""
    @AppStorage("modelName") private var modelName = "deepseek-chat"
    @AppStorage("systemPrompt") private var systemPrompt = ""
    @AppStorage("isSubscribed") private var isSubscribed = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.vermillion, .deepVermillion],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Transcriber")
                                .font(.system(size: 18, weight: .bold))
                            Text("Speech to Japanese Translation")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                Section {
                    Picker("Provider", selection: $provider) {
                        Label("DeepSeek", systemImage: "brain")
                            .tag("deepseek")
                        Label("Gemini", systemImage: "sparkles")
                            .tag("gemini")
                        Label("OpenAI", systemImage: "atom")
                            .tag("openai")
                    }
                    .onChange(of: provider) { newValue in
                        if newValue == "deepseek" && !["deepseek-chat", "deepseek-reasoner"].contains(modelName) {
                            modelName = "deepseek-chat"
                        } else if newValue == "gemini" && !modelName.hasPrefix("gemini") {
                            modelName = "gemini-3-flash-preview"
                        } else if newValue == "openai" && modelName != "gpt-5.4" {
                            modelName = "gpt-5.4"
                        }
                    }
                } header: {
                    Label("AI Provider", systemImage: "cpu")
                }

                if provider == "deepseek" {
                    Section {
                        SecureField("API Key", text: $apiKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        Picker("Model", selection: $modelName) {
                            Text("deepseek-chat").tag("deepseek-chat")
                            Text("deepseek-reasoner").tag("deepseek-reasoner")
                        }
                    } header: {
                        Label("DeepSeek", systemImage: "brain")
                    } footer: {
                        Text("Chat is fast general-purpose. Reasoner enables chain-of-thought thinking.")
                    }
                } else if provider == "gemini" {
                    Section {
                        SecureField("API Key", text: $geminiApiKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        Picker("Model", selection: $modelName) {
                            Text("gemini-3-flash-preview").tag("gemini-3-flash-preview")
                            Text("gemini-2.5-flash").tag("gemini-2.5-flash")
                            Text("gemini-3-pro-preview (paid)").tag("gemini-3-pro-preview")
                            Text("gemini-2.5-pro (paid)").tag("gemini-2.5-pro")
                        }
                    } header: {
                        Label("Gemini", systemImage: "sparkles")
                    } footer: {
                        Text("Flash models are free tier. Pro models require a paid API key.")
                    }
                } else {
                    Section {
                        SecureField("API Key", text: $openaiApiKey)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        Picker("Model", selection: $modelName) {
                            Text("gpt-5.4").tag("gpt-5.4")
                        }
                    } header: {
                        Label("OpenAI", systemImage: "atom")
                    } footer: {
                        Text("GPT-5.4 is OpenAI's latest flagship model with 1M token context.")
                    }
                }

                Section {
                    Toggle("Vocabulary", isOn: $isSubscribed)
                } header: {
                    Label("Subscription", systemImage: "star.fill")
                } footer: {
                    Text("Shows key vocabulary from translations. Will be locked behind subscription later.")
                }

                Section {
                    TextEditor(text: $systemPrompt)
                        .font(.system(size: 13))
                        .frame(minHeight: 200)
                } header: {
                    HStack {
                        Label("System Prompt", systemImage: "text.quote")
                        Spacer()
                        Button("Reset Default") {
                            systemPrompt = Self.defaultPrompt
                        }
                        .font(.caption)
                        .foregroundColor(.vermillion)
                    }
                } footer: {
                    Text("Instructions for how the provider processes your transcription.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .tint(.vermillion)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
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
