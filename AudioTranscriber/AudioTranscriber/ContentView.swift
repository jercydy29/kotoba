import SwiftUI
import UIKit

private struct RecentChipsFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        guard next != .zero else { return }
        value = next
    }
}

private struct ContextChipsFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        guard next != .zero else { return }
        value = next
    }
}

private struct InputFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct TranslationContextSelection: Equatable {
    let selectedContextTag: String
    let translationContext: String
    let appliedCustomContext: String
}

struct RecentPhraseContextRestorationState: Equatable {
    private(set) var previousSelection: TranslationContextSelection?
    private(set) var activeIdentity: TranslationIdentity?
    private(set) var activeTranslatedText = ""

    mutating func beginRestoring(
        _ phrase: RecentPhrase,
        previousSelection: TranslationContextSelection
    ) {
        if self.previousSelection == nil {
            self.previousSelection = previousSelection
        }
        activeIdentity = TranslationIdentity(
            sourceText: phrase.sourceText,
            sourceLanguage: phrase.sourceLanguage,
            contextTag: phrase.contextTag,
            customContext: phrase.customContext
        )
        activeTranslatedText = phrase.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func takeSelectionForClearedEntry(
        identity: TranslationIdentity,
        translatedText: String
    ) -> TranslationContextSelection? {
        defer { invalidate() }

        guard activeIdentity == identity,
              activeTranslatedText == translatedText.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }

        return previousSelection
    }

    mutating func invalidateIfSourceChanged(to sourceText: String) {
        guard let activeIdentity else { return }
        if sourceText.trimmingCharacters(in: .whitespacesAndNewlines) != activeIdentity.sourceText {
            invalidate()
        }
    }

    mutating func invalidateIfLanguageChanged(to sourceLanguage: String) {
        guard let activeIdentity else { return }
        if TranslationIdentity.normalizedSourceLanguage(sourceLanguage) != activeIdentity.sourceLanguage {
            invalidate()
        }
    }

    mutating func invalidateIfCustomContextDraftChanged(to customContext: String) {
        guard let activeIdentity else { return }
        if customContext.trimmingCharacters(in: .whitespacesAndNewlines) != activeIdentity.customContext {
            invalidate()
        }
    }

    mutating func invalidate() {
        previousSelection = nil
        activeIdentity = nil
        activeTranslatedText = ""
    }
}

struct ContentView: View {
    private struct TranslationCacheKey: Hashable {
        let text: String
        let context: String
        let sourceLanguage: String
        let showVocabulary: Bool
    }

    private struct SuggestedReplySnapshot {
        let reply: String
        let translation: String
    }

    private struct ReplyCoachSheetContext: Identifiable {
        let source: String

        var id: String { source }
    }

    @StateObject private var speechRecognizer = SpeechRecognizer.shared
    @StateObject private var speechPlayback = SpeechPlaybackService()
    @StateObject private var translationService = TranslationService()
    @StateObject private var suggestReplyService = SuggestReplyService()
    @StateObject private var replyCoachService = ReplyCoachService()
    @StateObject private var recentPhrases = RecentPhraseStore.shared
    @StateObject private var favorites = FavoritesStore.shared
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var brandTitleSize: CGFloat = 46
    @State private var showSettings = false
    @State private var showFavorites = false
    @State private var showTranslationHistory = false
    @State private var heartScale: [String: CGFloat] = [:]
    @State private var showCompletionCheck = false
    @State private var dragOffset: CGSize = .zero
    @State private var cancelled = false
    @State private var micGestureState = HoldToRecordGestureState()
    @State private var holdThresholdTask: Task<Void, Never>?
    @State private var micHintDismissalTask: Task<Void, Never>?
    @State private var micHint: String?
    @State private var transcriptionBeforeHold = ""
    @State private var pulseScale: CGFloat = 1.0
    @State private var pulseOpacity: Double = 0.6
    @State private var hasTriggeredCancelHaptic = false
    @State private var copiedId: String?
    @State private var isSuggestedReplyVisible = true
    @State private var suggestedReplyHistory: [String: [String]] = [:]
    @State private var suggestedReplyCache: [String: SuggestedReplySnapshot] = [:]
    @State private var replyCoachThreads: [String: [ReplyCoachMessage]] = [:]
    @State private var activeReplyCoachSheet: ReplyCoachSheetContext?
    @State private var activeReplyCoachSource = ""
    @FocusState private var isTranscriptionFocused: Bool
    @State private var translationContext = ""
    @State private var appliedCustomContext = ""
    @State private var isRestoringRecentPhrase = false
    @State private var recentPhraseContextRestoration = RecentPhraseContextRestorationState()
    @FocusState private var isContextFocused: Bool
    @State private var contextRetranslationTask: Task<Void, Never>?
    @State private var translationCache: [TranslationCacheKey: String] = [:]
    @State private var translationSectionCache: [String: [TranslationSection]] = [:]
    @State private var translationParsingTask: Task<Void, Never>?
    @State private var recentTranslationPrewarmTask: Task<Void, Never>?
    @State private var parsedTranslationSections: [TranslationSection] = []
    @State private var isToneExpanded = false
    @AppStorage("selectedContextTag") private var selectedContextTag = ""
    @AppStorage("isSubscribed") private var isSubscribed = false
    @State private var freeTranslationUsageCount = 0
    private let freeTranslationQuota = FreeTranslationQuota()
    private let freeTranslationLimit = FreeTranslationQuota.defaultLimit
    private let rewardedOverflow = RewardedOverflow()
    @AppStorage("selectedLanguage") private var selectedLanguageRaw = SupportedLanguage.english.rawValue
    @State private var showLanguagePicker = false
    @State private var showPaywall = false
    @State private var selectedVocabWord: String?
    @State private var selectedVocabReading: String?
    @State private var selectedVocabWordData: JishoWord?
    @State private var selectedVocabDetailContext: VocabularyDetailContext?
    @State private var showWordDetail = false
    @State private var wordDetailPresentationOffset: CGFloat = 0
    @State private var showDictionarySheet = false
    @State private var hasStartedDictionaryDatabasePrewarm = false
    @State private var recentChipsFrame: CGRect = .zero
    @State private var contextChipsFrame: CGRect = .zero
    @State private var isRecentSwipeSuppressingSelection = false
    @State private var isContextChipSwipeSuppressingSelection = false
    @State private var contextInputFrame: CGRect = .zero
    @State private var transcriptionInputFrame: CGRect = .zero
    private let rootCoordinateSpace = "content-view-root"
    private let contextScrollID = "context-card"
    private let transcriptionScrollID = "transcription-card"
    private let translationScrollID = "translation-card"

    private var selectedLanguage: SupportedLanguage {
        SupportedLanguage(rawValue: selectedLanguageRaw) ?? .english
    }

    private var freeUsesRemaining: Int {
        max(freeTranslationLimit - freeTranslationUsageCount, 0)
    }

    private var featureGate: FeatureAccessGate {
        FeatureAccessGate(isSubscribed: isSubscribed)
    }

    private var isCurrentTranslationSaved: Bool {
        favorites.isTranslationSaved(
            sourceText: speechRecognizer.transcribedText,
            sourceLanguage: selectedLanguageRaw,
            contextTag: effectiveContextTag,
            customContext: effectiveCustomContext
        )
    }

    private var shouldSuppressHomeActionForDictionaryInteraction: Bool {
        showDictionarySheet
    }

    private let easyJapaneseContextTag = "Easy Japanese"
    private let contextTags = [
        "", "Formal", "Casual", "Gen Z slang", "Osaka-ben", "Casual keigo", "Keigo formal", "Strict keigo", "Easy Japanese"
    ]
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("submitButtonStyle") private var submitButtonStyle = "icon"

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    private let micVisualSize: CGFloat = 72
    private let micHitTargetSize: CGFloat = 104

    private var bottomBarThemeRefreshID: String {
        "\(appTheme)-\(colorScheme == .dark ? "dark" : "light")"
    }

    private var cardMaterial: AnyShapeStyle {
        AppTheme.cardFill(for: colorScheme)
    }

    private var surfaceBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private let cancelThreshold: CGFloat = 80
    private let maxDragRadius: CGFloat = 90
    var body: some View {
        GeometryReader { _ in
            ZStack {
                backgroundGradient

                VStack(spacing: 0) {
                    headerBar

                    ScrollViewReader { scrollProxy in
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 16) {
                                if !recentPhrases.phrases.isEmpty {
                                    recentChips
                                }

                                sourceCard
                                    .id(transcriptionScrollID)

                                contextCard
                                    .id(contextScrollID)

                                if let error = speechRecognizer.errorMessage ?? translationService.errorMessage {
                                    errorBanner(error)
                                }

                                if translationService.isTranslating || !translationService.translatedText.isEmpty {
                                    translationCards
                                        .id(translationScrollID)
                                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                            .padding(.bottom, 16)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: isTranscriptionFocused) { isFocused in
                            guard isFocused else { return }
                            revealCard(with: scrollProxy, id: transcriptionScrollID)
                        }
                        .onChange(of: isContextFocused) { isFocused in
                            guard isFocused else { return }
                            revealCard(with: scrollProxy, id: contextScrollID)
                        }
                        .onChange(of: translationService.isTranslating) { isTranslating in
                            guard !isTranslating,
                                  !translationService.translatedText.isEmpty,
                                  !isTranscriptionFocused,
                                  !isContextFocused else { return }
                            withAnimation(.easeOut(duration: 0.3)) {
                                scrollProxy.scrollTo(translationScrollID, anchor: .top)
                            }
                        }
                    }

                    bottomBar
                }
                .contentShape(Rectangle())
            }
            .coordinateSpace(name: rootCoordinateSpace)
            .simultaneousGesture(
                SpatialTapGesture().onEnded { value in
                    handleScreenTap(at: value.location)
                }
            )
            .onPreferenceChange(InputFramePreferenceKey.self) { frames in
                contextInputFrame = frames["context"] ?? .zero
                transcriptionInputFrame = frames["transcription"] ?? .zero
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showFavorites) {
                FavoritesView { translation in
                    restoreSavedTranslation(translation)
                }
            }
            .sheet(isPresented: $showTranslationHistory) {
                TranslationHistoryView(
                    recentPhrases: recentPhrases,
                    onSelect: restoreRecentPhrase,
                    onDelete: handleRecentPhraseDeletion
                )
            }
            .fullScreenCover(item: $activeReplyCoachSheet, onDismiss: {
                replyCoachService.cancel()
                activeReplyCoachSource = ""
            }) { context in
                replyCoachSheet(for: context.source)
            }
            .sheet(isPresented: $showLanguagePicker) {
                LanguagePickerView(selectedLanguage: $selectedLanguageRaw)
            }
            .fullScreenCover(isPresented: $showPaywall) {
                PaywallView()
            }
            .overlay {
                if showWordDetail, let word = selectedVocabWord, let reading = selectedVocabReading {
                    WordDetailView(
                        initialWord: word,
                        initialReading: reading,
                        initialWordData: selectedVocabWordData,
                        vocabularyContext: selectedVocabDetailContext,
                        isPresented: $showWordDetail
                    )
                        .offset(x: wordDetailPresentationOffset)
                        .animation(.spring(response: 0.32, dampingFraction: 0.88), value: wordDetailPresentationOffset)
                        .zIndex(1)
                }
            }
            .onChange(of: speechRecognizer.isFinalizing) { newValue in
                if !newValue,
                   !cancelled,
                   speechRecognizer.lastRecordingProducedSpeech,
                   !speechRecognizer.transcribedText.isEmpty {
                    requestTranslation(for: speechRecognizer.transcribedText, consumeUsage: true, resetOutput: true)
                }
            }
            .onChange(of: speechRecognizer.isAudioReady) { isReady in
                guard isReady else { return }
                if synchronizeMicAudioReadiness(), !isCancelling {
                    recordingBecameReady()
                }
            }
            .onChange(of: speechRecognizer.shouldAutoRecord) { newValue in
                if newValue {
                    speechRecognizer.shouldAutoRecord = false
                    cancelled = false
                    speechPlayback.stop()
                    Task { await speechRecognizer.startRecording() }
                }
            }
            .onChange(of: speechRecognizer.shouldAutoStop) { newValue in
                if newValue {
                    speechRecognizer.shouldAutoStop = false
                    speechRecognizer.stopRecording()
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
            .onChange(of: translationService.translatedText) { newValue in
                speechPlayback.stop()
                scheduleParsedTranslationRefresh(for: newValue)
            }
            .onChange(of: selectedLanguageRaw) { newValue in
                recentPhraseContextRestoration.invalidateIfLanguageChanged(to: newValue)
                speechRecognizer.currentLocale = newValue
            }
            .onChange(of: scenePhase) { newValue in
                if newValue == .active {
                    refreshFreeTranslationQuota()
                    Task { await translationService.prewarmServer() }
                } else if micGestureState.phase != .idle {
                    cancelActiveMicGesture()
                }
            }
            .task {
                await translationService.prewarmServer()
            }
            .task {
                await speechRecognizer.prepareForRecording()
            }
            .onAppear {
                refreshFreeTranslationQuota()
                speechRecognizer.currentLocale = selectedLanguageRaw
                wordDetailPresentationOffset = 0
                scheduleParsedTranslationRefresh(for: translationService.translatedText)
                prepareInteractionCaches()

                // Cold-start race: intent may fire before onChange attached
                if speechRecognizer.shouldAutoRecord {
                    speechRecognizer.shouldAutoRecord = false
                    cancelled = false
                    speechPlayback.stop()
                    Task { await speechRecognizer.startRecording() }
                }
                if speechRecognizer.shouldAutoStop {
                    speechRecognizer.shouldAutoStop = false
                    speechRecognizer.stopRecording()
                }
            }
            .onChange(of: showWordDetail) { isPresented in
                if !isPresented {
                    wordDetailPresentationOffset = 0
                    selectedVocabWordData = nil
                    selectedVocabDetailContext = nil
                }
            }
            .onChange(of: recentPhrases.phrases) { _ in
                prewarmRecentTranslationSections()
            }
        }
        .dictionarySheet(isPresented: $showDictionarySheet)
    }

    private func presentWordDetail(
        word: String,
        reading: String,
        meaning: String = "",
        animateInFromRight: Bool = true
    ) {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }

        selectedVocabWord = word
        selectedVocabReading = reading
        selectedVocabDetailContext = VocabularyDetailContext(word: word, reading: reading, meaning: meaning)
        selectedVocabWordData = DictionaryDatabase.shared.resolveVocabulary(
            word: word,
            reading: reading,
            meaning: meaning
        ) ?? DictionaryDatabase.shared.resolve(word) ?? DictionaryDatabase.shared.resolve(reading)

        guard animateInFromRight else {
            wordDetailPresentationOffset = 0
            showWordDetail = true
            return
        }

        wordDetailPresentationOffset = UIScreen.main.bounds.width
        showWordDetail = true
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            wordDetailPresentationOffset = 0
        }
    }

    private func presentDictionary() {
        isTranscriptionFocused = false
        isContextFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        showDictionarySheet = true
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        AppThemeBackground()
    }

    // MARK: - Header

    private var headerBar: some View {
        ZStack(alignment: .topTrailing) {
            KotobaHeroArtwork()
                .frame(width: 182, height: 132)
                .padding(.trailing, -10)
                .padding(.top, 22)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    headerTitle
                    Spacer(minLength: 4)
                    quotaButton
                }

                Text("Speak  ·  Translate  ·  Learn")
                    .font(AppTypography.brand(size: 12, relativeTo: .caption, weight: .medium))
                    .tracking(dynamicTypeSize.isAccessibilitySize ? 0.5 : 1.7)
                    .foregroundColor(colorScheme == .dark ? AppTheme.highlight : AppTheme.primary.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -1)
            }
        }
        .frame(minHeight: 140)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private var headerTitle: some View {
        Text("Kotoba")
            .font(.system(size: brandTitleSize, weight: .bold, design: .serif))
            .tracking(-1.5)
            .foregroundColor(colorScheme == .dark ? Color.white.opacity(0.96) : AppTheme.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.68)
    }

    @ViewBuilder
    private var quotaButton: some View {
        if !isSubscribed {
            Button {
                showPaywall = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(freeUsesRemaining)")
                        .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .semibold))
                        .foregroundColor(freeUsesRemaining <= 1 ? .red : AppTheme.secondary)
                    Text("left today")
                        .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.78) : AppTheme.primary.opacity(0.82))
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
                .minimumTapTarget()
            }
        }
    }

    // MARK: - Recent Phrases

    private var recentChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Recent", systemImage: "clock.arrow.circlepath")
                Spacer()
                Button {
                    guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                    guard !isRecentSwipeSuppressingSelection else {
                        resetRecentSwipeSuppression()
                        return
                    }
                    showTranslationHistory = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 10, weight: .semibold))
                        Text("View all")
                            .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .medium))
                    }
                    .foregroundColor(.secondary.opacity(0.75))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(recentPhrases.phrases.prefix(5))) { phrase in
                        Button {
                            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                            guard !isRecentSwipeSuppressingSelection else {
                                resetRecentSwipeSuppression()
                                return
                            }
                            restoreRecentPhrase(phrase)
                        } label: {
                            Text(phrase.sourceText)
                                .font(AppTypography.content(
                                    for: phrase.sourceText,
                                    size: 13,
                                    relativeTo: .footnote,
                                    weight: .medium
                                ))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 220, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(cardMaterial, in: Capsule())
                                .contentShape(Capsule())
                        }
                    }
                }
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: RecentChipsFramePreferenceKey.self,
                    value: proxy.frame(in: .global)
                )
            }
        )
        .onPreferenceChange(RecentChipsFramePreferenceKey.self) { frame in
            recentChipsFrame = frame
        }
        .simultaneousGesture(recentSwipeSuppressionGesture)
    }

    // MARK: - Context Card

    private var contextCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isToneExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    sectionHeader("Tone", systemImage: "text.quote")
                    Text(appliedContextSummary ?? "Neutral")
                        .font(AppTypography.content(
                            for: appliedContextSummary ?? "Neutral",
                            size: 15,
                            relativeTo: .subheadline
                        ))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isToneExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)

            if isToneExpanded {

            FlowLayout(spacing: 8) {
                ForEach(contextTags, id: \.self) { tag in
                    Button {
                        guard !isContextChipSwipeSuppressingSelection else {
                            resetContextChipSwipeSuppression()
                            return
                        }
                        guard effectiveContextTag != tag else { return }
                        recentPhraseContextRestoration.invalidate()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                            selectedContextTag = tag
                        }
                        triggerContextRetranslation(immediate: true)
                    } label: {
                        Text(tag.isEmpty ? "Neutral" : tag)
                            .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .medium))
                            .foregroundColor(effectiveContextTag == tag ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                effectiveContextTag == tag
                                    ? AppTheme.selectedFill(for: colorScheme)
                                    : AppTheme.chipFill(for: colorScheme),
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ContextChipsFramePreferenceKey.self,
                        value: proxy.frame(in: .global)
                    )
                }
            )
            .simultaneousGesture(contextChipSwipeSuppressionGesture)
            .onPreferenceChange(ContextChipsFramePreferenceKey.self) { frame in
                contextChipsFrame = frame
            }

            if let appliedContextSummary {
                HStack(spacing: 6) {
                    Text("Applied")
                        .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(appliedContextSummary)
                        .font(AppTypography.content(
                            for: appliedContextSummary,
                            size: 12,
                            relativeTo: .caption,
                            weight: .medium
                        ))
                        .foregroundColor(colorScheme == .dark ? .brandHighlight : .brandPrimary)
                }
                .padding(.horizontal, 4)
            } else {
                Text("Applied: Neutral / default")
                    .font(AppTypography.ui(size: 12, relativeTo: .caption))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 4)
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("Custom context")
                            .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text("PRO")
                            .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .brandHighlight : .brandPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(cardMaterial, in: Capsule())
                    }

                    ZStack(alignment: .trailing) {
                    TextField("Add guidance", text: $translationContext, axis: .vertical)
                        .font(AppTypography.content(
                            for: translationContext.isEmpty ? "Add guidance" : translationContext,
                            size: 17,
                            relativeTo: .body
                        ))
                        .padding(12)
                        .padding(.trailing, translationContext.isEmpty ? 0 : 28)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...6)
                        .textInputSurface(colorScheme: colorScheme, cornerRadius: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24)
                                .stroke(
                                    isContextFocused ? .brandSecondary.opacity(0.85) : Color.clear,
                                    lineWidth: 1.5
                                )
                        )
                        .submitLabel(.done)
                        .focused($isContextFocused)
                        .disabled(!isSubscribed)
                        .onChange(of: translationContext) { newValue in
                            recentPhraseContextRestoration.invalidateIfCustomContextDraftChanged(to: newValue)
                            if newValue.count > 500 {
                                translationContext = String(newValue.prefix(500))
                                return
                            }
                            if newValue.contains("\n") {
                                translationContext = newValue.replacingOccurrences(of: "\n", with: "")
                                isContextFocused = false
                                applyCustomContext()
                            }
                        }
                        .onSubmit {
                            isContextFocused = false
                            applyCustomContext()
                        }

                    if !translationContext.isEmpty {
                        Button {
                            recentPhraseContextRestoration.invalidate()
                            translationContext = ""
                            appliedCustomContext = ""
                            triggerContextRetranslation(immediate: true)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .padding(.trailing, 10)
                    }
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 24))
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: InputFramePreferenceKey.self,
                            value: ["context": proxy.frame(in: .named(rootCoordinateSpace))]
                        )
                    }
                )
                .onTapGesture {
                    if isSubscribed {
                        isContextFocused = true
                    } else {
                        showPaywall = true
                    }
                }

                Button {
                    guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                    guard featureGate.proFeatureDecision() == .allowed else {
                        showPaywall = true
                        return
                    }
                    isContextFocused = false
                    applyCustomContext()
                } label: {
                    let shape = Circle()

                    Text("Set")
                        .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .frame(width: 56, height: 56)
                        .iconSurface(
                            colorScheme: colorScheme,
                            shape: shape,
                            tint: AppTheme.iconGlassTint(for: colorScheme)
                        )
                        .overlay {
                            shape.strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
                        .minimumTapTarget()
                }
                .buttonStyle(.plain)
            }
            }
        }
        .padding(14)
        .background(cardMaterial, in: shape)
        .overlay(shape.stroke(surfaceBorder, lineWidth: 1))
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 12, y: 4)
    }

    // MARK: - Source Card

    private var sourceCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(selectedLanguage.displayName.uppercased())
                    .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                    .tracking(1.5)
                    .foregroundColor(AppTheme.secondary.opacity(colorScheme == .dark ? 0.96 : 0.88))

                sourceLanguageSelector

                if speechRecognizer.isRecording {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.red)
                            .frame(width: 6, height: 6)
                        Text("Recording")
                            .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .medium))
                            .foregroundColor(.red)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }

                Spacer()
            }
            .animation(.easeInOut(duration: 0.2), value: speechRecognizer.isRecording)

            ZStack(alignment: .trailing) {
                TextField("Type a phrase to translate…", text: $speechRecognizer.transcribedText, axis: .vertical)
                    .font(AppTypography.content(
                        for: speechRecognizer.transcribedText.isEmpty ? "Type a phrase" : speechRecognizer.transcribedText,
                        size: 19,
                        relativeTo: .body
                    ))
                    .foregroundColor(.primary)
                    .focused($isTranscriptionFocused)
                    .textInputAutocapitalization(.never)
                    .lineLimit(1...6)
                    .submitLabel(.done)
                    .onChange(of: speechRecognizer.transcribedText) { newValue in
                        recentPhraseContextRestoration.invalidateIfSourceChanged(to: newValue)
                        if newValue.count > 500 {
                            speechRecognizer.transcribedText = String(newValue.prefix(500))
                        }
                        if newValue.contains("\n") {
                            speechRecognizer.transcribedText = newValue.replacingOccurrences(of: "\n", with: "")
                            submitTranscription()
                        }
                    }
                    .onSubmit {
                        submitTranscription()
                    }
                    .padding(.vertical, 8)
                    .padding(.trailing, !speechRecognizer.transcribedText.isEmpty ? 34 : 0)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
                    .animation(.easeInOut(duration: 0.3), value: speechRecognizer.isRecording)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isTranscriptionFocused = true
                    }

                if !speechRecognizer.transcribedText.isEmpty && !speechRecognizer.isRecording {
                    Button {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        if translationService.isTranslating {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                translationService.cancelTranslation()
                            }
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                restoreContextAfterClearingActiveRecentPhrase()
                                speechRecognizer.transcribedText = ""
                                translationService.translatedText = ""
                                replyCoachService.cancel()
                                replyCoachThreads.removeAll()
                                activeReplyCoachSheet = nil
                                activeReplyCoachSource = ""
                                isTranscriptionFocused = false
                            }
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(translationService.isTranslating ? Color.red.opacity(0.7) : AppTheme.secondaryIconColor(for: colorScheme))
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .padding(.trailing, 4)
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: InputFramePreferenceKey.self,
                        value: ["transcription": proxy.frame(in: .named(rootCoordinateSpace))]
                    )
                }
            )
            .onTapGesture {
                isTranscriptionFocused = true
            }

            HStack(spacing: 8) {
                if speechRecognizer.transcribedText.isEmpty {
                    Text("Type above, or hold the microphone to speak.")
                        .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("\(speechRecognizer.transcribedText.count)/500")
                        .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .medium))
                        .foregroundColor(speechRecognizer.transcribedText.count > 450 ? AppTheme.secondary : .secondary.opacity(0.7))
                }

                Spacer(minLength: 8)

                if !speechRecognizer.transcribedText.isEmpty && !speechRecognizer.isRecording {
                    Button {
                        submitTranscription()
                    } label: {
                        Group {
                            if submitButtonStyle == "text" {
                                Text("Translate")
                                    .font(AppTypography.ui(size: 14, relativeTo: .footnote, weight: .semibold))
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 42)
                                    .background(AppTheme.heroFill(for: colorScheme), in: Capsule())
                            } else {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 16, weight: .bold))
                                    .frame(width: 42, height: 42)
                                    .background(AppTheme.heroFill(for: colorScheme), in: Circle())
                            }
                        }
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .minimumTapTarget()
                    .accessibilityLabel("Translate")
                    .disabled(translationService.isTranslating)
                    .opacity(translationService.isTranslating ? 0.5 : 1.0)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(cardMaterial, in: shape)
        .overlay(shape.stroke(speechRecognizer.isRecording ? Color.red.opacity(0.42) : surfaceBorder, lineWidth: 1))
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 14, y: 5)
    }

    // MARK: - Translation Cards

    private var translationCards: some View {
        Group {
            if translationService.translatedText.isEmpty && translationService.isTranslating {
                VStack(spacing: 12) {
                    ProgressView().tint(AppTheme.secondary)
                    Text("Translating…")
                        .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 132)
                .background(cardMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(surfaceBorder, lineWidth: 1))
            } else if !translationService.translatedText.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("TRANSLATION")
                            .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                            .tracking(1.5)
                            .foregroundStyle(AppTheme.secondary)

                        if translationService.isTranslating {
                            ProgressView().scaleEffect(0.65).tint(AppTheme.secondary)
                        } else if showCompletionCheck {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(AppTheme.success)
                        }

                        Spacer()
                        translationSectionCopyButton(text: translationService.translatedText, id: "all")
                            .accessibilityLabel("Copy full translation")
                    }
                    .padding(.horizontal, 4)

                    ForEach(Array(filteredSections.enumerated()), id: \.element.id) { _, section in
                        translationCard(for: section)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if let japanese = filteredSections.first(where: { $0.kind == .japanese })?.content {
                        suggestedReplyCard(japanese: japanese)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: translationService.translatedText)
            }
        }
    }

    private func translationCard(for section: TranslationSection) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let title = section.kind == .vocabulary ? "KEY VOCABULARY" : section.kind.displayTitle.uppercased()

        return VStack(alignment: .leading, spacing: section.kind == .japanese ? 16 : 12) {
            HStack {
                Text(title)
                    .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(AppTheme.secondary)

                Spacer()

                if section.kind != .japanese {
                    translationSectionCopyButton(text: section.content, id: section.id)
                }
            }

            if section.kind == .vocabulary {
                vocabularyList(for: section)
            } else if section.kind == .japanese {
                FuriganaSentenceText(
                    text: section.content,
                    tokens: section.furiganaTokens,
                    baseFont: JapaneseFont.font(size: 27, relativeTo: .title3, weight: .medium),
                    readingFont: JapaneseFont.font(size: 11, relativeTo: .caption2, weight: .semibold),
                    readingColor: colorScheme == .dark
                        ? Color.brandHighlight.opacity(0.90)
                        : Color.brandPrimary.opacity(0.68),
                    alignment: .center
                )
                .padding(.vertical, 2)

                Divider().overlay(surfaceBorder)
                japaneseActionBar(for: section.content)
            } else {
                Text(section.content)
                    .font(AppTypography.content(for: section.content, size: 18, relativeTo: .body))
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(section.kind.lineSpacing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, section.kind == .japanese ? 20 : 16)
        .background(cardMaterial, in: shape)
        .overlay(shape.stroke(surfaceBorder, lineWidth: 1))
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 14, y: 5)
    }

    private func japaneseActionBar(for japanese: String) -> some View {
        HStack(spacing: 2) {
            quickActionButton(title: "Listen", icon: "speaker.wave.2.fill") {
                guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                speechPlayback.toggleJapaneseSpeech(for: japanese)
            }

            quickActionButton(title: copiedId == "japanese" ? "Copied" : "Copy", icon: copiedId == "japanese" ? "checkmark" : "doc.on.doc") {
                copyTranslationContent(japanese, id: "japanese")
            }

            quickActionButton(title: isCurrentTranslationSaved ? "Saved" : "Save", icon: isCurrentTranslationSaved ? "heart.fill" : "heart") {
                toggleCurrentTranslationSaved()
            }

            quickActionButton(title: "Reply", icon: "arrowshape.turn.up.left.fill") {
                guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                guard featureGate.proFeatureDecision() == .allowed else {
                    showPaywall = true
                    return
                }
                toggleReplyCoach(for: japanese)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func quickActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(AppTheme.secondary)
                    .frame(width: 52, height: 52)
                    .background(AppTheme.iconSurfaceFill(for: colorScheme), in: Circle())
                    .overlay(Circle().stroke(surfaceBorder, lineWidth: 1))

                Text(title)
                    .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.86) : AppTheme.primary.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .minimumTapTarget()
        .accessibilityElement(children: .combine)
    }

    private func toggleCurrentTranslationSaved() {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
        guard featureGate.proFeatureDecision() == .allowed else {
            showPaywall = true
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
            favorites.toggleTranslation(
                sourceText: speechRecognizer.transcribedText,
                translatedText: translationService.translatedText,
                sourceLanguage: selectedLanguageRaw,
                contextTag: effectiveContextTag,
                customContext: effectiveCustomContext
            )
            heartScale["translation"] = 1.3
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                heartScale["translation"] = 1.0
            }
        }
    }

    private func suggestedReplyCard(japanese: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("SUGGESTED REPLY")
                    .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(AppTheme.secondary)

                Spacer()

                Text("PRO")
                    .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .semibold))
                    .foregroundStyle(AppTheme.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
            }

            if !suggestReplyService.suggestedReply.isEmpty && isSuggestedReplyVisible {
                FuriganaSentenceText(
                    text: suggestReplyService.suggestedReply,
                    baseFont: JapaneseFont.font(size: 20, relativeTo: .title3, weight: .medium),
                    readingFont: JapaneseFont.font(size: 10, relativeTo: .caption2, weight: .semibold),
                    readingColor: colorScheme == .dark ? AppTheme.highlight : AppTheme.primary.opacity(0.68)
                )

                if !suggestReplyService.suggestedTranslation.isEmpty {
                    Text(suggestReplyService.suggestedTranslation)
                        .font(AppTypography.content(for: suggestReplyService.suggestedTranslation, size: 16, relativeTo: .body))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    replyCardAction("Suggest another", icon: "arrow.clockwise") {
                        requestSuggestReply(japanese: japanese)
                    }
                    replyCardAction("Copy", icon: "doc.on.doc") {
                        copyTranslationContent(suggestReplyService.suggestedReply, id: "suggestedReply")
                    }
                    Spacer(minLength: 0)
                }
            } else if !suggestReplyService.suggestedReply.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isSuggestedReplyVisible = true }
                } label: {
                    Label("Show suggested reply", systemImage: "chevron.down")
                        .font(AppTypography.ui(size: 14, relativeTo: .footnote, weight: .medium))
                        .foregroundStyle(AppTheme.secondary)
                }
                .buttonStyle(.plain)
            } else if suggestReplyService.isLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(AppTheme.secondary)
                    Text("Creating a natural reply…")
                        .font(AppTypography.ui(size: 14, relativeTo: .footnote, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else if let error = suggestReplyService.errorMessage {
                Text(error)
                    .font(AppTypography.content(for: error, size: 14, relativeTo: .footnote))
                    .foregroundStyle(.red.opacity(0.85))

                generateSuggestedReplyButton(japanese: japanese)
            } else {
                Text("Get a natural Japanese response for this conversation.")
                    .font(AppTypography.ui(size: 14, relativeTo: .footnote))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                generateSuggestedReplyButton(japanese: japanese)
            }
        }
        .padding(18)
        .background(cardMaterial, in: shape)
        .overlay(shape.stroke(surfaceBorder, lineWidth: 1))
    }

    private func generateSuggestedReplyButton(japanese: String) -> some View {
        Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            guard featureGate.proFeatureDecision() == .allowed else {
                showPaywall = true
                return
            }
            requestSuggestReply(japanese: japanese)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                Text("Generate suggested reply")
                    .font(AppTypography.ui(size: 14, relativeTo: .footnote, weight: .semibold))
            }
            .foregroundStyle(AppTheme.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(suggestReplyService.isLoading)
    }

    private func replyCardAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .medium))
                .foregroundStyle(AppTheme.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func suggestReplyButton(japanese: String) -> some View {
        Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            guard featureGate.proFeatureDecision() == .allowed else {
                showPaywall = true
                return
            }
            requestSuggestReply(japanese: japanese)
        } label: {
            translationSectionActionIcon(
                systemName: suggestReplyService.isLoading ? "sparkles" : "sparkle",
                opacity: suggestReplyService.isLoading ? 0.55 : 1.0
            )
        }
        .buttonStyle(.plain)
        .disabled(suggestReplyService.isLoading)
        .accessibilityLabel("Suggest reply")
    }

    private func replyCoachButton(japanese: String) -> some View {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        let isActive = activeReplyCoachSheet?.source == trimmed

        return Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            guard featureGate.proFeatureDecision() == .allowed else {
                showPaywall = true
                return
            }
            toggleReplyCoach(for: japanese)
        } label: {
            translationSectionActionIcon(
                systemName: isActive ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right",
                isActive: isActive,
                activeForeground: Color.white.opacity(0.98),
                activeTint: Color.brandSecondary.opacity(colorScheme == .dark ? 0.24 : 0.18),
                activeStroke: Color.brandHighlight.opacity(colorScheme == .dark ? 0.48 : 0.22)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isActive ? "Hide reply coach" : "Open reply coach")
    }

    private func hasSuggestedReply(for japanese: String) -> Bool {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return suggestedReplyCache[trimmed] != nil || !suggestReplyService.suggestedReply.isEmpty
    }

    private func speechPlaybackButton(for japanese: String) -> some View {
        let isActive = speechPlayback.isSpeaking && speechPlayback.activeText == japanese
        let isDisabled = speechRecognizer.isRecording || speechRecognizer.isFinalizing

        return Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            speechPlayback.toggleJapaneseSpeech(for: japanese)
        } label: {
            translationSectionActionIcon(
                systemName: isActive ? "speaker.wave.2.fill" : "speaker.wave.2",
                isActive: isActive,
                opacity: isDisabled ? 0.45 : 1.0,
                activeForeground: Color.white.opacity(0.98),
                activeTint: Color.brandSecondary.opacity(colorScheme == .dark ? 0.28 : 0.22),
                activeStroke: Color.brandHighlight.opacity(colorScheme == .dark ? 0.52 : 0.28)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(isActive ? "Stop reading Japanese" : "Read Japanese aloud")
    }

    @ViewBuilder
    private func suggestedReplyView(japanese: String) -> some View {
        if !suggestReplyService.suggestedReply.isEmpty, isSuggestedReplyVisible {
            VStack(alignment: .leading, spacing: 8) {
                Divider().opacity(0.25)
                HStack(spacing: 8) {
                    Text("SUGGESTED REPLY")
                        .font(AppTypography.ui(size: 10, relativeTo: .caption2, weight: .semibold))
                        .tracking(1.3)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        requestSuggestReply(japanese: japanese)
                    } label: {
                        translationSectionActionIcon(
                            systemName: "arrow.clockwise",
                            opacity: suggestReplyService.isLoading ? 0.55 : 1.0,
                            iconSize: 12,
                            visualSize: 28
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(suggestReplyService.isLoading)
                    .accessibilityLabel("Suggest another reply")

                    translationSectionCopyButton(text: suggestReplyService.suggestedReply, id: "suggestedReply")

                    Button {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isSuggestedReplyVisible = false
                        }
                    } label: {
                        translationSectionActionIcon(
                            systemName: "chevron.up",
                            iconSize: 12,
                            visualSize: 28
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide suggested reply")
                }
                FuriganaSentenceText(
                    text: suggestReplyService.suggestedReply,
                    baseFont: JapaneseFont.font(size: 19, weight: .medium),
                    readingFont: JapaneseFont.font(size: 10, weight: .semibold),
                    readingColor: colorScheme == .dark
                        ? Color.brandHighlight.opacity(0.90)
                        : Color.brandPrimary.opacity(0.68)
                )

                if !suggestReplyService.suggestedTranslation.isEmpty {
                    Text(suggestReplyService.suggestedTranslation)
                        .font(AppTypography.content(
                            for: suggestReplyService.suggestedTranslation,
                            size: 14,
                            relativeTo: .footnote,
                            weight: .medium
                        ))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(4)
                }
            }
        } else if !suggestReplyService.suggestedReply.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Divider().opacity(0.25)

                HStack(spacing: 8) {
                    Text("SUGGESTED REPLY")
                        .font(AppTypography.ui(size: 10, relativeTo: .caption2, weight: .semibold))
                        .tracking(1.3)
                        .foregroundColor(.secondary)

                    Spacer()

                    Button {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        requestSuggestReply(japanese: japanese)
                    } label: {
                        translationSectionActionIcon(
                            systemName: "arrow.clockwise",
                            opacity: suggestReplyService.isLoading ? 0.55 : 1.0,
                            iconSize: 12,
                            visualSize: 28
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(suggestReplyService.isLoading)
                    .accessibilityLabel("Suggest another reply")

                    Button {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isSuggestedReplyVisible = true
                        }
                    } label: {
                        translationSectionActionIcon(
                            systemName: "chevron.down",
                            iconSize: 12,
                            visualSize: 28
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show suggested reply")
                }
            }
        } else if suggestReplyService.isLoading {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.7)
                Text("Generating reply…")
                    .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.top, 4)
        } else if let errorMsg = suggestReplyService.errorMessage {
            Text(errorMsg)
                .font(AppTypography.content(
                    for: errorMsg,
                    size: 12,
                    relativeTo: .caption,
                    weight: .medium
                ))
                .foregroundColor(.red.opacity(0.85))
                .padding(.top, 4)
        }
    }

    private func replyCoachSheet(for japanese: String) -> some View {
        ReplyCoachSheetView(
            messages: replyCoachMessages(for: japanese),
            isActive: activeReplyCoachSource == japanese,
            isLoading: replyCoachService.isLoading,
            errorMessage: replyCoachService.errorMessage,
            nextSpeaker: nextReplyCoachSpeaker(for: japanese),
            canRequestSuggestion: canRequestReplyCoachSuggestion(for: japanese),
            canClearThread: canClearReplyCoachThread(for: japanese),
            colorScheme: colorScheme,
            onAppear: {
                ensureReplyCoachThread(for: japanese)
            },
            onClose: {
                activeReplyCoachSheet = nil
            },
            onClear: {
                clearReplyCoachThread(for: japanese)
            },
            onGenerate: {
                startReplyCoachSuggestion(for: japanese)
            }
        )
    }

    private func requestSuggestReply(japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let contextTag = effectiveContextTag
        let customContext = effectiveCustomContext
        let previousReplies = suggestedReplyHistory[trimmed] ?? []
        suggestReplyService.cancel()
        isSuggestedReplyVisible = true
        suggestReplyService.currentTask = Task { @MainActor in
            let reply = await suggestReplyService.suggest(
                japanese: trimmed,
                tone: contextTag,
                context: customContext,
                previousReplies: previousReplies
            )
            if let reply {
                rememberSuggestedReply(reply, for: trimmed)
            }
        }
    }

    private func rememberSuggestedReply(_ reply: String, for japanese: String) {
        let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReply.isEmpty else { return }

        var replies = suggestedReplyHistory[japanese] ?? []
        replies.removeAll { $0 == trimmedReply }
        replies.append(trimmedReply)
        suggestedReplyHistory[japanese] = Array(replies.suffix(3))
        suggestedReplyCache[japanese] = SuggestedReplySnapshot(
            reply: trimmedReply,
            translation: suggestReplyService.suggestedTranslation
                .trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func restoreSuggestedReply(for japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        suggestReplyService.cancel()
        isSuggestedReplyVisible = true

        guard let cachedReply = suggestedReplyCache[trimmed] else { return }

        suggestReplyService.suggestedReply = cachedReply.reply
        suggestReplyService.suggestedTranslation = cachedReply.translation
        suggestReplyService.errorMessage = nil
        suggestReplyService.isLoading = false
    }

    private func toggleReplyCoach(for japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        ensureReplyCoachThread(for: trimmed)
        activeReplyCoachSource = trimmed
        activeReplyCoachSheet = ReplyCoachSheetContext(source: trimmed)
    }

    private func ensureReplyCoachThread(for japanese: String) {
        if var messages = replyCoachThreads[japanese], !messages.isEmpty {
            if messages[0].speaker == .them,
               (messages[0].translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let translation = initialReplyCoachTranslation() {
                messages[0] = ReplyCoachMessage(
                    id: messages[0].id,
                    speaker: messages[0].speaker,
                    japanese: messages[0].japanese,
                    translation: translation,
                    createdAt: messages[0].createdAt
                )
                replyCoachThreads[japanese] = messages
            }
            return
        }

        replyCoachThreads[japanese] = [
            ReplyCoachMessage(
                speaker: .them,
                japanese: japanese,
                translation: initialReplyCoachTranslation()
            )
        ]
    }

    private func replyCoachMessages(for japanese: String) -> [ReplyCoachMessage] {
        replyCoachThreads[japanese] ?? [
            ReplyCoachMessage(
                speaker: .them,
                japanese: japanese,
                translation: initialReplyCoachTranslation()
            )
        ]
    }

    private func initialReplyCoachTranslation() -> String? {
        let correctedEnglish = parsedTranslationSections
            .first { $0.kind == .correctedEnglish }?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !correctedEnglish.isEmpty {
            return correctedEnglish
        }

        let sourceText = speechRecognizer.transcribedText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sourceText.isEmpty ? nil : sourceText
    }

    private func nextReplyCoachSpeaker(for japanese: String) -> ReplyCoachSpeaker {
        replyCoachMessages(for: japanese).last?.speaker == .them ? .me : .them
    }

    private func canRequestReplyCoachSuggestion(for japanese: String) -> Bool {
        !replyCoachService.isLoading && !replyCoachMessages(for: japanese).isEmpty
    }

    private func canClearReplyCoachThread(for japanese: String) -> Bool {
        replyCoachMessages(for: japanese).count > 1
            || (activeReplyCoachSource == japanese && (replyCoachService.isLoading || replyCoachService.errorMessage != nil))
    }

    private func clearReplyCoachThread(for japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        replyCoachService.cancel()
        activeReplyCoachSource = trimmed
        withAnimation(.easeInOut(duration: 0.2)) {
            replyCoachThreads[trimmed] = [
                ReplyCoachMessage(
                    speaker: .them,
                    japanese: trimmed,
                    translation: initialReplyCoachTranslation()
                )
            ]
        }
    }

    private func startReplyCoachSuggestion(for japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ensureReplyCoachThread(for: trimmed)
        guard canRequestReplyCoachSuggestion(for: trimmed) else { return }

        let contextTag = effectiveContextTag
        let customContext = effectiveCustomContext
        activeReplyCoachSource = trimmed
        replyCoachService.cancel()
        let nextSpeaker = nextReplyCoachSpeaker(for: trimmed)

        replyCoachService.currentTask = Task { @MainActor in
            guard let suggestion = await replyCoachService.suggest(
                thread: replyCoachMessages(for: trimmed),
                nextSpeaker: nextSpeaker,
                tone: contextTag,
                context: customContext
            ) else { return }

            var messages = replyCoachMessages(for: trimmed)
            messages.append(
                ReplyCoachMessage(
                    speaker: nextSpeaker,
                    japanese: suggestion.reply,
                    translation: suggestion.translation
                )
            )
            replyCoachThreads[trimmed] = messages
            replyCoachService.clearSuggestion()
        }
    }

    private func suggestedReplySource(from translatedText: String) -> String {
        let trimmedText = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cachedSource = translationSectionCache[trimmedText]?
            .first(where: { $0.kind == .japanese })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !cachedSource.isEmpty {
            return cachedSource
        }

        return TranslationResponseParser.content(.japanese, from: trimmedText)
    }

    private func vocabularyList(for section: TranslationSection) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(section.vocabularyEntries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Divider().opacity(0.15).padding(.vertical, 6)
                }
                vocabularyRow(entry)
            }
        }
    }

    private func vocabularyRow(_ parsed: VocabularyEntry) -> some View {
        let isWordSaved = favorites.isWordSaved(
            word: parsed.favoriteWord,
            reading: parsed.favoriteReading,
            alternateWord: parsed.word,
            alternateReading: parsed.reading
        )

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .vocabularyPrimaryRow, spacing: 8) {
                Button {
                    presentWordDetail(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
                } label: {
                    Text(parsed.word)
                        .font(JapaneseFont.font(
                            for: parsed.word,
                            size: 16,
                            weight: .bold,
                            fallback: AppTypography.ui(size: 16, weight: .bold)
                        ))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .alignmentGuide(.vocabularyPrimaryRow) { dimensions in
                    dimensions[VerticalAlignment.center]
                }
                .layoutPriority(1)

                Spacer(minLength: 8)

                if !parsed.meaning.isEmpty {
                    Button {
                        presentWordDetail(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
                    } label: {
                        Text(parsed.meaning)
                            .font(AppTypography.content(
                                for: parsed.meaning,
                                size: 13,
                                relativeTo: .footnote,
                                weight: .medium
                            ))
                            .foregroundColor(AppTheme.vocabularyMeaningColor(for: colorScheme))
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .alignmentGuide(.vocabularyPrimaryRow) { dimensions in
                        dimensions[VerticalAlignment.center]
                    }
                }

                Button {
                    guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                    guard featureGate.proFeatureDecision() == .allowed else {
                        showPaywall = true
                        return
                    }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                        favorites.toggleWord(
                            word: parsed.favoriteWord,
                            reading: parsed.favoriteReading,
                            meaning: parsed.favoriteMeaning,
                            alternateWord: parsed.word,
                            alternateReading: parsed.reading
                        )
                        heartScale[parsed.heartKey] = 1.3
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                            heartScale[parsed.heartKey] = 1.0
                        }
                    }
                } label: {
                    translationSectionActionIcon(
                        systemName: isWordSaved ? "heart.fill" : "heart",
                        isActive: isWordSaved,
                        scale: heartScale[parsed.heartKey] ?? 1.0,
                        activeForeground: Color.white.opacity(0.98),
                        inactiveForeground: AppTheme.secondaryIconColor(for: colorScheme),
                        activeTint: Color.brandSecondary.opacity(colorScheme == .dark ? 0.24 : 0.18),
                        activeStroke: Color.brandHighlight.opacity(colorScheme == .dark ? 0.48 : 0.22),
                        activeBackground: AppTheme.selectedFill(for: colorScheme),
                        iconSize: 12,
                        visualSize: 28
                    )
                }
                .buttonStyle(.plain)
                .alignmentGuide(.vocabularyPrimaryRow) { dimensions in
                    dimensions[VerticalAlignment.center]
                }
                .padding(.trailing, -14)
            }

            if !parsed.reading.isEmpty {
                Button {
                    presentWordDetail(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
                } label: {
                    Text(parsed.reading)
                        .font(JapaneseFont.font(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -9)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func scheduleParsedTranslationRefresh(for text: String) {
        translationParsingTask?.cancel()

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            parsedTranslationSections = []
            return
        }

        if applyImmediateTranslationSections(for: trimmedText) { return }

        translationParsingTask = Task { @MainActor in
            let parsedSections = await Task.detached(priority: .userInitiated) {
                TranslationResponseParser.parseSections(from: trimmedText)
            }.value

            guard !Task.isCancelled else { return }
            guard translationService.translatedText.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedText else { return }

            translationSectionCache[trimmedText] = parsedSections
            trimTranslationSectionCache(protecting: trimmedText)
            parsedTranslationSections = parsedSections
        }
    }

    @discardableResult
    private func applyImmediateTranslationSections(for text: String) -> Bool {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            parsedTranslationSections = []
            return true
        }

        if let cachedSections = translationSectionCache[trimmedText] {
            parsedTranslationSections = cachedSections
            return true
        }

        parsedTranslationSections = TranslationResponseParser.parseSections(from: trimmedText, enrichContent: false)
        return false
    }

    private func prepareInteractionCaches() {
        prewarmDictionaryDatabase()
        prewarmRecentTranslationSections()
    }

    private func prewarmDictionaryDatabase() {
        guard !hasStartedDictionaryDatabasePrewarm else { return }
        hasStartedDictionaryDatabasePrewarm = true

        Task.detached(priority: .utility) {
            _ = DictionaryDatabase.shared
        }
    }

    private func prewarmRecentTranslationSections() {
        recentTranslationPrewarmTask?.cancel()

        let recentTexts = recentPhrases.phrases
            .map { $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let missingTexts = recentTexts.filter { translationSectionCache[$0] == nil }
        guard !missingTexts.isEmpty else { return }

        recentTranslationPrewarmTask = Task { @MainActor in
            let parsedItems = await Task.detached(priority: .utility) {
                missingTexts.compactMap { text -> (String, [TranslationSection])? in
                    guard !Task.isCancelled else { return nil }
                    return (text, TranslationResponseParser.parseSections(from: text))
                }
            }.value

            guard !Task.isCancelled else { return }
            for (text, sections) in parsedItems {
                translationSectionCache[text] = sections
            }
            trimTranslationSectionCache(protecting: translationService.translatedText)
        }
    }

    private func trimTranslationSectionCache(protecting protectedText: String) {
        let protectedKey = protectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let recentKeys = Set(
            recentPhrases.phrases
                .map { $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )

        guard translationSectionCache.count > recentKeys.count + 2 else { return }

        for key in Array(translationSectionCache.keys) where key != protectedKey && !recentKeys.contains(key) {
            translationSectionCache.removeValue(forKey: key)
        }
    }

    // MARK: - Copy Button

    private func revealCard(with scrollProxy: ScrollViewProxy, id: String) {
        withAnimation(.easeInOut(duration: 0.25)) {
            scrollProxy.scrollTo(id, anchor: .top)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard isTranscriptionFocused || isContextFocused else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                scrollProxy.scrollTo(id, anchor: .top)
            }
        }
    }

    private func handleScreenTap(at location: CGPoint) {
        guard isTranscriptionFocused || isContextFocused else { return }

        let tappedInsideInput = contextInputFrame.contains(location) || transcriptionInputFrame.contains(location)
        guard !tappedInsideInput else { return }

        dismissKeyboard()
    }

    private func dismissKeyboard() {
        isTranscriptionFocused = false
        isContextFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func requestTranslation(for text: String, consumeUsage: Bool, resetOutput: Bool, recordRecent: Bool = true) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        suggestReplyService.cancel()
        replyCoachService.cancel()
        activeReplyCoachSheet = nil
        activeReplyCoachSource = ""

        let contextTag = effectiveContextTag
        let customContext = effectiveCustomContext
        let context = composedTranslationContext(contextTag: contextTag, customContext: customContext)
        let showVocabulary = true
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
            if recordRecent {
                recentPhrases.add(
                    trimmedText,
                    translatedText: cachedTranslation,
                    sourceLanguage: sourceLanguage,
                    contextTag: contextTag,
                    customContext: customContext
                )
            } else {
                recentPhrases.updateVariantIfExists(
                    trimmedText,
                    translatedText: cachedTranslation,
                    sourceLanguage: sourceLanguage,
                    contextTag: contextTag,
                    customContext: customContext
                )
            }
            return
        }

        let tier: String
        let requestGate = featureGate
        if consumeUsage {
            switch requestGate.routeForTranslation(quota: freeTranslationQuota, overflow: rewardedOverflow) {
            case .standard:
                tier = "standard"
            case .mini:
                tier = "mini"
            case .needsReward, .paywall:
                // TODO(piece D): show the rewarded-ad offer sheet for `.needsReward`
                // once AdMob is wired; for now both fall back to the paywall.
                refreshFreeTranslationQuota()
                showPaywall = true
                return
            }
            refreshFreeTranslationQuota()
        } else {
            tier = "standard"
            refreshFreeTranslationQuota()
        }

        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: resetOutput)
        translationService.currentTask = Task { @MainActor in
            await translationService.translate(
                text: trimmedText,
                tone: contextTag,
                context: customContext,
                showVocabulary: showVocabulary,
                sourceLanguage: sourceLanguage,
                tier: tier,
                resetOutput: resetOutput
            )

            guard !Task.isCancelled else { return }
            guard translationService.errorMessage == nil else { return }
            guard !translationService.translatedText.isEmpty else { return }

            if consumeUsage {
                requestGate.recordSuccessfulTranslation(
                    route: tier == "mini" ? .mini : .standard,
                    quota: freeTranslationQuota,
                    overflow: rewardedOverflow
                )
                refreshFreeTranslationQuota()
            }
            translationCache[cacheKey] = translationService.translatedText

            if recordRecent {
                recentPhrases.add(
                    trimmedText,
                    translatedText: translationService.translatedText,
                    sourceLanguage: sourceLanguage,
                    contextTag: contextTag,
                    customContext: customContext
                )
            } else {
                recentPhrases.updateVariantIfExists(
                    trimmedText,
                    translatedText: translationService.translatedText,
                    sourceLanguage: sourceLanguage,
                    contextTag: contextTag,
                    customContext: customContext
                )
            }
        }
    }

    private func refreshFreeTranslationQuota() {
        freeTranslationUsageCount = freeTranslationQuota.count()
    }

    private func restoreRecentPhrase(_ phrase: RecentPhrase) {
        recentPhraseContextRestoration.beginRestoring(
            phrase,
            previousSelection: currentContextSelection
        )
        isRestoringRecentPhrase = true
        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: false)
        replyCoachService.cancel()
        activeReplyCoachSheet = nil
        activeReplyCoachSource = ""
        applyImmediateTranslationSections(for: phrase.translatedText)
        selectedLanguageRaw = phrase.sourceLanguage
        speechRecognizer.currentLocale = phrase.sourceLanguage
        speechRecognizer.transcribedText = phrase.sourceText
        translationService.translatedText = phrase.translatedText
        translationService.errorMessage = nil
        restoreSuggestedReply(for: suggestedReplySource(from: phrase.translatedText))
        let restoredCustomContext = phrase.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        selectedContextTag = phrase.contextTag ?? ""
        translationContext = restoredCustomContext
        appliedCustomContext = restoredCustomContext
        primeCacheForVariants(of: phrase)
        DispatchQueue.main.async {
            isRestoringRecentPhrase = false
        }
    }

    private func handleRecentPhraseDeletion(_ phrase: RecentPhrase) {
        let currentIdentity = TranslationIdentity(
            sourceText: speechRecognizer.transcribedText,
            sourceLanguage: selectedLanguageRaw,
            contextTag: effectiveContextTag,
            customContext: effectiveCustomContext
        )
        let clearsCurrentTranslator = phrase.containsTranslation(
            matching: currentIdentity,
            translatedText: translationService.translatedText
        )

        translationCache = translationCache.filter { key, _ in
            key.text != phrase.sourceText || key.sourceLanguage != phrase.sourceLanguage
        }
        for variant in phrase.variants {
            let translatedText = variant.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            translationSectionCache.removeValue(forKey: translatedText)
        }

        recentPhrases.remove(phrase)

        guard clearsCurrentTranslator else { return }

        restoreContextAfterClearingActiveRecentPhrase()
        contextRetranslationTask?.cancel()
        translationService.cancelTranslation()
        suggestReplyService.cancel()
        replyCoachService.cancel()
        speechRecognizer.transcribedText = ""
        replyCoachThreads.removeAll()
        activeReplyCoachSheet = nil
        activeReplyCoachSource = ""
        isTranscriptionFocused = false
    }

    private func restoreSavedTranslation(_ translation: SavedTranslation) {
        recentPhraseContextRestoration.invalidate()
        isRestoringRecentPhrase = true
        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: false)
        replyCoachService.cancel()
        activeReplyCoachSheet = nil
        activeReplyCoachSource = ""
        applyImmediateTranslationSections(for: translation.translatedText)
        selectedLanguageRaw = translation.sourceLanguage
        speechRecognizer.currentLocale = translation.sourceLanguage
        speechRecognizer.transcribedText = translation.sourceText
        translationService.translatedText = translation.translatedText
        translationService.errorMessage = nil
        restoreSuggestedReply(for: suggestedReplySource(from: translation.translatedText))
        let restoredCustomContext = translation.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        selectedContextTag = translation.contextTag ?? ""
        translationContext = restoredCustomContext
        appliedCustomContext = restoredCustomContext
        cacheCurrentTranslation(
            text: translation.sourceText,
            translatedText: translation.translatedText,
            sourceLanguage: translation.sourceLanguage,
            contextTag: translation.contextTag ?? "",
            customContext: restoredCustomContext
        )
        recentPhrases.add(
            translation.sourceText,
            translatedText: translation.translatedText,
            sourceLanguage: translation.sourceLanguage,
            contextTag: translation.contextTag,
            customContext: restoredCustomContext
        )
        DispatchQueue.main.async {
            isRestoringRecentPhrase = false
        }
    }

    private var recentSwipeSuppressionGesture: some Gesture {
        // Any drag past the threshold — horizontal, vertical, or diagonal —
        // counts as a swipe/scroll, so a chip tap is never triggered mid-gesture.
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { _ in
                isRecentSwipeSuppressingSelection = true
            }
            .onEnded { _ in
                resetRecentSwipeSuppression()
            }
    }

    private func resetRecentSwipeSuppression() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            isRecentSwipeSuppressingSelection = false
        }
    }

    private var contextChipSwipeSuppressionGesture: some Gesture {
        // Any drag past the threshold — horizontal, vertical, or diagonal —
        // counts as a swipe/scroll, so a chip tap is never triggered mid-gesture.
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { _ in
                isContextChipSwipeSuppressingSelection = true
            }
            .onEnded { _ in
                resetContextChipSwipeSuppression()
            }
    }

    private func resetContextChipSwipeSuppression() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            isContextChipSwipeSuppressingSelection = false
        }
    }

    private func applyCustomContext() {
        let trimmed = translationContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard featureGate.customContextDecision(for: trimmed) == .allowed else {
            showPaywall = true
            return
        }
        recentPhraseContextRestoration.invalidate()
        appliedCustomContext = trimmed
        triggerContextRetranslation(immediate: true)
    }

    private func submitTranscription() {
        isTranscriptionFocused = false
        let text = speechRecognizer.transcribedText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        recentPhraseContextRestoration.invalidate()
        requestTranslation(for: text, consumeUsage: true, resetOutput: true)
    }

    private var currentContextSelection: TranslationContextSelection {
        TranslationContextSelection(
            selectedContextTag: selectedContextTag,
            translationContext: translationContext,
            appliedCustomContext: appliedCustomContext
        )
    }

    private func restoreContextAfterClearingActiveRecentPhrase() {
        let currentIdentity = TranslationIdentity(
            sourceText: speechRecognizer.transcribedText,
            sourceLanguage: selectedLanguageRaw,
            contextTag: effectiveContextTag,
            customContext: effectiveCustomContext
        )
        guard let previousSelection = recentPhraseContextRestoration.takeSelectionForClearedEntry(
            identity: currentIdentity,
            translatedText: translationService.translatedText
        ) else {
            return
        }

        selectedContextTag = previousSelection.selectedContextTag
        translationContext = previousSelection.translationContext
        appliedCustomContext = previousSelection.appliedCustomContext
    }

    private func triggerContextRetranslation(immediate: Bool) {
        guard !isRestoringRecentPhrase else { return }

        let currentText = speechRecognizer.transcribedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentText.isEmpty else { return }

        contextRetranslationTask?.cancel()

        if immediate {
            requestTranslation(for: currentText, consumeUsage: true, resetOutput: false, recordRecent: false)
            return
        }

        contextRetranslationTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                requestTranslation(for: currentText, consumeUsage: true, resetOutput: false, recordRecent: false)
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
        normalizedContextTag
    }

    private var effectiveCustomContext: String {
        isSubscribed ? normalizedCustomContext : ""
    }

    private var appliedContextSummary: String? {
        let parts = [effectiveContextTag, effectiveCustomContext].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " + ")
    }

    private func composedTranslationContext(contextTag: String, customContext: String) -> String {
        var parts: [String] = []

        if !contextTag.isEmpty {
            parts.append(formattedContextTag(contextTag))
        }

        if !customContext.isEmpty {
            parts.append("Context: \(customContext)")
        }

        return parts.joined(separator: "\n")
    }

    private func formattedContextTag(_ contextTag: String) -> String {
        guard contextTag == easyJapaneseContextTag else {
            return "Tone: \(contextTag)"
        }

        return """
        Tone: \(contextTag)
        Instruction: Use very easy Japanese words, common beginner-friendly vocabulary, short sentences, and simple grammar. Avoid rare kanji, idioms, slang, and advanced phrasing unless needed for the meaning.
        """
    }

    private func cacheCurrentTranslation(
        text: String,
        translatedText: String,
        sourceLanguage: String,
        contextTag: String,
        customContext: String
    ) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTranslation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, !trimmedTranslation.isEmpty else { return }

        let trimmedContextTag = contextTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCustomContext = customContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = composedTranslationContext(contextTag: trimmedContextTag, customContext: trimmedCustomContext)
        let cacheKey = TranslationCacheKey(
            text: trimmedText,
            context: context,
            sourceLanguage: sourceLanguage,
            showVocabulary: true
        )

        translationCache[cacheKey] = trimmedTranslation
    }

    private func primeCacheForVariants(of phrase: RecentPhrase) {
        for variant in phrase.variants {
            cacheCurrentTranslation(
                text: phrase.sourceText,
                translatedText: variant.translatedText,
                sourceLanguage: phrase.sourceLanguage,
                contextTag: variant.contextTag,
                customContext: variant.customContext
            )
        }
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .semibold))
        }
        .foregroundStyle(.secondary)
    }

    private var sourceLanguageSelector: some View {
        Button {
            showLanguagePicker = true
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                .frame(width: 34, height: 34)
                .background(AppTheme.controlFill(for: colorScheme), in: Circle())
                .overlay(Circle().stroke(surfaceBorder, lineWidth: 0.8))
                .minimumTapTarget()
        }
        .disabled(speechRecognizer.isRecording)
        .opacity(speechRecognizer.isRecording ? 0.4 : 1.0)
        .accessibilityLabel("Choose source language, \(selectedLanguage.displayName)")
    }

    private func copyButton(text: String, id: String) -> some View {
        Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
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
                        .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .semibold))
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(copiedId == id ? AppTheme.success : AppTheme.secondaryIconColor(for: colorScheme))
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
    }

    private func translationSectionCopyButton(text: String, id: String) -> some View {
        Button {
            copyTranslationContent(text, id: id)
        } label: {
            translationSectionActionIcon(
                systemName: copiedId == id ? "checkmark" : "doc.on.doc",
                isActive: copiedId == id,
                activeForeground: AppTheme.success,
                activeTint: AppTheme.success.opacity(colorScheme == .dark ? 0.22 : 0.14),
                activeStroke: AppTheme.success.opacity(colorScheme == .dark ? 0.48 : 0.24)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copiedId == id ? "Copied" : "Copy")
    }

    private func copyTranslationContent(_ text: String, id: String) {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeInOut(duration: 0.2)) { copiedId = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if copiedId == id { copiedId = nil }
            }
        }
    }

    @ViewBuilder
    private func translationSectionActionIcon(
        systemName: String,
        isActive: Bool = false,
        scale: CGFloat = 1.0,
        opacity: Double = 1.0,
        activeForeground: Color = Color.white.opacity(0.98),
        inactiveForeground: Color? = nil,
        activeTint: Color? = nil,
        activeStroke: Color? = nil,
        activeBackground: AnyShapeStyle? = nil,
        iconSize: CGFloat = 14,
        visualSize: CGFloat = 32
    ) -> some View {
        let shape = Circle()
        let resolvedForeground = isActive
            ? activeForeground
            : (inactiveForeground ?? AppTheme.primaryIconColor(for: colorScheme))
        let resolvedTint = isActive
            ? (activeTint ?? Color.brandSecondary.opacity(colorScheme == .dark ? 0.24 : 0.18))
            : AppTheme.iconGlassTint(for: colorScheme)
        let resolvedStroke = isActive
            ? (activeStroke ?? Color.brandHighlight.opacity(colorScheme == .dark ? 0.48 : 0.22))
            : AppTheme.chromeStroke(for: colorScheme)

        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(resolvedForeground)
            .frame(width: visualSize, height: visualSize)
            .scaleEffect(scale)
            .opacity(opacity)
            .background {
                if isActive, let activeBackground {
                    shape.fill(activeBackground)
                }
            }
            .iconSurface(colorScheme: colorScheme, shape: shape, tint: resolvedTint)
            .overlay {
                shape.strokeBorder(resolvedStroke, lineWidth: isActive ? 0.9 : 0.75)
            }
            .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
            .minimumTapTarget()
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let accent = colorScheme == .dark ? AppTheme.highlight : AppTheme.primary

        return HStack(spacing: 12) {
            Image(systemName: "exclamationmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(colorScheme == .dark ? 0.15 : 0.10), in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(accent.opacity(colorScheme == .dark ? 0.26 : 0.18), lineWidth: 0.75)
                }

            Text(message)
                .font(AppTypography.content(for: message, size: 14, relativeTo: .footnote, weight: .semibold))
                .foregroundStyle(.primary.opacity(colorScheme == .dark ? 0.86 : 0.78))
                .multilineTextAlignment(.leading)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(cardMaterial, in: shape)
        .overlay {
            shape.strokeBorder(accent.opacity(colorScheme == .dark ? 0.24 : 0.16), lineWidth: 0.9)
        }
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 10, y: 5)
    }

    // MARK: - Bottom Bar

    private var bottomBar: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 6) {
                    floatingBottomControls
                }
            } else {
                floatingBottomControls
            }
        }
        .id(bottomBarThemeRefreshID)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }

    private var floatingBottomControls: some View {
        ZStack {
            micButton

            HStack {
                floatingBottomItem(title: "Settings", icon: "gearshape.fill", iconSize: 20) {
                    showSettings = true
                }

                Spacer()

                HStack(spacing: 12) {
                    floatingBottomItem(title: "Favorites", icon: "heart.fill", iconSize: 20) {
                        if featureGate.proFeatureDecision() == .allowed {
                            showFavorites = true
                        } else {
                            showPaywall = true
                        }
                    }

                    floatingBottomItem(title: "Dictionary", icon: "book.closed", iconSize: 18, isActive: showDictionarySheet) {
                        presentDictionary()
                    }
                    .accessibilityLabel("Open dictionary")
                }
            }
        }
    }

    private func floatingBottomItem(
        title: String,
        icon: String,
        iconSize: CGFloat,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 1) {
            floatingBottomButton(icon: icon, iconSize: iconSize, isActive: isActive, action: action)

            Text(title)
                .font(AppTypography.ui(size: 11, relativeTo: .caption, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.78) : AppTheme.primary.opacity(0.76))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 60)
    }

    @ViewBuilder
    private func floatingBottomButton(
        icon: String,
        iconSize: CGFloat,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let shape = Circle()
        let visualSize: CGFloat = 48
        let hitTargetSize: CGFloat = 60
        let tint = isActive
            ? (colorScheme == .dark ? AppTheme.secondary.opacity(0.34) : AppTheme.primary.opacity(0.85))
            : AppTheme.iconGlassTint(for: colorScheme)

        if #available(iOS 26, *) {
            Button(action: action) {
                ZStack {
                    Color.clear

                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white : AppTheme.primaryIconColor(for: colorScheme))
                        .frame(width: visualSize, height: visualSize)
                        .iconSurface(colorScheme: colorScheme, shape: shape, tint: tint)
                        .overlay {
                            shape.strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
                        .animation(.easeInOut(duration: 0.2), value: isActive)
                }
                .frame(width: hitTargetSize, height: hitTargetSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Button(action: action) {
                ZStack {
                    Color.clear

                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .semibold))
                        .foregroundStyle(isActive ? Color.white : AppTheme.primaryIconColor(for: colorScheme))
                        .frame(width: visualSize, height: visualSize)
                        .background(isActive ? AnyShapeStyle(AppTheme.heroFill(for: colorScheme)) : AppTheme.iconSurfaceFill(for: colorScheme), in: shape)
                        .animation(.easeInOut(duration: 0.2), value: isActive)
                }
                .frame(width: hitTargetSize, height: hitTargetSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Mic Button

    private var micButton: some View {
        ZStack {
            if speechRecognizer.isRecording && !isCancelling {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .stroke(Color.red.opacity(0.3), lineWidth: 2)
                        .frame(width: micVisualSize, height: micVisualSize)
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

            if #available(iOS 26, *),
               !speechRecognizer.isRecording,
               !isMicGestureActive,
               !isCancelling {
                idleGlassMicButton
            } else {
                Circle()
                    .fill(micButtonFill)
                    .frame(width: micVisualSize, height: micVisualSize)
                    .shadow(color: micShadowColor,
                            radius: speechRecognizer.isRecording ? 20 : 8, y: 4)
                    .scaleEffect(speechRecognizer.isRecording ? 1.12 : (isMicArming ? 1.06 : 1.0))
                    .animation(.spring(response: 0.3, dampingFraction: 0.6),
                               value: micGestureState.phase)
            }

            if isCancelling {
                Image(systemName: "xmark")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(.white)
            } else if speechRecognizer.isRecording {
                WaveformBars()
            } else if !usesIdleGlassMicButton {
                idleMicGlyph
            }
        }
        .frame(width: micHitTargetSize, height: micHitTargetSize)
        .contentShape(Circle())
        .offset(x: isMicGestureActive ? clampedDragOffset.width : 0,
                y: isMicGestureActive ? clampedDragOffset.height : 0)
        .animation(.interactiveSpring(), value: dragOffset)
        .overlay(alignment: .top) {
            if let micHint {
                Text(micHint)
                    .font(AppTypography.ui(size: 12, relativeTo: .caption, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
                    .fixedSize()
                    .offset(y: -36)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: micHint)
        .onLongPressGesture(
            minimumDuration: 0,
            maximumDistance: .greatestFiniteMagnitude,
            perform: {},
            onPressingChanged: { isPressing in
                handleMicPressChanged(isPressing)
            }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard micGestureState.phase != .idle else { return }
                    let t = value.translation
                    dragOffset = CGSize(width: t.width, height: min(t.height, 0))

                    if isCancelling && !hasTriggeredCancelHaptic {
                        hasTriggeredCancelHaptic = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } else if !isCancelling {
                        hasTriggeredCancelHaptic = false
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Record speech")
        .accessibilityValue(speechRecognizer.isRecording ? "Recording" : "Stopped")
        .accessibilityHint("Double tap to start or stop recording. Touch and hold when using the onscreen button.")
        .accessibilityAction {
            toggleAccessibleRecording()
        }
    }

    private func handleMicPressChanged(_ isPressing: Bool) {
        if isPressing {
            guard micGestureState.phase == .idle,
                  !speechRecognizer.isRecording,
                  !speechRecognizer.isFinalizing,
                  micGestureState.pressBegan() else { return }
            beginMicGesture()
        } else if micGestureState.phase != .idle {
            finishMicGesture(wasCancelledByDrag: isCancelling)
        } else {
            dragOffset = .zero
            hasTriggeredCancelHaptic = false
        }
    }

    private func beginMicGesture() {
        cancelled = false
        hasTriggeredCancelHaptic = false
        transcriptionBeforeHold = speechRecognizer.transcribedText
        speechPlayback.stop()
        hideMicHint()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        guard speechRecognizer.beginHoldRecording() else {
            _ = micGestureState.cancel()
            showMicHint("Finishing previous recording…")
            return
        }

        holdThresholdTask?.cancel()
        holdThresholdTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled, micGestureState.phase == .arming else { return }

            _ = synchronizeMicAudioReadiness()
            let becameReady = micGestureState.holdThresholdReached()
            speechRecognizer.acceptHoldRecording()
            if becameReady, !isCancelling {
                recordingBecameReady()
            }
        }
    }

    private func finishMicGesture(wasCancelledByDrag: Bool) {
        holdThresholdTask?.cancel()
        holdThresholdTask = nil

        if !wasCancelledByDrag, synchronizeMicAudioReadiness() {
            recordingBecameReady()
        }

        let action = wasCancelledByDrag
            ? micGestureState.cancel()
            : micGestureState.release()

        switch action {
        case .none:
            break
        case .showHoldHint:
            cancelled = true
            speechRecognizer.cancelRecording()
            speechRecognizer.transcribedText = transcriptionBeforeHold
            showMicHint("Hold to talk")
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .cancel:
            cancelled = true
            speechRecognizer.cancelRecording()
            speechRecognizer.transcribedText = transcriptionBeforeHold
            if !wasCancelledByDrag {
                showMicHint("Microphone wasn’t ready")
            }
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .finish:
            cancelled = false
            speechRecognizer.stopRecording()
        }

        dragOffset = .zero
        hasTriggeredCancelHaptic = false
    }

    private func cancelActiveMicGesture() {
        guard micGestureState.phase != .idle else { return }
        holdThresholdTask?.cancel()
        holdThresholdTask = nil
        _ = micGestureState.cancel()
        cancelled = true
        speechRecognizer.cancelRecording()
        speechRecognizer.transcribedText = transcriptionBeforeHold
        dragOffset = .zero
        hasTriggeredCancelHaptic = false
    }

    private func recordingBecameReady() {
        hideMicHint()
    }

    private func synchronizeMicAudioReadiness() -> Bool {
        guard speechRecognizer.isAudioReady else { return false }
        return micGestureState.audioCaptureStarted()
    }

    private func showMicHint(_ message: String) {
        micHintDismissalTask?.cancel()
        withAnimation {
            micHint = message
        }
        micHintDismissalTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation {
                micHint = nil
            }
        }
    }

    private func hideMicHint() {
        micHintDismissalTask?.cancel()
        micHintDismissalTask = nil
        micHint = nil
    }

    private func toggleAccessibleRecording() {
        cancelled = false
        speechPlayback.stop()
        if speechRecognizer.isRecordingOrStarting {
            speechRecognizer.stopRecording()
        } else {
            Task { await speechRecognizer.startRecording() }
        }
    }

    // MARK: - Computed Properties

    private var isMicArming: Bool {
        micGestureState.phase == .arming
    }

    private var isMicGestureActive: Bool {
        micGestureState.phase != .idle
    }

    private var dragDistance: CGFloat {
        sqrt(dragOffset.width * dragOffset.width + dragOffset.height * dragOffset.height)
    }

    private var isCancelling: Bool { dragDistance > cancelThreshold }

    private var clampedDragOffset: CGSize {
        guard dragDistance > maxDragRadius else { return dragOffset }
        let scale = maxDragRadius / dragDistance
        return CGSize(width: dragOffset.width * scale, height: dragOffset.height * scale)
    }

    private var usesIdleGlassMicButton: Bool {
        if #available(iOS 26, *) {
            return !speechRecognizer.isRecording && !isMicGestureActive && !isCancelling
        }
        return false
    }

    @available(iOS 26, *)
    private var idleGlassMicButton: some View {
        Image(systemName: "mic.fill")
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: micVisualSize, height: micVisualSize)
            .background(AppTheme.heroFill(for: colorScheme), in: Circle())
            .overlay {
                Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 2)
            }
            .padding(5)
            .overlay {
                Circle().strokeBorder(AppTheme.highlight.opacity(colorScheme == .dark ? 0.35 : 0.6), lineWidth: 4)
            }
            .shadow(color: AppTheme.secondary.opacity(0.18), radius: 12, y: 5)
    }

    private var idleMicGlyph: some View {
        ZStack {
            Image(systemName: "mic.fill")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(Color.black.opacity(colorScheme == .dark ? 0.42 : 0.10))
                .offset(y: 0.8)

            Image(systemName: "mic.fill")
                .font(.system(size: 30, weight: .black))
                .foregroundColor(micIconColor)
        }
    }

    private var micButtonFill: some ShapeStyle {
        if isCancelling {
            return AnyShapeStyle(Color.gray)
        } else if speechRecognizer.isRecording {
            return AnyShapeStyle(Color.red)
        } else if isMicArming {
            return AnyShapeStyle(Color.red)
        } else {
            return AnyShapeStyle(AppTheme.heroFill(for: colorScheme))
        }
    }

    private var micShadowColor: Color {
        if isCancelling { return .clear }
        if speechRecognizer.isRecording { return .red.opacity(0.4) }
        if isMicArming { return .red.opacity(0.4) }
        return .brandSecondary.opacity(0.34)
    }

    private var micIconColor: Color {
        if #available(iOS 26, *),
           !speechRecognizer.isRecording,
           !isMicGestureActive,
           !isCancelling {
            return AppTheme.primaryIconColor(for: colorScheme)
        }
        return .white
    }

    private var filteredSections: [TranslationSection] {
        let visibleSections = parsedTranslationSections.filter { section in
            switch section.kind {
            case .correctedEnglish:
                return showCorrectedEnglish
            case .furigana, .reading:
                return false
            case .vocabulary:
                return true
            default:
                return true
            }
        }

        // Keep parser and cached response order intact; prioritize Japanese only for display.
        return visibleSections.enumerated().sorted { lhs, rhs in
            let leftPriority = lhs.element.kind == .japanese ? 0 : 1
            let rightPriority = rhs.element.kind == .japanese ? 0 : 1
            return leftPriority == rightPriority ? lhs.offset < rhs.offset : leftPriority < rightPriority
        }.map(\.element)
    }
}

// MARK: - Translation History

private struct TranslationHistoryGroup: Identifiable {
    let date: Date
    let phrases: [RecentPhrase]

    var id: Date { date }
}

struct TranslationHistoryView: View {
    @ObservedObject var recentPhrases: RecentPhraseStore
    let onSelect: (RecentPhrase) -> Void
    let onDelete: (RecentPhrase) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var searchText = ""
    @State private var showClearAllAlert = false
    @State private var showDictionarySheet = false

    private var filteredPhrases: [RecentPhrase] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return recentPhrases.phrases }

        return recentPhrases.phrases.filter { phrase in
            phrase.sourceText.localizedCaseInsensitiveContains(query) ||
                phrase.translatedText.localizedCaseInsensitiveContains(query) ||
                languageTitle(for: phrase).localizedCaseInsensitiveContains(query) ||
                (phrase.contextTag?.localizedCaseInsensitiveContains(query) ?? false) ||
                (phrase.customContext?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var groupedPhrases: [TranslationHistoryGroup] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: filteredPhrases) { phrase in
            calendar.startOfDay(for: phrase.timestamp)
        }

        return groups
            .map { date, phrases in
                TranslationHistoryGroup(
                    date: date,
                    phrases: phrases.sorted { $0.timestamp > $1.timestamp }
                )
            }
            .sorted { $0.date > $1.date }
    }

    private var historyHeaderBackground: Color {
        colorScheme == .dark
            ? AppTheme.secondary.opacity(0.14)
            : AppTheme.highlight.opacity(0.26)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.backgroundGradient(for: colorScheme)
                    .ignoresSafeArea()

                Group {
                    if recentPhrases.phrases.isEmpty {
                        emptyState(
                            icon: "clock.arrow.circlepath",
                            title: "No history yet",
                            message: "Translations will appear here."
                        )
                    } else if filteredPhrases.isEmpty {
                        emptyState(
                            icon: "magnifyingglass",
                            title: "No matches",
                            message: "Try another word or phrase."
                        )
                    } else {
                        historyList
                    }
                }
                .dictionaryAccess(isPresented: $showDictionarySheet)
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search translations")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(role: .destructive) {
                            showClearAllAlert = true
                        } label: {
                            Label("Clear All", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .disabled(recentPhrases.phrases.isEmpty)
                    .accessibilityLabel("History actions")
                }
            }
            .alert("Clear History?", isPresented: $showClearAllAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Clear All", role: .destructive) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        recentPhrases.clear()
                    }
                }
            } message: {
                Text("This removes all saved translation history. Your current draft stays unchanged.")
            }
        }
    }

    private var historyList: some View {
        List {
            ForEach(groupedPhrases) { group in
                dateHeader(group.date)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())

                ForEach(group.phrases) { phrase in
                    historyRow(phrase)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                onDelete(phrase)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
    }

    private func historyRow(_ phrase: RecentPhrase) -> some View {
        Button {
            onSelect(phrase)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(phrase.sourceText)
                        .font(AppTypography.content(
                            for: phrase.sourceText,
                            size: 15,
                            relativeTo: .subheadline,
                            weight: .semibold
                        ))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 8)

                    Text(timeTitle(for: phrase.timestamp))
                        .font(AppTypography.ui(size: 11, relativeTo: .caption2, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                let preview = japanesePreview(from: phrase.translatedText)
                if !preview.isEmpty {
                    Text(preview)
                        .font(JapaneseFont.font(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.vocabularyMeaningColor(for: colorScheme))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                if let metadata = metadataLabel(for: phrase) {
                    Text(metadata)
                        .font(AppTypography.content(
                            for: metadata,
                            size: 11,
                            relativeTo: .caption2,
                            weight: .semibold
                        ))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .contentShape(Rectangle())
            .background(AppTheme.cardFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(AppTheme.surfaceBorder(for: colorScheme), lineWidth: 1)
            }
            .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Restore translation")
    }

    private func dateHeader(_ date: Date) -> some View {
        Text(dateTitle(for: date))
            .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .semibold))
            .foregroundStyle(.primary.opacity(colorScheme == .dark ? 0.82 : 0.88))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(historyHeaderBackground, in: Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
            Text(title)
                .font(AppTypography.content(
                    for: title,
                    size: 16,
                    relativeTo: .subheadline,
                    weight: .semibold
                ))
                .foregroundStyle(.primary)
            Text(message)
                .font(AppTypography.content(
                    for: message,
                    size: 13,
                    relativeTo: .footnote,
                    weight: .medium
                ))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
    }

    private func dateTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func timeTitle(for date: Date) -> String {
        date.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated)).minute())
    }

    private func metadataLabel(for phrase: RecentPhrase) -> String? {
        var parts = [languageTitle(for: phrase)]
        let customContext = phrase.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !customContext.isEmpty {
            parts.append("Custom context")
            return parts.joined(separator: " · ")
        }

        let tag = phrase.contextTag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !tag.isEmpty {
            parts.append(tag)
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func languageTitle(for phrase: RecentPhrase) -> String {
        SupportedLanguage(rawValue: phrase.sourceLanguage)?.displayName ?? phrase.sourceLanguage
    }

    private func japanesePreview(from translatedText: String) -> String {
        TranslationResponseParser.preview(from: translatedText)
    }
}

// MARK: - Translation Section

private struct KotobaHeroArtwork: View {
    @Environment(\.colorScheme) private var colorScheme

    private var ink: Color {
        colorScheme == .dark ? AppTheme.highlight : AppTheme.secondary
    }

    private var branch: Color {
        colorScheme == .dark ? Color(hex: 0xAFC6E5) : Color(hex: 0x253B5B)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size

            ZStack {
                Circle()
                    .trim(from: 0.035, to: 0.94)
                    .stroke(
                        AngularGradient(
                            colors: [ink.opacity(0.98), ink.opacity(0.58), ink.opacity(0.92)],
                            center: .center,
                            startAngle: .degrees(-35),
                            endAngle: .degrees(325)
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .frame(width: size.width * 0.68, height: size.width * 0.68)
                    .rotationEffect(.degrees(-24))
                    .position(x: size.width * 0.38, y: size.height * 0.68)

                Circle()
                    .trim(from: 0.10, to: 0.89)
                    .stroke(ink.opacity(0.34), style: StrokeStyle(lineWidth: 1, dash: [1.5, 3]))
                    .frame(width: size.width * 0.76, height: size.width * 0.76)
                    .rotationEffect(.degrees(8))
                    .position(x: size.width * 0.38, y: size.height * 0.68)

                Canvas { context, canvasSize in
                    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: canvasSize.width * x, y: canvasSize.height * y)
                    }

                    var stems = Path()
                    stems.move(to: point(0.25, 0.84))
                    stems.addCurve(to: point(0.96, 0.06), control1: point(0.48, 0.72), control2: point(0.75, 0.23))
                    stems.move(to: point(0.45, 0.62))
                    stems.addCurve(to: point(0.40, 0.35), control1: point(0.49, 0.49), control2: point(0.44, 0.40))
                    stems.move(to: point(0.51, 0.57))
                    stems.addCurve(to: point(0.57, 0.31), control1: point(0.58, 0.47), control2: point(0.57, 0.39))
                    stems.move(to: point(0.66, 0.42))
                    stems.addCurve(to: point(0.67, 0.19), control1: point(0.72, 0.33), control2: point(0.68, 0.26))
                    stems.move(to: point(0.77, 0.29))
                    stems.addCurve(to: point(0.92, 0.30), control1: point(0.82, 0.36), control2: point(0.88, 0.32))
                    stems.move(to: point(0.85, 0.18))
                    stems.addCurve(to: point(0.84, 0.04), control1: point(0.81, 0.12), control2: point(0.83, 0.07))
                    context.stroke(
                        stems,
                        with: .color(branch),
                        style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
                    )

                    let buds: [(CGFloat, CGFloat, CGFloat, CGFloat, Color)] = [
                        (0.36, 0.34, 0.055, 0.045, ink.opacity(0.88)),
                        (0.41, 0.31, 0.052, 0.042, branch.opacity(0.76)),
                        (0.55, 0.28, 0.055, 0.045, ink.opacity(0.78)),
                        (0.60, 0.25, 0.052, 0.043, branch.opacity(0.75)),
                        (0.65, 0.16, 0.054, 0.043, ink.opacity(0.84)),
                        (0.70, 0.17, 0.050, 0.040, branch.opacity(0.74)),
                        (0.90, 0.27, 0.052, 0.042, ink.opacity(0.82)),
                        (0.95, 0.29, 0.046, 0.038, branch.opacity(0.74)),
                        (0.82, 0.03, 0.048, 0.040, ink.opacity(0.82)),
                        (0.86, 0.07, 0.044, 0.036, branch.opacity(0.72))
                    ]

                    for (x, y, width, height, color) in buds {
                        let rect = CGRect(
                            x: canvasSize.width * x,
                            y: canvasSize.height * y,
                            width: canvasSize.width * width,
                            height: canvasSize.height * height
                        )
                        context.fill(Path(ellipseIn: rect), with: .color(color))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TranslationSection: Identifiable, Sendable {
    let kind: TranslationSectionKind
    let content: String
    let furiganaTokens: [ExampleSentence.FuriganaToken]?
    let vocabularyEntries: [VocabularyEntry]

    init(
        kind: TranslationSectionKind,
        content: String,
        furiganaTokens: [ExampleSentence.FuriganaToken]? = nil,
        vocabularyEntries: [VocabularyEntry] = []
    ) {
        self.kind = kind
        self.content = content
        self.furiganaTokens = furiganaTokens
        self.vocabularyEntries = vocabularyEntries
    }

    var id: String { kind.rawValue }
}

struct VocabularyEntry: Identifiable, Sendable {
    let index: Int
    let word: String
    let reading: String
    let meaning: String
    let favoriteWord: String
    let favoriteReading: String
    let favoriteMeaning: String

    var id: String { heartKey }
    var heartKey: String { "\(word)_\(reading)_\(index)" }
}

enum TranslationSectionKind: String, Sendable {
    case correctedEnglish
    case japanese
    case furigana
    case reading
    case vocabulary
    case plain

    static let ordered: [TranslationSectionKind] = [
        .correctedEnglish,
        .japanese,
        .furigana,
        .reading,
        .vocabulary
    ]

    var marker: String {
        switch self {
        case .correctedEnglish: return "✓ Corrected English:"
        case .japanese: return "🇯🇵 Japanese:"
        case .furigana: return "🔤 Furigana:"
        case .reading: return "📖 How to Read:"
        case .vocabulary: return "📝 Vocabulary:"
        case .plain: return ""
        }
    }

    var eyebrow: String {
        switch self {
        case .correctedEnglish: return "REFERENCE"
        case .japanese: return "OUTPUT"
        case .furigana: return "GUIDE"
        case .reading: return "GUIDE"
        case .vocabulary: return "LEARNING"
        case .plain: return "RESULT"
        }
    }

    var displayTitle: String {
        switch self {
        case .correctedEnglish: return "Refined English"
        case .japanese: return "Japanese"
        case .furigana: return "Furigana"
        case .reading: return "Pronunciation"
        case .vocabulary: return "Key Vocabulary"
        case .plain: return "Translation"
        }
    }

    var bodyFont: Font {
        switch self {
        case .japanese:
            return JapaneseFont.font(size: 20, relativeTo: .title3, weight: .medium)
        case .furigana:
            return JapaneseFont.font(size: 17, relativeTo: .body)
        case .reading, .correctedEnglish, .plain, .vocabulary:
            return .body.monospaced()
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .japanese:
            return 6
        case .furigana, .reading, .correctedEnglish, .plain:
            return 4
        case .vocabulary:
            return 0
        }
    }
}

private struct VocabularyPrimaryRowAlignment: AlignmentID {
    static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
        dimensions[VerticalAlignment.center]
    }
}

private extension VerticalAlignment {
    static let vocabularyPrimaryRow = VerticalAlignment(VocabularyPrimaryRowAlignment.self)
}

// MARK: - Reply Coach Conversation

struct ReplyCoachSheetView: View {
    let messages: [ReplyCoachMessage]
    let isActive: Bool
    let isLoading: Bool
    let errorMessage: String?
    let nextSpeaker: ReplyCoachSpeaker
    let canRequestSuggestion: Bool
    let canClearThread: Bool
    let colorScheme: ColorScheme
    let onAppear: () -> Void
    let onClose: () -> Void
    let onClear: () -> Void
    let onGenerate: () -> Void

    @State private var showDictionarySheet = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ReplyCoachConversationList(
                    messages: messages,
                    isActive: isActive,
                    isLoading: isLoading,
                    errorMessage: errorMessage,
                    isScrollDisabled: showDictionarySheet,
                    colorScheme: colorScheme
                )
                .equatable()

                Divider().opacity(0.18)

                generateButton
            }
            .background(AppThemeBackground())
            .dictionaryAccess(isPresented: $showDictionarySheet)
            .navigationTitle("Reply Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: onClose)
                }

                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive, action: onClear) {
                        Image(systemName: "trash")
                    }
                    .disabled(!canClearThread)
                    .accessibilityLabel("Clear conversation coach")
                }
            }
        }
        .onAppear(perform: onAppear)
    }

    private var generateButton: some View {
        Button(action: onGenerate) {
            HStack(spacing: 8) {
                Image(systemName: isLoading ? "sparkles" : "sparkle")
                    .font(.system(size: 14, weight: .semibold))
                Text(nextSpeaker == .me ? "Generate Me" : "Generate Them")
                    .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .semibold))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(AppTheme.selectedFill(for: colorScheme), in: Capsule())
            .opacity(canRequestSuggestion ? 1.0 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!canRequestSuggestion)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .accessibilityLabel("Generate next conversation message")
#if DEBUG
        .dictionaryAccessLayoutFrame("bottom-action-button")
#endif
    }

}

private struct ReplyCoachConversationList: View, Equatable {
    let messages: [ReplyCoachMessage]
    let isActive: Bool
    let isLoading: Bool
    let errorMessage: String?
    let isScrollDisabled: Bool
    let colorScheme: ColorScheme

    private var lastMessageID: UUID? {
        messages.last?.id
    }

    static func == (lhs: ReplyCoachConversationList, rhs: ReplyCoachConversationList) -> Bool {
        lhs.messages == rhs.messages &&
            lhs.isActive == rhs.isActive &&
            lhs.isLoading == rhs.isLoading &&
            lhs.errorMessage == rhs.errorMessage &&
            lhs.isScrollDisabled == rhs.isScrollDisabled &&
            lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { message in
                        ReplyCoachMessageBubbleView(message: message, colorScheme: colorScheme)
                            .id(message.id)
                    }

                    if isActive {
                        generationStatus
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 20)
            }
            .scrollDisabled(isScrollDisabled)
            .onChange(of: lastMessageID) { messageID in
                guard let messageID else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(messageID, anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private var generationStatus: some View {
        if isLoading {
            HStack(spacing: 8) {
                ProgressView().scaleEffect(0.7)
                Text("Generating...")
                    .font(AppTypography.ui(size: 13, relativeTo: .footnote, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
        } else if let errorMessage {
            Text(errorMessage)
                .font(AppTypography.content(
                    for: errorMessage,
                    size: 12,
                    relativeTo: .caption,
                    weight: .medium
                ))
                .foregroundColor(.red.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ReplyCoachMessageBubbleView: View, Equatable {
    let message: ReplyCoachMessage
    let colorScheme: ColorScheme

    private var isMine: Bool {
        message.speaker == .me
    }

    private var bubbleFill: AnyShapeStyle {
        isMine
            ? AnyShapeStyle(Color.brandSecondary.opacity(colorScheme == .dark ? 0.26 : 0.18))
            : AppTheme.controlFill(for: colorScheme)
    }

    private var strokeColor: Color {
        isMine
            ? Color.brandHighlight.opacity(colorScheme == .dark ? 0.38 : 0.20)
            : AppTheme.chromeStroke(for: colorScheme)
    }

    var body: some View {
        HStack {
            if isMine {
                Spacer(minLength: 34)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(isMine ? "Me" : "Them")
                    .font(AppTypography.ui(size: 10, relativeTo: .caption2, weight: .semibold))
                    .foregroundColor(.secondary)

                FuriganaSentenceText(
                    text: message.japanese,
                    baseFont: JapaneseFont.font(size: 16, relativeTo: .body, weight: .medium),
                    readingFont: JapaneseFont.font(size: 9, relativeTo: .caption2, weight: .semibold),
                    readingColor: colorScheme == .dark
                        ? Color.brandHighlight.opacity(0.90)
                        : Color.brandPrimary.opacity(0.68)
                )

                if let translation = message.translation, !translation.isEmpty {
                    Text(translation)
                        .font(AppTypography.content(
                            for: translation,
                            size: 12,
                            relativeTo: .caption,
                            weight: .medium
                        ))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(bubbleFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(strokeColor, lineWidth: 0.75)
            )
            .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 6, y: 3)

            if !isMine {
                Spacer(minLength: 34)
            }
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

#if DEBUG
#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
#endif

// MARK: - Flow Layout

enum FlowHorizontalAlignment {
    case leading
    case center
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var horizontalAlignment: FlowHorizontalAlignment = .leading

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
        let proposedWidth = proposal.width
        let maxWidth = proposedWidth ?? .infinity
        let shouldAlignRows = horizontalAlignment != .leading
            && proposedWidth.map { $0.isFinite } == true
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        var rowStartIndex = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                alignRow(
                    positions: &positions,
                    startIndex: rowStartIndex,
                    endIndex: positions.count,
                    rowWidth: x - spacing,
                    availableWidth: proposedWidth
                )
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
                rowStartIndex = positions.count
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
        }

        alignRow(
            positions: &positions,
            startIndex: rowStartIndex,
            endIndex: positions.count,
            rowWidth: x - spacing,
            availableWidth: proposedWidth
        )

        let width = shouldAlignRows ? (proposedWidth ?? maxX) : maxX
        return (positions, CGSize(width: width, height: y + rowHeight))
    }

    private func alignRow(
        positions: inout [CGPoint],
        startIndex: Int,
        endIndex: Int,
        rowWidth: CGFloat,
        availableWidth: CGFloat?
    ) {
        guard
            horizontalAlignment == .center,
            let availableWidth,
            availableWidth.isFinite,
            availableWidth > rowWidth,
            startIndex < endIndex
        else {
            return
        }

        let offset = (availableWidth - rowWidth) / 2
        for index in startIndex..<endIndex {
            positions[index].x += offset
        }
    }
}
