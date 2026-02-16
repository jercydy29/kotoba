import SwiftUI

struct ContentView: View {
    @ObservedObject private var speechRecognizer = SpeechRecognizer.shared
    @StateObject private var deepSeek = DeepSeekService()
    @State private var showSettings = false
    @State private var dragOffset: CGFloat = 0
    @State private var cancelled = false

    private let cancelThreshold: CGFloat = -80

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
                    // Cancel X that appears above when swiping up
                    if speechRecognizer.isRecording {
                        VStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: isCancelling ? 40 : 28))
                                .foregroundColor(isCancelling ? .red : .secondary)
                            Text("Cancel")
                                .font(.caption2)
                                .foregroundColor(isCancelling ? .red : .secondary)
                        }
                        .offset(y: -80)
                        .opacity(dragOffset < -20 ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: dragOffset)
                    }

                    // Mic button
                    Circle()
                        .fill(isCancelling ? Color.gray : (speechRecognizer.isRecording ? Color.red : Color.blue))
                        .frame(width: 80, height: 80)
                        .scaleEffect(speechRecognizer.isRecording ? 1.15 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: speechRecognizer.isRecording)

                    Image(systemName: isCancelling ? "xmark" : "mic.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.white)
                }
                .offset(y: speechRecognizer.isRecording ? max(dragOffset * 0.3, -30) : 0)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !speechRecognizer.isRecording {
                                cancelled = false
                                Task {
                                    await speechRecognizer.startRecording()
                                }
                            }
                            dragOffset = value.translation.height
                        }
                        .onEnded { _ in
                            if speechRecognizer.isRecording {
                                if isCancelling {
                                    cancelled = true
                                    speechRecognizer.cancelRecording()
                                    speechRecognizer.transcribedText = ""
                                } else {
                                    speechRecognizer.stopRecording()
                                }
                            }
                            dragOffset = 0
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
        .onChange(of: speechRecognizer.isFinalizing) { newValue in
            if !newValue && !cancelled && !speechRecognizer.transcribedText.isEmpty {
                Task {
                    await deepSeek.translate(text: speechRecognizer.transcribedText)
                }
            }
        }
        .onChange(of: speechRecognizer.shouldAutoRecord) { newValue in
            if newValue {
                speechRecognizer.shouldAutoRecord = false
                cancelled = false
                Task {
                    await speechRecognizer.startRecording()
                }
            }
        }
    }

    private var isCancelling: Bool {
        dragOffset < cancelThreshold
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
