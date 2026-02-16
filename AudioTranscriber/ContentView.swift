import SwiftUI

struct ContentView: View {
    @StateObject private var speechRecognizer = SpeechRecognizer()
    @StateObject private var deepSeek = DeepSeekService()
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 12) {
            // Transcribe section — compact at top
            VStack(alignment: .leading, spacing: 4) {
                Text("Transcribe")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)

                ScrollView {
                    Text(speechRecognizer.transcribedText.isEmpty
                         ? "Hold the button and start speaking..."
                         : speechRecognizer.transcribedText)
                        .font(.subheadline)
                        .foregroundColor(speechRecognizer.transcribedText.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                }
                .frame(maxHeight: 80)
                .background(Color(.systemGray6))
                .cornerRadius(12)
            }

            // Translate section — takes most space
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Translate")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if deepSeek.isTranslating {
                        ProgressView()
                            .scaleEffect(0.7)
                    }
                }
                .padding(.horizontal)

                ScrollView {
                    Text(translateDisplayText)
                        .font(.body)
                        .foregroundColor(deepSeek.translatedText.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .frame(maxHeight: .infinity)
                .background(Color(.systemGray6))
                .cornerRadius(16)
            }
            .frame(maxHeight: .infinity)

            if let error = speechRecognizer.errorMessage ?? deepSeek.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }

            HStack {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.secondary)
                        .frame(width: 48, height: 48)
                }

                Spacer()

                ZStack {
                    Circle()
                        .fill(speechRecognizer.isRecording ? Color.red : Color.blue)
                        .frame(width: 80, height: 80)
                        .scaleEffect(speechRecognizer.isRecording ? 1.15 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: speechRecognizer.isRecording)

                    Image(systemName: speechRecognizer.isRecording ? "mic.fill" : "mic.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.white)
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !speechRecognizer.isRecording {
                                Task {
                                    await speechRecognizer.startRecording()
                                }
                            }
                        }
                        .onEnded { _ in
                            if speechRecognizer.isRecording {
                                speechRecognizer.stopRecording()
                            }
                        }
                )

                Spacer()

                Color.clear
                    .frame(width: 48, height: 48)
            }
            .padding(.bottom, 24)
        }
        .padding()
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onChange(of: speechRecognizer.isRecording) { newValue in
            if !newValue && !speechRecognizer.transcribedText.isEmpty {
                Task {
                    await deepSeek.translate(text: speechRecognizer.transcribedText)
                }
            }
        }
    }

    private var translateDisplayText: String {
        if deepSeek.isTranslating {
            return "Translating..."
        } else if deepSeek.translatedText.isEmpty {
            return "Translation will appear here..."
        } else {
            return deepSeek.translatedText
        }
    }
}

#Preview {
    ContentView()
}
