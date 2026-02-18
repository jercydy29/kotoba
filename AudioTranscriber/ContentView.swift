import SwiftUI
import UIKit

struct ContentView: View {
    @ObservedObject private var speechRecognizer = SpeechRecognizer.shared
    @StateObject private var deepSeek = DeepSeekService()
    @ObservedObject private var recentPhrases = RecentPhraseStore.shared
    @State private var showSettings = false
    @State private var dragOffset: CGFloat = 0
    @State private var cancelled = false
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: Double = 0.6
    @State private var hasTriggeredCancelHaptic = false
    @State private var showKeyboardInput = false
    @State private var keyboardText = ""
    @FocusState private var isKeyboardFocused: Bool

    private let cancelThreshold: CGFloat = -80

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
            // Recent phrases
            if recentPhrases.phrases.isEmpty {
                Spacer()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Recent", systemImage: "clock.arrow.circlepath")
                            .font(.custom("FiraCode-Bold", size: 11))
                            .foregroundColor(.secondary)

                        Spacer()

                        Button {
                            recentPhrases.clear()
                        } label: {
                            Text("Clear")
                                .font(.custom("FiraCode-Regular", size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 4)

                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(recentPhrases.phrases) { phrase in
                                Button {
                                    speechRecognizer.transcribedText = phrase.sourceText
                                    Task {
                                        await deepSeek.translate(text: phrase.sourceText)
                                    }
                                } label: {
                                    HStack {
                                        Text(phrase.sourceText)
                                            .font(.custom("FiraCode-Regular", size: 13))
                                            .foregroundColor(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        Spacer()

                                        Image(systemName: "arrow.right.circle")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(.ultraThinMaterial)
                                    .cornerRadius(10)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 8)
            }

            // Transcribe section
            VStack(alignment: .leading, spacing: 6) {
                Label(showKeyboardInput ? "Type to translate" : "Transcribe",
                      systemImage: showKeyboardInput ? "keyboard" : "waveform")
                    .font(.custom("FiraCode-Bold", size: 11))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)

                if showKeyboardInput {
                    TextField("Type to translate...", text: $keyboardText)
                        .font(.custom("FiraCode-Regular", size: 14))
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.ultraThinMaterial)
                        .cornerRadius(12)
                        .focused($isKeyboardFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            isKeyboardFocused = false
                            showKeyboardInput = false
                            let trimmed = keyboardText.trimmingCharacters(in: .whitespaces)
                            guard !trimmed.isEmpty else { return }
                            speechRecognizer.transcribedText = keyboardText
                            recentPhrases.add(trimmed)
                            Task {
                                await deepSeek.translate(text: keyboardText)
                            }
                        }
                        .onChange(of: isKeyboardFocused) { focused in
                            if focused && !speechRecognizer.transcribedText.isEmpty {
                                keyboardText = ""
                                speechRecognizer.transcribedText = ""
                                deepSeek.translatedText = ""
                            }
                        }
                } else {
                    Text(speechRecognizer.transcribedText.isEmpty
                         ? "Hold the button and start speaking..."
                         : speechRecognizer.transcribedText)
                        .font(.custom("FiraCode-Regular", size: 14))
                        .foregroundColor(speechRecognizer.transcribedText.isEmpty ? .secondary.opacity(0.6) : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(.ultraThinMaterial)
                        .cornerRadius(12)
                }
            }

            // Translate section
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Translate", systemImage: "textformat")
                        .font(.custom("FiraCode-Bold", size: 11))
                        .foregroundColor(.secondary)

                    if deepSeek.isTranslating {
                        ProgressView()
                            .scaleEffect(0.7)
                    }

                    Spacer()

                    // Copy button
                    if !deepSeek.translatedText.isEmpty {
                        Button {
                            UIPasteboard.general.string = deepSeek.translatedText
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 4)

                if deepSeek.translatedText.isEmpty {
                    Text(translateDisplayText)
                        .font(.custom("FiraCode-Regular", size: 15))
                        .foregroundColor(.secondary.opacity(0.6))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(.ultraThinMaterial)
                        .cornerRadius(16)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(parsedSections, id: \.title) { section in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(section.title)
                                        .font(.custom("FiraCode-Bold", size: 11))
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = section.content
                                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Text(section.content)
                                    .font(.custom("FiraCode-Regular", size: 15))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(16)
                }
            }

            if let error = speechRecognizer.errorMessage ?? deepSeek.errorMessage {
                Text(error)
                    .font(.custom("FiraCode-Regular", size: 11))
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }
                } // end inner VStack
                .padding()
            } // end ScrollView

            // Bottom bar
            HStack {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.secondary)
                        .frame(width: 48, height: 48)
                }

                Spacer()

                // Mic button
                ZStack {
                    // Cancel indicator
                    if speechRecognizer.isRecording {
                        VStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: isCancelling ? 40 : 28))
                                .foregroundColor(isCancelling ? .red : .secondary)
                                .scaleEffect(isCancelling ? 1.1 : 1.0)
                                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isCancelling)
                            Text("Cancel")
                                .font(.custom("FiraCode-Regular", size: 10))
                                .foregroundColor(isCancelling ? .red : .secondary)
                        }
                        .offset(y: -80)
                        .opacity(dragOffset < -20 ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: dragOffset)
                    }

                    // Pulse ring
                    if speechRecognizer.isRecording && !isCancelling {
                        Circle()
                            .stroke(Color.red.opacity(pulseOpacity), lineWidth: 3)
                            .frame(width: 80, height: 80)
                            .scaleEffect(pulseScale)
                            .onAppear {
                                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                                    pulseScale = 1.4
                                    pulseOpacity = 0.0
                                }
                            }
                            .onDisappear {
                                pulseScale = 1.0
                                pulseOpacity = 0.6
                            }
                    }

                    // Button circle
                    Circle()
                        .fill(micButtonFill)
                        .frame(width: 80, height: 80)
                        .scaleEffect(speechRecognizer.isRecording ? 1.15 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: speechRecognizer.isRecording)

                    // Progressive red background tint approaching cancel
                    if speechRecognizer.isRecording && dragOffset < -20 {
                        Circle()
                            .fill(Color.red.opacity(cancelProgress * 0.3))
                            .frame(width: 80, height: 80)
                            .scaleEffect(speechRecognizer.isRecording ? 1.15 : 1.0)
                    }

                    // Icon / waveform bars
                    if speechRecognizer.isRecording && !isCancelling {
                        WaveformBars()
                    } else {
                        Image(systemName: isCancelling ? "xmark" : "mic.fill")
                            .font(.system(size: 32))
                            .foregroundColor(.white)
                    }
                }
                .offset(y: speechRecognizer.isRecording ? max(dragOffset * 0.3, -30) : 0)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !speechRecognizer.isRecording {
                                cancelled = false
                                hasTriggeredCancelHaptic = false
                                // Haptic on record start
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                Task {
                                    await speechRecognizer.startRecording()
                                }
                            }
                            dragOffset = value.translation.height

                            // Haptic at cancel threshold crossing
                            if isCancelling && !hasTriggeredCancelHaptic {
                                hasTriggeredCancelHaptic = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            } else if !isCancelling {
                                hasTriggeredCancelHaptic = false
                            }
                        }
                        .onEnded { _ in
                            if speechRecognizer.isRecording {
                                if isCancelling {
                                    cancelled = true
                                    speechRecognizer.cancelRecording()
                                    speechRecognizer.transcribedText = ""
                                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                                } else {
                                    speechRecognizer.stopRecording()
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                }
                            }
                            dragOffset = 0
                        }
                )

                Spacer()

                Button {
                    showKeyboardInput.toggle()
                    if showKeyboardInput {
                        keyboardText = ""
                        speechRecognizer.transcribedText = ""
                        deepSeek.translatedText = ""
                        isKeyboardFocused = true
                    } else {
                        isKeyboardFocused = false
                    }
                } label: {
                    Image(systemName: "keyboard")
                        .font(.system(size: 20))
                        .foregroundColor(showKeyboardInput ? .indigo : .secondary)
                        .frame(width: 48, height: 48)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .onChange(of: speechRecognizer.isFinalizing) { newValue in
            if !newValue && !cancelled && !speechRecognizer.transcribedText.isEmpty {
                let text = speechRecognizer.transcribedText
                recentPhrases.add(text)
                Task {
                    await deepSeek.translate(text: text)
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
        .onChange(of: speechRecognizer.shouldAutoStop) { newValue in
            if newValue {
                speechRecognizer.shouldAutoStop = false
                Task {
                    await speechRecognizer.stopRecording()
                }
            }
        }
    }

    private var isCancelling: Bool {
        dragOffset < cancelThreshold
    }

    private var cancelProgress: Double {
        guard dragOffset < -20 else { return 0 }
        return min(Double(abs(dragOffset + 20)) / Double(abs(cancelThreshold + 20)), 1.0)
    }

    private var micButtonFill: some ShapeStyle {
        if isCancelling {
            return AnyShapeStyle(Color.gray)
        } else if speechRecognizer.isRecording {
            return AnyShapeStyle(Color.red)
        } else {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [.indigo, .blue],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    private var parsedSections: [TranslationSection] {
        let text = deepSeek.translatedText
        let markers = ["✓ Corrected English:", "🇯🇵 Japanese:", "📖 How to Read:"]
        var sections: [TranslationSection] = []

        for (i, marker) in markers.enumerated() {
            guard let startRange = text.range(of: marker) else { continue }
            let contentStart = startRange.upperBound
            let contentEnd: String.Index
            if i + 1 < markers.count, let nextRange = text.range(of: markers[i + 1]) {
                contentEnd = nextRange.lowerBound
            } else {
                contentEnd = text.endIndex
            }
            let content = text[contentStart..<contentEnd].trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty {
                sections.append(TranslationSection(title: marker, content: content))
            }
        }

        // Fallback: if no markers found, show as single section
        if sections.isEmpty && !text.isEmpty {
            sections.append(TranslationSection(title: "Translation", content: text.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        return sections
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

// MARK: - Translation Section

struct TranslationSection: Identifiable {
    let title: String
    let content: String
    var id: String { title }
}

// MARK: - Waveform Bars

struct WaveformBars: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white)
                    .frame(width: 4, height: animating ? barHeight(for: index) : 8)
                    .animation(
                        .easeInOut(duration: barDuration(for: index))
                            .repeatForever(autoreverses: true),
                        value: animating
                    )
            }
        }
        .onAppear { animating = true }
    }

    private func barHeight(for index: Int) -> CGFloat {
        switch index {
        case 0: return 20
        case 1: return 28
        case 2: return 16
        default: return 20
        }
    }

    private func barDuration(for index: Int) -> Double {
        switch index {
        case 0: return 0.5
        case 1: return 0.4
        case 2: return 0.6
        default: return 0.5
        }
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
