import SwiftUI
import UIKit

struct ContentView: View {
    private struct TranslationCacheKey: Hashable {
        let text: String
        let context: String
        let sourceLanguage: String
        let showVocabulary: Bool
    }

    @StateObject private var speechRecognizer = SpeechRecognizer.shared
    @StateObject private var translationService = TranslationService()
    @StateObject private var recentPhrases = RecentPhraseStore.shared
    @StateObject private var favorites = FavoritesStore.shared
    @State private var showSettings = false
    @State private var showFavorites = false
    @State private var heartScale: [String: CGFloat] = [:]
    @State private var showCompletionCheck = false
    @State private var dragOffset: CGSize = .zero
    @State private var cancelled = false
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: Double = 0.6
    @State private var hasTriggeredCancelHaptic = false
    @State private var copiedId: String?
    @FocusState private var isTranscriptionFocused: Bool
    @State private var translationContext = ""
    @State private var appliedCustomContext = ""
    @State private var isRestoringRecentPhrase = false
    @FocusState private var isContextFocused: Bool
    @State private var contextRetranslationTask: Task<Void, Never>?
    @State private var translationCache: [TranslationCacheKey: String] = [:]
    @AppStorage("selectedContextTag") private var selectedContextTag = ""
    @AppStorage("isSubscribed") private var isSubscribed = false
    @AppStorage("translationCount") private var translationCount = 0
    private let freeTranslationLimit = 5
    @AppStorage("selectedLanguage") private var selectedLanguageRaw = SupportedLanguage.english.rawValue
    @State private var showLanguagePicker = false
    @State private var showPaywall = false
    @State private var selectedVocabWord: String?
    @State private var selectedVocabReading: String?
    @State private var showWordDetail = false
    private let transcriptionScrollID = "transcription-card"

    private var selectedLanguage: SupportedLanguage {
        SupportedLanguage(rawValue: selectedLanguageRaw) ?? .english
    }

    private var canTranslate: Bool {
        isSubscribed || translationCount < freeTranslationLimit
    }

    private var freeUsesRemaining: Int {
        max(freeTranslationLimit - translationCount, 0)
    }

    private let contextTags = [
        "Formal", "Casual", "Kansai-ben", "Gen Z slang", "Work/バイト", "Restaurant"
    ]
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true

    @Environment(\.colorScheme) private var colorScheme

    private var cardMaterial: AnyShapeStyle {
        colorScheme == .dark ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(.secondarySystemGroupedBackground))
    }

    private let cancelThreshold: CGFloat = 80
    private let maxDragRadius: CGFloat = 90
    var body: some View {
        ZStack {
            backgroundGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollViewReader { scrollProxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            if !recentPhrases.phrases.isEmpty {
                                recentChips
                            }

                            contextCard

                            sourceCard
                                .id(transcriptionScrollID)

                            translationCards

                            if let error = speechRecognizer.errorMessage ?? translationService.errorMessage {
                                errorBanner(error)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 180)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: isTranscriptionFocused) { isFocused in
                        guard isFocused else { return }
                        revealTranscriptionCard(with: scrollProxy)
                    }
                }
            }

            VStack {
                Spacer()
                bottomBar
            }
        }
        .onTapGesture {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showFavorites) {
            FavoritesView()
        }
        .sheet(isPresented: $showLanguagePicker) {
            LanguagePickerView(selectedLanguage: $selectedLanguageRaw)
        }
        .fullScreenCover(isPresented: $showPaywall) {
            PaywallView()
        }
        .overlay {
            if showWordDetail, let word = selectedVocabWord, let reading = selectedVocabReading {
                WordDetailView(initialWord: word, initialReading: reading, isPresented: $showWordDetail)
                    .ignoresSafeArea()
            }
        }
        .onChange(of: speechRecognizer.isFinalizing) { newValue in
            if !newValue && !cancelled && !speechRecognizer.transcribedText.isEmpty {
                requestTranslation(for: speechRecognizer.transcribedText, consumeUsage: true, resetOutput: true)
            }
        }
        .onChange(of: speechRecognizer.shouldAutoRecord) { newValue in
            if newValue {
                speechRecognizer.shouldAutoRecord = false
                cancelled = false
                Task { await speechRecognizer.startRecording() }
            }
        }
        .onChange(of: speechRecognizer.shouldAutoStop) { newValue in
            if newValue {
                speechRecognizer.shouldAutoStop = false
                Task { await speechRecognizer.stopRecording() }
            }
        }
        .onChange(of: translationService.isTranslating) { isTranslating in
            if !isTranslating && !translationService.translatedText.isEmpty {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                    showCompletionCheck = true
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    withAnimation(.easeOut(duration: 0.3)) {
                        showCompletionCheck = false
                    }
                }
            }
        }
        .onChange(of: selectedLanguageRaw) { newValue in
            speechRecognizer.currentLocale = newValue
        }
        .onAppear {
            speechRecognizer.currentLocale = selectedLanguageRaw
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        Group {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.09, green: 0.07, blue: 0.06),
                        Color(red: 0.06, green: 0.05, blue: 0.04),
                        Color(red: 0.04, green: 0.03, blue: 0.03)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                Color(.systemGroupedBackground)
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Kotoba")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [.white, Color(white: 0.72)]
                                : [Color(white: 0.1), Color(white: 0.3)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                Text("SPEAK  ·  TRANSLATE  ·  LEARN")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(3)
                    .foregroundColor(.vermillion.opacity(0.7))
            }
            Spacer()
            if !isSubscribed {
                Button {
                    showPaywall = true
                } label: {
                    HStack(spacing: 4) {
                        Text("\(freeUsesRemaining)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(freeUsesRemaining <= 1 ? .red : .vermillion)
                        Text("free")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(cardMaterial, in: Capsule())
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Recent Phrases

    private var recentChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Recent", systemImage: "clock.arrow.circlepath")
                Spacer()
                Button {
                    clearRecentHistoryAndUI()
                } label: {
                    Text("Clear")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.7))
                }
            }
            .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recentPhrases.phrases) { phrase in
                        Button {
                            restoreRecentPhrase(phrase)
                        } label: {
                            Text(phrase.sourceText)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(cardMaterial, in: Capsule())
                        }
                    }
                }
            }
        }
    }

    // MARK: - Context Card

    private var contextCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Context / Tone", systemImage: "text.quote")
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

            FlowLayout(spacing: 8) {
                ForEach(contextTags, id: \.self) { tag in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                            if selectedContextTag == tag {
                                selectedContextTag = ""
                            } else {
                                selectedContextTag = tag
                                translationContext = ""
                                appliedCustomContext = ""
                            }
                        }
                        triggerContextRetranslation(immediate: true)
                    } label: {
                        Text(tag)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(selectedContextTag == tag ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                selectedContextTag == tag
                                    ? AnyShapeStyle(LinearGradient(
                                        colors: [.vermillion, .deepVermillion],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing))
                                    : cardMaterial,
                                in: Capsule()
                            )
                    }
                }
            }

            if let appliedContextSummary {
                HStack(spacing: 6) {
                    Text("Applied")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(appliedContextSummary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.vermillion.opacity(0.9))
                }
                .padding(.horizontal, 4)
            } else {
                Text("Applied: Neutral / default")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.8))
                    .padding(.horizontal, 4)
            }

            HStack(spacing: 8) {
                ZStack(alignment: .trailing) {
                    TextField("Add extra context...", text: $translationContext)
                        .font(.system(size: 14))
                        .padding(12)
                        .padding(.trailing, translationContext.isEmpty ? 0 : 28)
                        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .submitLabel(.done)
                        .focused($isContextFocused)
                        .onSubmit {
                            isContextFocused = false
                            applyCustomContext()
                        }

                    if !translationContext.isEmpty {
                        Button {
                            translationContext = ""
                            appliedCustomContext = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                        .padding(.trailing, 10)
                    }
                }

                Button {
                    isContextFocused = false
                    applyCustomContext()
                } label: {
                    Text("Set")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            LinearGradient(
                                colors: [.vermillion, .deepVermillion],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                }
            }
        }
    }

    // MARK: - Source Card

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                sectionHeader("Transcription", systemImage: "waveform")

                if speechRecognizer.isRecording {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.red)
                            .frame(width: 6, height: 6)
                        Text("Recording")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.red)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }

                Spacer()
            }
            .padding(.horizontal, 4)
            .overlay(alignment: .trailing) {
                sourceLanguageSelector
            }
            .animation(.easeInOut(duration: 0.2), value: speechRecognizer.isRecording)

            ZStack(alignment: .trailing) {
                TextField("Tap to type or hold mic to speak...", text: $speechRecognizer.transcribedText, axis: .vertical)
                    .font(.custom("FiraCode-Regular", size: 15))
                    .focused($isTranscriptionFocused)
                    .lineLimit(1...6)
                    .onChange(of: speechRecognizer.transcribedText) { newValue in
                        if newValue.contains("\n") {
                            speechRecognizer.transcribedText = newValue.replacingOccurrences(of: "\n", with: "")
                            isTranscriptionFocused = false
                            let text = speechRecognizer.transcribedText.trimmingCharacters(in: .whitespaces)
                            guard !text.isEmpty else { return }
                            requestTranslation(for: text, consumeUsage: true, resetOutput: true)
                        }
                    }
                    .padding(16)
                    .padding(.trailing, !speechRecognizer.transcribedText.isEmpty ? 28 : 0)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .background(cardMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(speechRecognizer.isRecording
                                    ? Color.red.opacity(0.4)
                                    : isTranscriptionFocused ? Color.vermillion.opacity(0.5) : Color.clear,
                                    lineWidth: 1.5)
                    )
                    .animation(.easeInOut(duration: 0.3), value: speechRecognizer.isRecording)
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                    .onTapGesture {
                        isTranscriptionFocused = true
                    }

                if !speechRecognizer.transcribedText.isEmpty && !speechRecognizer.isRecording {
                    Button {
                        if translationService.isTranslating {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                translationService.cancelTranslation()
                            }
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                speechRecognizer.transcribedText = ""
                                translationService.translatedText = ""
                                isTranscriptionFocused = false
                            }
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(translationService.isTranslating ? .red.opacity(0.7) : .secondary.opacity(0.6))
                    }
                    .padding(.trailing, 14)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .onTapGesture {
                isTranscriptionFocused = true
            }

        }
    }

    // MARK: - Translation Cards

    private var translationCards: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Translation", systemImage: "translate")

                if translationService.isTranslating {
                    ProgressView()
                        .scaleEffect(0.6)
                        .tint(.secondary)
                } else if showCompletionCheck {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.green)
                        .transition(.scale.combined(with: .opacity))
                }

                Spacer()

                if !translationService.translatedText.isEmpty {
                    copyButton(text: translationService.translatedText, id: "all")

                    Button {
                        guard isSubscribed else {
                            showPaywall = true
                            return
                        }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                            favorites.toggleTranslation(
                                sourceText: speechRecognizer.transcribedText,
                                translatedText: translationService.translatedText
                            )
                            heartScale["translation"] = 1.3
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                                heartScale["translation"] = 1.0
                            }
                        }
                    } label: {
                        Image(systemName: favorites.isTranslationSaved(sourceText: speechRecognizer.transcribedText) ? "heart.fill" : "heart")
                            .font(.system(size: 13))
                            .foregroundColor(favorites.isTranslationSaved(sourceText: speechRecognizer.transcribedText) ? .vermillion : .secondary)
                            .scaleEffect(heartScale["translation"] ?? 1.0)
                    }
                }
            }
            .padding(.horizontal, 4)

            if translationService.translatedText.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(.secondary.opacity(0.25))
                    Text(translationService.isTranslating
                         ? "Translating..."
                         : "Translation will appear here")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.35))
                }
                .frame(maxWidth: .infinity, minHeight: 120)
                .background(cardMaterial, in: RoundedRectangle(cornerRadius: 16))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filteredSections.enumerated()), id: \.element.id) { index, section in
                        if index > 0 {
                            Divider()
                                .padding(.horizontal, 18)
                                .opacity(0.18)
                        }

                        translationCard(for: section, index: index)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .background(cardMaterial, in: RoundedRectangle(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.06)
                                : Color.black.opacity(0.05),
                            lineWidth: 1
                        )
                )
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: translationService.translatedText)
            }
        }
    }

    private func translationCard(for section: TranslationSection, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.kind.eyebrow)
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.3)
                        .foregroundColor(.secondary)

                    Text(section.kind.displayTitle)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                }

                Spacer()

                copyButton(text: section.content, id: section.id)
            }

            if section.kind == .vocabulary {
                vocabularyList(from: section.content)
            } else {
                Text(section.content)
                    .font(section.kind.bodyFont)
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(section.kind.lineSpacing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
    }

    private func vocabularyList(from content: String) -> some View {
        let entries = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if index > 0 {
                    Divider().opacity(0.15).padding(.vertical, 6)
                }
                vocabularyRow(entry, index: index)
            }
        }
    }

    private func vocabularyRow(_ entry: String, index: Int) -> some View {
        let parsed = parseVocabEntry(entry)
        let heartKey = "\(parsed.word)_\(parsed.reading)_\(index)"

        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            // Tappable word area
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(parsed.word)
                    .font(.custom("FiraCode-Bold", size: 16))
                    .foregroundColor(.primary)

                if !parsed.reading.isEmpty {
                    Text("  \(parsed.reading)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if !parsed.meaning.isEmpty {
                    Text(parsed.meaning)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.vermillion.opacity(0.8))
                        .multilineTextAlignment(.trailing)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                selectedVocabWord = parsed.word
                selectedVocabReading = parsed.reading
                showWordDetail = true
            }

            // Heart button
            Button {
                guard isSubscribed else {
                    showPaywall = true
                    return
                }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                    favorites.toggleWord(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
                    heartScale[heartKey] = 1.3
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                        heartScale[heartKey] = 1.0
                    }
                }
            } label: {
                Image(systemName: favorites.isWordSaved(word: parsed.word, reading: parsed.reading) ? "heart.fill" : "heart")
                    .font(.system(size: 12))
                    .foregroundColor(favorites.isWordSaved(word: parsed.word, reading: parsed.reading) ? .vermillion : .secondary.opacity(0.5))
                    .scaleEffect(heartScale[heartKey] ?? 1.0)
            }
            .padding(.leading, 8)
        }
    }

    private func parseVocabEntry(_ entry: String) -> (word: String, reading: String, meaning: String) {
        var cleaned = entry
        // Strip leading bullet/dash markers
        if let first = cleaned.first, "•-–—*·".contains(first) {
            cleaned = String(cleaned.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        // Try to split on " — " or " - " for meaning
        var word = cleaned
        var reading = ""
        var meaning = ""

        for separator in [" — ", " – ", " - "] {
            if let range = cleaned.range(of: separator) {
                word = String(cleaned[cleaned.startIndex..<range.lowerBound])
                meaning = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        // Extract (reading) from word part
        if let parenStart = word.range(of: "("),
           let parenEnd = word.range(of: ")", range: parenStart.upperBound..<word.endIndex) {
            reading = String(word[parenStart.upperBound..<parenEnd.lowerBound])
            word = String(word[word.startIndex..<parenStart.lowerBound]).trimmingCharacters(in: .whitespaces)
        }

        return (word, reading, meaning)
    }

    // MARK: - Copy Button

    private func revealTranscriptionCard(with scrollProxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.25)) {
            scrollProxy.scrollTo(transcriptionScrollID, anchor: .top)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard isTranscriptionFocused else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                scrollProxy.scrollTo(transcriptionScrollID, anchor: .top)
            }
        }
    }

    private func clearRecentHistoryAndUI() {
        contextRetranslationTask?.cancel()
        translationService.cancelTranslation()
        translationCache.removeAll()
        speechRecognizer.transcribedText = ""
        speechRecognizer.errorMessage = nil
        translationContext = ""
        appliedCustomContext = ""
        selectedContextTag = ""
        copiedId = nil
        showCompletionCheck = false
        isTranscriptionFocused = false
        isContextFocused = false

        withAnimation(.easeOut(duration: 0.25)) {
            recentPhrases.clear()
        }
    }

    private func requestTranslation(for text: String, consumeUsage: Bool, resetOutput: Bool) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        let contextTag = effectiveContextTag
        let customContext = effectiveCustomContext
        let context = composedTranslationContext(contextTag: contextTag, customContext: customContext)
        let showVocabulary = isSubscribed
        let sourceLanguage = selectedLanguageRaw
        let cacheKey = TranslationCacheKey(
            text: trimmedText,
            context: context,
            sourceLanguage: sourceLanguage,
            showVocabulary: showVocabulary
        )

        if let cachedTranslation = translationCache[cacheKey] {
            contextRetranslationTask?.cancel()
            translationService.cancelTranslation(clearOutput: false)
            translationService.translatedText = cachedTranslation
            translationService.errorMessage = nil
            recentPhrases.add(
                trimmedText,
                translatedText: cachedTranslation,
                contextTag: contextTag,
                customContext: customContext
            )
            return
        }

        guard canTranslate || !consumeUsage else {
            showPaywall = true
            return
        }

        if consumeUsage && !isSubscribed {
            translationCount += 1
        }

        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: resetOutput)
        translationService.currentTask = Task { @MainActor in
            await translationService.translate(
                text: trimmedText,
                context: context,
                showVocabulary: showVocabulary,
                sourceLanguage: sourceLanguage,
                resetOutput: resetOutput
            )

            guard !Task.isCancelled else { return }
            guard translationService.errorMessage == nil else { return }
            guard !translationService.translatedText.isEmpty else { return }

            translationCache[cacheKey] = translationService.translatedText

            recentPhrases.add(
                trimmedText,
                translatedText: translationService.translatedText,
                contextTag: contextTag,
                customContext: customContext
            )
        }
    }

    private func restoreRecentPhrase(_ phrase: RecentPhrase) {
        isRestoringRecentPhrase = true
        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: false)
        speechRecognizer.transcribedText = phrase.sourceText
        translationService.translatedText = phrase.translatedText
        translationService.errorMessage = nil
        let restoredCustomContext = phrase.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if restoredCustomContext.isEmpty {
            selectedContextTag = phrase.contextTag ?? ""
            translationContext = ""
            appliedCustomContext = ""
        } else {
            selectedContextTag = ""
            translationContext = restoredCustomContext
            appliedCustomContext = restoredCustomContext
        }
        cacheCurrentTranslation(
            text: phrase.sourceText,
            translatedText: phrase.translatedText,
            contextTag: restoredCustomContext.isEmpty ? (phrase.contextTag ?? "") : "",
            customContext: restoredCustomContext
        )
        DispatchQueue.main.async {
            isRestoringRecentPhrase = false
        }
    }

    private func applyCustomContext() {
        let trimmed = translationContext.trimmingCharacters(in: .whitespacesAndNewlines)
        appliedCustomContext = trimmed
        if !trimmed.isEmpty {
            selectedContextTag = ""
        }
        triggerContextRetranslation(immediate: true)
    }

    private func triggerContextRetranslation(immediate: Bool) {
        guard !isRestoringRecentPhrase else { return }

        let currentText = speechRecognizer.transcribedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }

        contextRetranslationTask?.cancel()

        if immediate {
            requestTranslation(for: currentText, consumeUsage: false, resetOutput: false)
            return
        }

        contextRetranslationTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                requestTranslation(for: currentText, consumeUsage: false, resetOutput: false)
            }
        }
    }

    private var normalizedContextTag: String {
        selectedContextTag.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedCustomContext: String {
        appliedCustomContext.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var effectiveContextTag: String {
        normalizedCustomContext.isEmpty ? normalizedContextTag : ""
    }

    private var effectiveCustomContext: String {
        normalizedCustomContext
    }

    private var appliedContextSummary: String? {
        if !effectiveCustomContext.isEmpty {
            return effectiveCustomContext
        }

        if !effectiveContextTag.isEmpty {
            return effectiveContextTag
        }

        return nil
    }

    private func composedTranslationContext(contextTag: String, customContext: String) -> String {
        var parts: [String] = []

        if !contextTag.isEmpty {
            parts.append("Tone: \(contextTag)")
        }

        if !customContext.isEmpty {
            parts.append("Context: \(customContext)")
        }

        return parts.joined(separator: "\n")
    }

    private func cacheCurrentTranslation(text: String, translatedText: String, contextTag: String, customContext: String) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTranslation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, !trimmedTranslation.isEmpty else { return }

        let trimmedContextTag = contextTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCustomContext = customContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = composedTranslationContext(contextTag: trimmedContextTag, customContext: trimmedCustomContext)
        let cacheKey = TranslationCacheKey(
            text: trimmedText,
            context: context,
            sourceLanguage: selectedLanguageRaw,
            showVocabulary: isSubscribed
        )

        translationCache[cacheKey] = trimmedTranslation
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.secondary)
    }

    private var sourceLanguageSelector: some View {
        Button {
            if isSubscribed {
                showLanguagePicker = true
            } else {
                showPaywall = true
            }
        } label: {
            HStack(spacing: 8) {
                Text(selectedLanguage.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.8))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                colorScheme == .dark
                    ? Color.white.opacity(0.06)
                    : Color.black.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 14)
            )
        }
        .disabled(speechRecognizer.isRecording)
        .opacity(speechRecognizer.isRecording ? 0.4 : 1.0)
    }

    private func copyButton(text: String, id: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.easeInOut(duration: 0.2)) { copiedId = id }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if copiedId == id { copiedId = nil }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: copiedId == id ? "checkmark" : "doc.on.doc")
                if copiedId == id {
                    Text("Copied")
                        .font(.system(size: 10, weight: .medium))
                }
            }
            .font(.system(size: 11))
            .foregroundColor(copiedId == id ? .green : .secondary)
        }
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(.red)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.red.opacity(0.9))
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.red.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        VStack(spacing: 0) {
            ZStack {
                micButton

                HStack {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.secondary)
                            .frame(width: 48, height: 48)
                    }

                    Spacer()

                    Button {
                        if isSubscribed {
                            showFavorites = true
                        } else {
                            showPaywall = true
                        }
                    } label: {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.secondary)
                            .frame(width: 44, height: 48)
                    }

                    Button {
                        if isTranscriptionFocused {
                            isTranscriptionFocused = false
                        } else {
                            speechRecognizer.transcribedText = ""
                            translationService.translatedText = ""
                            isTranscriptionFocused = true
                        }
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.system(size: 18))
                            .foregroundColor(isTranscriptionFocused ? .white : .secondary)
                            .frame(width: 48, height: 48)
                            .background(
                                Group {
                                    if isTranscriptionFocused {
                                        LinearGradient(
                                            colors: [.vermillion, .deepVermillion],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    } else {
                                        Color.clear
                                    }
                                }
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .animation(.easeInOut(duration: 0.2), value: isTranscriptionFocused)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .background(cardMaterial)
        }
    }

    // MARK: - Mic Button

    private var micButton: some View {
        ZStack {
            if speechRecognizer.isRecording && !isCancelling {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .stroke(Color.red.opacity(0.3), lineWidth: 2)
                        .frame(width: 72, height: 72)
                        .scaleEffect(pulseScale + CGFloat(i) * 0.15)
                        .opacity(pulseOpacity - Double(i) * 0.2)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.2)
                                .repeatForever(autoreverses: true)) {
                                pulseScale = 1.5
                                pulseOpacity = 0.0
                            }
                        }
                        .onDisappear {
                            pulseScale = 1.0
                            pulseOpacity = 0.6
                        }
                }
            }

            Circle()
                .fill(micButtonFill)
                .frame(width: 72, height: 72)
                .shadow(color: micShadowColor,
                        radius: speechRecognizer.isRecording ? 20 : 8, y: 4)
                .scaleEffect(speechRecognizer.isRecording ? 1.12 : 1.0)
                .animation(.spring(response: 0.3, dampingFraction: 0.6),
                           value: speechRecognizer.isRecording)

            if speechRecognizer.isRecording {
                if isCancelling {
                    Image(systemName: "xmark")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundColor(.white)
                } else {
                    WaveformBars()
                }
            } else {
                Image(systemName: "mic.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(.white)
            }
        }
        .offset(x: speechRecognizer.isRecording ? clampedDragOffset.width : 0,
                y: speechRecognizer.isRecording ? clampedDragOffset.height : 0)
        .animation(.interactiveSpring(), value: dragOffset)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !speechRecognizer.isRecording {
                        cancelled = false
                        hasTriggeredCancelHaptic = false
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        Task { await speechRecognizer.startRecording() }
                    }
                    let t = value.translation
                    dragOffset = CGSize(width: t.width, height: min(t.height, 0))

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
                    dragOffset = .zero
                }
        )
    }

    // MARK: - Computed Properties

    private var dragDistance: CGFloat {
        sqrt(dragOffset.width * dragOffset.width + dragOffset.height * dragOffset.height)
    }

    private var isCancelling: Bool { dragDistance > cancelThreshold }

    private var clampedDragOffset: CGSize {
        guard dragDistance > maxDragRadius else { return dragOffset }
        let scale = maxDragRadius / dragDistance
        return CGSize(width: dragOffset.width * scale, height: dragOffset.height * scale)
    }

    private var micButtonFill: some ShapeStyle {
        if isCancelling {
            return AnyShapeStyle(Color.gray)
        } else if speechRecognizer.isRecording {
            return AnyShapeStyle(Color.red)
        } else {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [.vermillion, .deepVermillion],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    private var micShadowColor: Color {
        if isCancelling { return .clear }
        if speechRecognizer.isRecording { return .red.opacity(0.4) }
        return .vermillion.opacity(0.3)
    }

    private var parsedSections: [TranslationSection] {
        let text = translationService.translatedText
        let kinds = TranslationSectionKind.ordered
        var sections: [TranslationSection] = []

        for (index, kind) in kinds.enumerated() {
            guard let startRange = text.range(of: kind.marker) else { continue }
            let contentStart = startRange.upperBound
            let laterMarkers = kinds.dropFirst(index + 1)
                .compactMap { nextKind in
                    text.range(of: nextKind.marker, range: contentStart..<text.endIndex)?.lowerBound
                }
            let contentEnd = laterMarkers.min() ?? text.endIndex
            let content = text[contentStart..<contentEnd]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty {
                sections.append(TranslationSection(kind: kind, content: content))
            }
        }

        if sections.isEmpty && !text.isEmpty {
            sections.append(TranslationSection(
                kind: .plain,
                content: text.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        return sections
    }

    private var filteredSections: [TranslationSection] {
        parsedSections.filter { section in
            switch section.kind {
            case .correctedEnglish:
                return isSubscribed && showCorrectedEnglish
            case .vocabulary:
                return isSubscribed
            default:
                return true
            }
        }
    }
}

// MARK: - Translation Section

struct TranslationSection: Identifiable {
    let kind: TranslationSectionKind
    let content: String
    var id: String { kind.rawValue }
}

enum TranslationSectionKind: String {
    case correctedEnglish
    case japanese
    case reading
    case vocabulary
    case plain

    static let ordered: [TranslationSectionKind] = [
        .correctedEnglish,
        .japanese,
        .reading,
        .vocabulary
    ]

    var marker: String {
        switch self {
        case .correctedEnglish: return "✓ Corrected English:"
        case .japanese: return "🇯🇵 Japanese:"
        case .reading: return "📖 How to Read:"
        case .vocabulary: return "📝 Vocabulary:"
        case .plain: return ""
        }
    }

    var eyebrow: String {
        switch self {
        case .correctedEnglish: return "REFERENCE"
        case .japanese: return "OUTPUT"
        case .reading: return "GUIDE"
        case .vocabulary: return "LEARNING"
        case .plain: return "RESULT"
        }
    }

    var displayTitle: String {
        switch self {
        case .correctedEnglish: return "Refined English"
        case .japanese: return "Japanese"
        case .reading: return "Pronunciation"
        case .vocabulary: return "Key Vocabulary"
        case .plain: return "Translation"
        }
    }

    var bodyFont: Font {
        switch self {
        case .japanese:
            return .system(size: 21, weight: .medium, design: .rounded)
        case .reading:
            return .system(size: 16, weight: .regular, design: .monospaced)
        case .correctedEnglish, .plain:
            return .custom("FiraCode-Regular", size: 16)
        case .vocabulary:
            return .system(size: 16, weight: .regular)
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .japanese:
            return 6
        case .reading, .correctedEnglish, .plain:
            return 4
        case .vocabulary:
            return 0
        }
    }
}

// MARK: - Waveform Bars

struct WaveformBars: View {
    @State private var animating = false

    private let heights: [CGFloat] = [16, 24, 20, 28, 14]
    private let durations: [Double] = [0.5, 0.35, 0.45, 0.3, 0.55]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white)
                    .frame(width: 3, height: animating ? heights[index] : 6)
                    .animation(
                        .easeInOut(duration: durations[index])
                            .repeatForever(autoreverses: true),
                        value: animating
                    )
            }
        }
        .onAppear { animating = true }
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrange(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (positions: [CGPoint], size: CGSize) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
        }

        return (positions, CGSize(width: maxX, height: y + rowHeight))
    }
}
