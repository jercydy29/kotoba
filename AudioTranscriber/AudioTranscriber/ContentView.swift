import StoreKit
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

/// Tone sets how the Japanese sounds. Recents, favorites, and the translation cache key on it.
enum TranslationContextTag {
    static let tones = [
        "", "Formal", "Casual", "Gen Z slang", "Osaka-ben", "Casual keigo", "Keigo formal", "Strict keigo", "Easy Japanese"
    ]

    /// Builds from October 7 to 20, 2026 could add a scenario after the tone ("Casual · Flirting").
    /// Scenarios were removed because one left on applied to every later, unrelated phrase.
    private static let retiredScenarios: Set<String> = [
        "About someone", "Asking a favor", "Apologizing", "Venting", "Flirting"
    ]
    private static let retiredSeparator = " · "

    /// The tone of a stored tag, without any retired scenario.
    static func tone(from tag: String?) -> String {
        let trimmed = tag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if retiredScenarios.contains(trimmed) {
            return ""
        }
        guard let range = trimmed.range(of: retiredSeparator, options: .backwards),
              retiredScenarios.contains(String(trimmed[range.upperBound...])) else {
            return trimmed
        }
        return String(trimmed[..<range.lowerBound])
    }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsPeekingOctopus = false
    @ScaledMetric(relativeTo: .largeTitle) private var headerMascotSize: CGFloat = 30
    @State private var showSettings = false
    @State private var showFavorites = false
    @State private var showTranslationHistory = false
    @State private var showCompletionCheck = false
    @State private var dragOffset: CGSize = .zero
    @State private var cancelled = false
    @State private var micGestureState = HoldToRecordGestureState()
    @State private var holdThresholdTask: Task<Void, Never>?
    @State private var micHintDismissalTask: Task<Void, Never>?
    @State private var micHint: String?
    @State private var transcriptionBeforeHold = ""
    @State private var isRecordingPulseDimmed = false
    @State private var hasTriggeredCancelHaptic = false
    @State private var copiedId: String?
    @State private var isSuggestedReplyVisible = true
    @State private var suggestedReplyHistory: [String: [String]] = [:]
    @State private var suggestedReplyCache: [String: SuggestedReplySnapshot] = [:]
    @State private var replyCoachThreads: [String: [ReplyCoachMessage]] = [:]
    @State private var activeReplyCoachSheet: ReplyCoachSheetContext?
    @State private var activeReplyCoachSource = ""
    @AppStorage(KotobaOnboarding.aiConsentKey) private var hasAIConsent = false
    /// A translation, reply, or coach request held back until the user answers the AI permission alert.
    @State private var actionAwaitingConsent: (() -> Void)?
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
    @AppStorage("selectedContextTag") private var selectedContextTag = ""
    @AppStorage("isSubscribed") private var isSubscribed = false
    @State private var freeTranslationUsageCount = 0
    private let freeTranslationQuota = FreeTranslationQuota()
    private let freeTranslationLimit = FreeTranslationQuota.defaultLimit
    private let ratingPromptPolicy = RatingPromptPolicy()
    @Environment(\.requestReview) private var requestReview
    /// Kotoba takes English only (October 20, 2026). Phrases saved in other languages keep their own code.
    private let sourceLanguageCode = SupportedLanguage.english.rawValue
    @State private var showPaywall = false
    @State private var selectedVocabWord: String?
    @State private var selectedVocabReading: String?
    @State private var selectedVocabWordData: JishoWord?
    @State private var selectedVocabDetailContext: VocabularyDetailContext?
    @State private var showWordDetail = false
    @State private var wordDetailPresentationOffset: CGFloat = 0
    @State private var pageSlideDistance: CGFloat = 0
    @State private var showDictionarySheet = false
    /// Wide windows (an unfolded iPhone Duo) keep the dictionary open in a column beside the translator.
    @State private var showsDictionaryColumn = false
    @State private var dictionaryColumnWordRequest: DictionaryWordRequest?
    @State private var isDictionaryColumnSearchFocused = false
    private static let dictionaryColumnMinimumWindowWidth: CGFloat = 700
    private static let dictionaryColumnWidth: CGFloat = 400
    @State private var hasStartedDictionaryDatabasePrewarm = false
    @State private var recentChipsFrame: CGRect = .zero
    @State private var isRecentSwipeSuppressingSelection = false
    @State private var contextInputFrame: CGRect = .zero
    @State private var transcriptionInputFrame: CGRect = .zero
    private let rootCoordinateSpace = "content-view-root"
    private let contextScrollID = "context-card"
    private let transcriptionScrollID = "transcription-card"
    private let translationScrollID = "translation-card"

    private var freeUsesRemaining: Int {
        max(freeTranslationLimit - freeTranslationUsageCount, 0)
    }

    private var featureGate: FeatureAccessGate {
        FeatureAccessGate(isSubscribed: isSubscribed)
    }

    private var isCurrentTranslationSaved: Bool {
        favorites.isTranslationSaved(
            sourceText: speechRecognizer.transcribedText,
            sourceLanguage: sourceLanguageCode,
            contextTag: effectiveContextTag,
            customContext: effectiveCustomContext
        )
    }

    private var shouldSuppressHomeActionForDictionaryInteraction: Bool {
        showDictionarySheet
    }

    private let easyJapaneseContextTag = "Easy Japanese"
    private let contextTags = TranslationContextTag.tones
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = false
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("submitButtonStyle") private var submitButtonStyle = "icon"
#if DEBUG
    /// Debug only: draws the window's safe area. Turn on like `KotobaDebugForcePro` (see
    /// `StoreKitManager`), with the key `KotobaDebugShowSafeArea`, then relaunch.
    @AppStorage("KotobaDebugShowSafeArea") private var showsSafeAreaDebug = false
#endif

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    /// The visible recording control sits inside the existing, larger hold-gesture target.
    private let micVisualSize: CGFloat = KotobaTheme.recordControlSize
    private let micHitTargetSize: CGFloat = 104

    private var bottomBarThemeRefreshID: String {
        "\(appTheme)-\(colorScheme == .dark ? "dark" : "light")"
    }

    /// While the keyboard is up, editing owns the screen; the bottom controls return on dismissal.
    private var isEditingText: Bool {
        isTranscriptionFocused || isContextFocused
    }

    private var sourceScript: KotobaScript {
        KotobaScript.forSourceLanguage(sourceLanguageCode)
    }

    private let cancelThreshold: CGFloat = 80
    private let maxDragRadius: CGFloat = 90
    var body: some View {
        GeometryReader { rootProxy in
            // Scrolled-to sections stop this far below the safe-area edge: the strip behind the clock
            // and battery, or the glass on a Duo with its status bar at the side. `scrollTo` already
            // measures from that edge.
            let scrollClearance: CGFloat = 8
            let topEdgeInset = rootProxy.safeAreaInsets.top < 1 ? KotobaTheme.bareTopEdgeInset : 0
            // An iPhone Duo: folded, no status bar on top; unfolded, wider than any other iPhone.
            let isFoldableWindow = UIDevice.current.userInterfaceIdiom == .phone
                && (topEdgeInset > 0 || rootProxy.size.width >= 600)
            // Typing in a Duo's dictionary column, the page beside it stays put and the keyboard covers its
            // bottom controls, as it covers a tab bar; only the search bar rides up (user decision, October 26, 2026).
            let besideColumnKeyboardRegions: SafeAreaRegions =
                isFoldableWindow && showsDictionaryColumn && isDictionaryColumnSearchFocused ? .keyboard : []
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 28) {
                                headerBar

                                sourceSection
                                    .scrollTarget(transcriptionScrollID, clearance: scrollClearance)

                                if !recentPhrases.phrases.isEmpty {
                                    recentSection
                                }

                                contextSection
                                    .scrollTarget(contextScrollID, clearance: scrollClearance)

                                if let error = speechRecognizer.errorMessage ?? translationService.errorMessage {
                                    errorCallout(error, isSpeechError: speechRecognizer.errorMessage != nil)
                                }

                                if translationService.isTranslating || !translationService.translatedText.isEmpty {
                                    translationSection
                                        .scrollTarget(translationScrollID, clearance: scrollClearance)
                                        .transition(.opacity)
                                }
                            }
                            .kotobaReadingWidth()
                            .kotobaPageInsets()
                            .padding(.top, homeTopPadding(topEdgeInset: topEdgeInset, isFoldableWindow: isFoldableWindow))
                            .padding(.bottom, 32)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        // A solid strip behind the clock and battery, so scrolled text never shows through them.
                        .safeAreaInset(edge: .top, spacing: 0) {
                            Color.clear
                                .frame(height: 0)
                                .background(KotobaTheme.canvas)
                        }
                        .overlay(alignment: .bottom) { peekingOctopus }
                        .onChange(of: isTranscriptionFocused) { isFocused in
                            guard isFocused else { return }
                            revealCard(with: scrollProxy, id: transcriptionScrollID)
                        }
                        .onChange(of: isContextFocused) { isFocused in
                            guard isFocused else { return }
                            revealCard(with: scrollProxy, id: contextScrollID)
                        }
                        // Bring the translation into view as soon as it starts, so "Translating…"
                        // is visible instead of waiting below the Pro callout, and again when it lands.
                        .onChange(of: translationService.isTranslating) { isTranslating in
                            guard isTranslating || !translationService.translatedText.isEmpty,
                                  !isTranscriptionFocused,
                                  !isContextFocused else { return }
                            DispatchQueue.main.async {
                                withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
                                    scrollProxy.scrollTo(translationScrollID, anchor: .top)
                                }
                            }
                        }
                    }

                    if !isEditingText {
                        bottomBar(hugsSafeArea: isFoldableWindow)
                    }
                }
                // Stays mounted under a column page, so the translator keeps its scroll position.
                .accessibilityHidden(isColumnPageVisible)
                .allowsHitTesting(!isColumnPageVisible)
                .contentShape(Rectangle())
                .ignoresSafeArea(besideColumnKeyboardRegions, edges: .bottom)
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if showsDictionaryColumn {
                        HStack(spacing: 0) {
                            KotobaSeparator(axis: .vertical)
                            DictionaryView(
                                isPresented: true,
                                onDismiss: {},
                                onSearchFocusChanged: { isDictionaryColumnSearchFocused = $0 },
                                showsCloseButton: false,
                                wordRequest: dictionaryColumnWordRequest
                            )
                        }
                        .frame(width: Self.dictionaryColumnWidth)
                        .environment(\.kotobaTopEdgeInset, topEdgeInset)
                    }
                }
                // Over the translator only. Padding, not the column's safe-area inset, sets the right
                // edge: navigation containers extend through a safe-area inset, under the dictionary.
                .overlay {
                    columnPage
                        .padding(.trailing, Self.dictionaryColumnWidth)
                        .environment(\.kotobaTopEdgeInset, topEdgeInset)
                        .environment(\.kotobaIgnoredKeyboardRegions, besideColumnKeyboardRegions)
                }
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
            // A wide window shows Favorites in the translator's column instead (`columnPage`).
            // Widening dismisses the sheet without closing Favorites, so only a narrow dismissal clears it.
            .sheet(isPresented: Binding(
                get: { showFavorites && !showsDictionaryColumn },
                set: { isPresented in
                    if !isPresented && !showsDictionaryColumn { showFavorites = false }
                }
            )) {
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
            .fullScreenCover(item: Binding(
                get: { showsDictionaryColumn ? nil : activeReplyCoachSheet },
                set: { context in
                    if context == nil && !showsDictionaryColumn { activeReplyCoachSheet = nil }
                }
            ), onDismiss: {
                // Widening moves the coach into the column and keeps its request running.
                guard activeReplyCoachSheet == nil else { return }
                replyCoachService.cancel()
                activeReplyCoachSource = ""
            }) { context in
                // Full screen like Home, so on a Duo its header starts where Home's does.
                replyCoachSheet(
                    for: context.source,
                    headerTopPadding: isFoldableWindow
                        ? homeTopPadding(topEdgeInset: topEdgeInset, isFoldableWindow: true)
                        : nil
                )
                    .environment(\.kotobaTopEdgeInset, topEdgeInset)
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
                        .environment(\.kotobaTopEdgeInset, topEdgeInset)
                        .offset(x: wordDetailPresentationOffset)
                        .animation(KotobaMotion.move(reduceMotion), value: wordDetailPresentationOffset)
                        .zIndex(1)
                }
            }
#if DEBUG
            .overlay {
                if showsSafeAreaDebug {
                    SafeAreaDebugOverlay(insets: rootProxy.safeAreaInsets, topEdgeInset: topEdgeInset)
                }
            }
#endif
            .sheet(isPresented: Binding(
                get: { actionAwaitingConsent != nil },
                set: { isPresented in if !isPresented { actionAwaitingConsent = nil } }
            )) {
                AIAgreementSheet(
                    onAgree: {
                        let action = actionAwaitingConsent
                        hasAIConsent = true
                        actionAwaitingConsent = nil
                        action?()
                    },
                    onCancel: { actionAwaitingConsent = nil }
                )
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
                    withAnimation(KotobaMotion.fade(reduceMotion)) {
                        showCompletionCheck = true
                    }
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        withAnimation(KotobaMotion.fade(reduceMotion)) {
                            showCompletionCheck = false
                        }
                    }
                }
            }
            .onChange(of: translationService.translatedText) { newValue in
                speechPlayback.stop()
                scheduleParsedTranslationRefresh(for: newValue)
            }
            .onChange(of: isSubscribed) { subscribed in
                // Limit messages from the free plan no longer apply once Pro is active.
                guard subscribed else { return }
                translationService.clearPlanLimitError()
                suggestReplyService.clearPlanLimitError()
                replyCoachService.clearPlanLimitError()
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
            .dictionarySheet(isPresented: $showDictionarySheet)
            // After every sheet and cover, so their bottom controls also sit on a Duo's safe-area edge.
            .environment(\.kotobaBottomHugsSafeArea, isFoldableWindow)
        }
        .onPageSlideDistanceChange { pageSlideDistance = $0 }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= Self.dictionaryColumnMinimumWindowWidth
        } action: { isWide in
            showsDictionaryColumn = isWide
        }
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

        // With the dictionary column open, the word opens there and the translation stays in view.
        if showsDictionaryColumn {
            dictionaryColumnWordRequest = DictionaryWordRequest(
                word: word,
                reading: reading,
                prefetchedWord: selectedVocabWordData,
                vocabularyContext: selectedVocabDetailContext
            )
            return
        }

        guard animateInFromRight, !reduceMotion else {
            wordDetailPresentationOffset = 0
            showWordDetail = true
            return
        }

        wordDetailPresentationOffset = pageSlideDistance
        showWordDetail = true
        withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
            wordDetailPresentationOffset = 0
        }
    }

    private func presentDictionary() {
        isTranscriptionFocused = false
        isContextFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        showDictionarySheet = true
    }

    /// On a wide window, Favorites and Reply Coach open in the translator's column, beside the
    /// dictionary, instead of a sheet and a full-screen cover. Done returns to the translator.
    private var isColumnPageVisible: Bool {
        showsDictionaryColumn && (activeReplyCoachSheet != nil || showFavorites)
    }

    @ViewBuilder
    private var columnPage: some View {
        if showsDictionaryColumn {
            Group {
                if let context = activeReplyCoachSheet {
                    replyCoachSheet(for: context.source)
                        .id(context.id)
                } else if showFavorites {
                    FavoritesView(
                        onSelectTranslation: { translation in
                            restoreSavedTranslation(translation)
                        },
                        onClose: { showFavorites = false },
                        onOpenWord: { request in
                            dictionaryColumnWordRequest = request
                        }
                    )
                }
            }
            .environment(\.isBesideDictionaryColumn, true)
        }
    }

    /// Home's space above the header. Folded or unfolded wide, a Duo has its status bar at the side,
    /// so Home takes the page headers' 16 pt plus the bare-edge inset and lines up with the dictionary
    /// column; unfolded tall, the title row sits on the safe-area edge (user decisions, October 26, 2026).
    private func homeTopPadding(topEdgeInset: CGFloat, isFoldableWindow: Bool) -> CGFloat {
        if topEdgeInset > 0 { return 16 + topEdgeInset }
        return isFoldableWindow ? 0 : KotobaTheme.rootTopInset
    }

    // MARK: - Header

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                // Zero stack spacing: the Spacer alone sets the gap. From the right: Settings,
                // History, then the free uses left (user decision, October 1, 2026).
                HStack(alignment: .center, spacing: 0) {
                    headerBrand
                    Spacer(minLength: 12)
                    HStack(spacing: 4) {
                        quotaButton
                        historyButton
                        settingsButton
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        headerBrand
                        Spacer(minLength: 12)
                        HStack(spacing: 4) {
                            historyButton
                            settingsButton
                        }
                    }
                    quotaButton
                }
            }

            Text("Speak, translate, and learn")
                .kotobaFont(.meta)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headerTitle: some View {
        Text("Kotoba")
            .kotobaFont(.rootTitle)
            .foregroundStyle(KotobaTheme.textPrimary)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
            .onLongPressGesture(minimumDuration: 0.6, perform: peekOctopus)
    }

    private var headerBrand: some View {
        HStack(alignment: .center, spacing: 8) {
            headerTitle
            KotobaMascot(pose: .wave, size: headerMascotSize)
        }
    }

    private var historyButton: some View {
        KotobaIconButton(icon: .history, label: "Translation history", size: 20) {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            showTranslationHistory = true
        }
    }

    private var settingsButton: some View {
        KotobaIconButton(icon: .settings, label: "Settings", size: 20) {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            showSettings = true
        }
    }

    /// Easter egg: a long press on the title lets the octopus peek up over the bottom controls.
    /// It ignores touches and leaves on its own, so it never blocks the page.
    private var peekingOctopus: some View {
        ZStack(alignment: .bottomTrailing) {
            if showsPeekingOctopus {
                KotobaMascot(pose: .peek, size: 112)
                    .padding(.trailing, 32)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .clipped()
        .allowsHitTesting(false)
    }

    private func peekOctopus() {
        guard !showsPeekingOctopus else { return }
        let animation: Animation = reduceMotion ? KotobaMotion.fade(true) : .easeOut(duration: 0.25)
        withAnimation(animation) { showsPeekingOctopus = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            withAnimation(animation) { showsPeekingOctopus = false }
        }
    }

    @ViewBuilder
    private var quotaButton: some View {
        if !isSubscribed {
            Button {
                showPaywall = true
            } label: {
                // Short so it fits beside History and Settings; VoiceOver keeps the full sentence.
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(freeUsesRemaining)")
                        .kotobaFont(.control, weight: .semibold)
                        .monospacedDigit()
                    Text("left")
                        .kotobaFont(.control)
                }
                .foregroundStyle(freeUsesRemaining <= 1 ? KotobaTheme.warningText : KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
            .accessibilityLabel("\(freeUsesRemaining) free \(freeUsesRemaining == 1 ? "translation" : "translations") left today")
            .accessibilityHint("Shows Kotoba Pro")
        }
    }

    // MARK: - Recent Phrases

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            KotobaSectionHeading("Recent")

            KotobaEdgeScrollRow {
                HStack(spacing: 8) {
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
                                .kotobaFont(.listPreview, script: KotobaScript.forSourceLanguage(phrase.sourceLanguage))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 220, alignment: .leading)
                        }
                        .buttonStyle(KotobaChoiceStyle(isSelected: false))
                        .accessibilityHint("Restores this translation")
                    }
                }
                .padding(.vertical, 1)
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

    // MARK: - Context

    private var contextSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Menu {
                Picker("Tone", selection: contextToneSelection) {
                    ForEach(contextTags, id: \.self) { tag in
                        Text(tag.isEmpty ? "Neutral" : tag).tag(tag)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    KotobaSymbol(.quote, size: 16)
                        .foregroundStyle(KotobaTheme.textSecondary)
                    Text("Context")
                        .kotobaFont(.sectionHeading)
                        .foregroundStyle(KotobaTheme.textPrimary)
                    // Brand red marks context that is shaping the translation; neutral stays quiet.
                    Text(appliedContextSummary ?? "Neutral")
                        .kotobaFont(.property)
                        .foregroundStyle(appliedContextSummary == nil ? KotobaTheme.textSecondary : KotobaTheme.link)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    KotobaSymbol(.chevronDown, size: 16)
                        .foregroundStyle(KotobaTheme.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Context, \(appliedContextSummary ?? "Neutral")")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Choose a tone")

            customContextEditor
        }
    }

    private var contextToneSelection: Binding<String> {
        Binding(
            get: { normalizedContextTag },
            set: { tag in
                guard normalizedContextTag != tag else { return }
                recentPhraseContextRestoration.invalidate()
                selectedContextTag = tag
                triggerContextRetranslation(immediate: true)
            }
        )
    }

    private var customContextEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isSubscribed {
                Text("Custom context")
                    .kotobaFont(.control)
                    .foregroundStyle(KotobaTheme.textPrimary)

                HStack(alignment: .top, spacing: 8) {
                    ZStack(alignment: .topTrailing) {
                        TextField(
                            "Custom context",
                            text: $translationContext,
                            prompt: kotobaPrompt("e.g. talking to my manager"),
                            axis: .vertical
                        )
                        .kotobaFont(.body)
                        .textInputAutocapitalization(.never)
                        .lineLimit(1...6)
                        .submitLabel(.done)
                        .focused($isContextFocused)
                        .onChange(of: translationContext) { newValue in
                            recentPhraseContextRestoration.invalidateIfCustomContextDraftChanged(to: newValue)
                            if newValue.count > 500 {
                                translationContext = String(newValue.prefix(500))
                            }
                        }
                        // A pasted note keeps its words apart and waits for Set or Return.
                        .kotobaReturnKey(text: $translationContext) {
                            isContextFocused = false
                            applyCustomContext()
                        }
                        .onSubmit {
                            isContextFocused = false
                            applyCustomContext()
                        }
                        .padding(.vertical, 12)
                        .padding(.trailing, translationContext.isEmpty ? 0 : 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .kotobaField(focused: isContextFocused)

                        if !translationContext.isEmpty {
                            KotobaIconButton(icon: .clear, label: "Clear custom context", tint: KotobaTheme.textSecondary) {
                                recentPhraseContextRestoration.invalidate()
                                translationContext = ""
                                appliedCustomContext = ""
                                triggerContextRetranslation(immediate: true)
                            }
                            .padding(.top, 2)
                            .padding(.trailing, 2)
                        }
                    }
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: InputFramePreferenceKey.self,
                                value: ["context": proxy.frame(in: .named(rootCoordinateSpace))]
                            )
                        }
                    )
                    .onTapGesture {
                        isContextFocused = true
                    }

                    Button("Set") {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        guard featureGate.proFeatureDecision() == .allowed else {
                            showPaywall = true
                            return
                        }
                        isContextFocused = false
                        applyCustomContext()
                    }
                    .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 48))
                    .accessibilityLabel("Set custom context")
                }
            } else {
                // One quiet row on the free plan, not a field that redirects; Kotoba Pro explains the feature.
                Button {
                    showPaywall = true
                } label: {
                    HStack(spacing: 8) {
                        Text("Custom context")
                            .kotobaFont(.control)
                            .foregroundStyle(KotobaTheme.textPrimary)
                        KotobaTag(text: "Pro", icon: .lock)
                        Spacer(minLength: 8)
                        KotobaSymbol(.chevronRight, size: 16)
                            .foregroundStyle(KotobaTheme.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Custom context, included with Kotoba Pro")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows Kotoba Pro")
            }
        }
    }

    // MARK: - Source

    private var showsSourceClearButton: Bool {
        !speechRecognizer.transcribedText.isEmpty && !speechRecognizer.isRecording
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                TextField(
                    "Phrase to translate",
                    text: $speechRecognizer.transcribedText,
                    prompt: kotobaPrompt("Type a phrase to translate…"),
                    axis: .vertical
                )
                .kotobaFont(.body, script: sourceScript)
                .focused($isTranscriptionFocused)
                .textInputAutocapitalization(.never)
                .lineLimit(1...8)
                .submitLabel(.done)
                .onChange(of: speechRecognizer.transcribedText) { newValue in
                    recentPhraseContextRestoration.invalidateIfSourceChanged(to: newValue)
                    if newValue.count > 500 {
                        speechRecognizer.transcribedText = String(newValue.prefix(500))
                    }
                }
                // A paste with line breaks stays in the field instead of spending a translation.
                .kotobaReturnKey(text: $speechRecognizer.transcribedText) {
                    submitTranscription()
                }
                .onSubmit {
                    submitTranscription()
                }
                .padding(.vertical, 12)
                .padding(.trailing, showsSourceClearButton ? 34 : 0)
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture {
                    isTranscriptionFocused = true
                }
                .kotobaField(focused: isTranscriptionFocused, minHeight: 96)

                if showsSourceClearButton {
                    KotobaIconButton(
                        icon: translationService.isTranslating ? .close : .clear,
                        label: translationService.isTranslating ? "Cancel translation" : "Clear text",
                        tint: KotobaTheme.textSecondary
                    ) {
                        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                        if translationService.isTranslating {
                            translationService.cancelTranslation()
                        } else {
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
                    .padding(.top, 2)
                    .padding(.trailing, 2)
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

            HStack(alignment: .center, spacing: 12) {
                // Recording status takes the counter's place, so the field doesn't move when recording starts.
                if showsRecordingStatus {
                    recordingStatusTag
                } else if !speechRecognizer.transcribedText.isEmpty {
                    Text("\(speechRecognizer.transcribedText.count)/500")
                        .kotobaFont(.meta)
                        .monospacedDigit()
                        .foregroundStyle(speechRecognizer.transcribedText.count > 450 ? KotobaTheme.warningText : KotobaTheme.textSecondary)
                        .accessibilityLabel("\(speechRecognizer.transcribedText.count) of 500 characters")
                }

                Spacer(minLength: 8)

                // Always present, so the row keeps its height as text comes and goes.
                translateButton
                    .disabled(!canSubmitTranscription)
            }
        }
    }

    private var showsRecordingStatus: Bool {
        isCancelling || speechRecognizer.isRecording || speechRecognizer.isFinalizing
    }

    private var canSubmitTranscription: Bool {
        !showsRecordingStatus && !speechRecognizer.transcribedText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private var recordingStatusTag: some View {
        if isCancelling {
            KotobaTag(text: "Release to cancel", icon: .close)
        } else if speechRecognizer.isRecording {
            KotobaTag(text: "Recording", tone: .danger, icon: .mic)
        } else if speechRecognizer.isFinalizing {
            KotobaTag(text: "Transcribing…")
        }
    }

    @ViewBuilder
    private var translateButton: some View {
        let isTranslating = translationService.isTranslating
        Group {
            if submitButtonStyle == "text" {
                Button {
                    guard !isTranslating else { return }
                    submitTranscription()
                } label: {
                    HStack(spacing: 8) {
                        if isTranslating {
                            translateButtonSpinner
                        }
                        Text(isTranslating ? "Translating…" : "Translate")
                    }
                }
            } else {
                Button {
                    guard !isTranslating else { return }
                    submitTranscription()
                } label: {
                    if isTranslating {
                        translateButtonSpinner
                    } else {
                        KotobaSymbol(.arrowUp, size: 20)
                    }
                }
            }
        }
        .buttonStyle(.kotoba(.primary, fullWidth: false, minHeight: 44))
        // Stays at full strength while busy, so the spinner reads as progress rather than a dead button.
        .allowsHitTesting(!isTranslating)
        .accessibilityLabel(isTranslating ? "Translating" : "Translate")
        .accessibilityAddTraits(isTranslating ? .updatesFrequently : [])
    }

    private var translateButtonSpinner: some View {
        ProgressView()
            .controlSize(.small)
            .tint(KotobaTheme.onAction)
            .frame(width: 20, height: 20)
    }

    // MARK: - Translation

    @ViewBuilder
    private var translationSection: some View {
        if translationService.translatedText.isEmpty && translationService.isTranslating {
            VStack(alignment: .leading, spacing: 8) {
                KotobaSectionHeading("Translation")
                HStack(spacing: 12) {
                    KotobaLoadingLine(text: "Translating…")
                    Spacer(minLength: 8)
                    Button("Cancel") {
                        translationService.cancelTranslation()
                    }
                    .buttonStyle(.kotobaTertiary)
                    .accessibilityLabel("Cancel translation")
                }
            }
        } else if !translationService.translatedText.isEmpty {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    KotobaSectionHeading("Translation") {
                        if translationService.isTranslating {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Updating translation")
                        } else if showCompletionCheck {
                            KotobaSymbol(.checkCircle, size: 18, label: "Translation complete")
                                .foregroundStyle(KotobaTheme.successText)
                        }
                    }

                    if let japanese = filteredSections.first(where: { $0.kind == .japanese }) {
                        FuriganaSentenceText(
                            text: japanese.content,
                            tokens: japanese.furiganaTokens,
                            baseStyle: .learning,
                            rubyStyle: .ruby
                        )

                        japaneseActionBar(for: japanese.content)

                        // The result belongs beside the Reply action that requested it.
                        if !suggestReplyService.suggestedReply.isEmpty || suggestReplyService.isLoading || suggestReplyService.errorMessage != nil {
                            suggestedReplySection(japanese: japanese.content)
                                .padding(.top, 8)
                        }
                    }
                }

                ForEach(filteredSections.filter { $0.kind != .japanese }) { section in
                    translationBlock(for: section)
                }

                if let japanese = filteredSections.first(where: { $0.kind == .japanese })?.content {
                    replyCoachButton(japanese: japanese)
                }
            }
        }
    }

    @ViewBuilder
    private func translationBlock(for section: TranslationSection) -> some View {
        if section.kind == .vocabulary {
            VStack(alignment: .leading, spacing: 4) {
                KotobaSectionHeading("Key vocabulary")
                vocabularyList(for: section)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                KotobaSectionHeading(section.kind.displayTitle) {
                    KotobaIconButton(
                        icon: copiedId == section.id ? .check : .copy,
                        label: copiedId == section.id ? "Copied \(section.kind.displayTitle)" : "Copy \(section.kind.displayTitle)"
                    ) {
                        copyTranslationContent(section.content, id: section.id)
                    }
                }

                Text(section.content)
                    .kotobaFont(.body)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private func japaneseActionBar(for japanese: String) -> some View {
        let isSpeaking = speechPlayback.isSpeaking && speechPlayback.activeText == japanese
        let isCopied = copiedId == "japanese"
        let proHint = isSubscribed ? "" : "Included with Kotoba Pro"

        return FlowLayout(spacing: 4, lineSpacing: 4) {
            KotobaInlineAction(
                title: isSpeaking ? "Stop" : "Listen",
                icon: isSpeaking ? .stop : .speaker,
                isSelected: isSpeaking,
                accessibilityLabel: isSpeaking ? "Stop reading Japanese" : "Read Japanese aloud"
            ) {
                guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                speechPlayback.toggleJapaneseSpeech(for: japanese)
            }

            KotobaInlineAction(
                title: isCopied ? "Copied" : "Copy",
                icon: isCopied ? .check : .copy,
                accessibilityLabel: isCopied ? "Copied Japanese" : "Copy Japanese"
            ) {
                copyTranslationContent(japanese, id: "japanese")
            }

            KotobaInlineAction(
                title: isCurrentTranslationSaved ? "Saved" : "Save",
                icon: isCurrentTranslationSaved ? .heartFill : .heart,
                isSelected: isCurrentTranslationSaved,
                accessibilityLabel: isCurrentTranslationSaved ? "Saved. Remove from favorites" : "Save to favorites"
            ) {
                toggleCurrentTranslationSaved()
            }
            .accessibilityHint(proHint)

            KotobaInlineAction(title: "Reply", icon: .reply, accessibilityLabel: "Suggest reply") {
                generateSuggestedReply(japanese: japanese)
            }
            .disabled(suggestReplyService.isLoading)
            .accessibilityHint(proHint)
        }
        .padding(.leading, -10)
    }

    private func toggleCurrentTranslationSaved() {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
        guard featureGate.proFeatureDecision() == .allowed else {
            showPaywall = true
            return
        }
        favorites.toggleTranslation(
            sourceText: speechRecognizer.transcribedText,
            translatedText: translationService.translatedText,
            sourceLanguage: sourceLanguageCode,
            contextTag: effectiveContextTag,
            customContext: effectiveCustomContext
        )
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func suggestedReplySection(japanese: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KotobaSectionHeading("Suggested reply")

            if !suggestReplyService.suggestedReply.isEmpty && isSuggestedReplyVisible {
                FuriganaSentenceText(
                    text: suggestReplyService.suggestedReply,
                    baseStyle: KotobaTextStyle.body.weight(.medium),
                    rubyStyle: .ruby
                )

                if !suggestReplyService.suggestedTranslation.isEmpty {
                    Text(suggestReplyService.suggestedTranslation)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

                FlowLayout(spacing: 4, lineSpacing: 4) {
                    KotobaInlineAction(title: "Suggest another", icon: .retry) {
                        requestSuggestReply(japanese: japanese)
                    }

                    KotobaInlineAction(
                        title: copiedId == "suggestedReply" ? "Copied" : "Copy",
                        icon: copiedId == "suggestedReply" ? .check : .copy,
                        accessibilityLabel: copiedId == "suggestedReply" ? "Copied suggested reply" : "Copy suggested reply"
                    ) {
                        copyTranslationContent(suggestReplyService.suggestedReply, id: "suggestedReply")
                    }
                }
                .padding(.leading, -10)
            } else if !suggestReplyService.suggestedReply.isEmpty {
                Button {
                    withKotobaAnimation(KotobaMotion.expand(reduceMotion)) { isSuggestedReplyVisible = true }
                } label: {
                    KotobaLinkLabel(title: "Show suggested reply", icon: .chevronDown)
                }
                .buttonStyle(.plain)
            } else if suggestReplyService.isLoading {
                KotobaLoadingLine(text: "Creating a natural reply…")
                    .frame(minHeight: 44, alignment: .leading)
            } else if let error = suggestReplyService.errorMessage {
                KotobaCallout(icon: .alert, tone: .danger) {
                    Text(error)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    generateSuggestedReplyButton(japanese: japanese, title: "Try again")
                }
            }
        }
    }

    private func generateSuggestedReplyButton(japanese: String, title: String) -> some View {
        Button {
            generateSuggestedReply(japanese: japanese)
        } label: {
            Label(title, icon: .sparkles)
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
        .disabled(suggestReplyService.isLoading)
        .accessibilityHint(isSubscribed ? "" : "Included with Kotoba Pro")
    }

    private func generateSuggestedReply(japanese: String) {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
        guard featureGate.proFeatureDecision() == .allowed else {
            showPaywall = true
            return
        }
        requestSuggestReply(japanese: japanese)
    }

    private func replyCoachButton(japanese: String) -> some View {
        Button {
            guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
            guard featureGate.proFeatureDecision() == .allowed else {
                showPaywall = true
                return
            }
            toggleReplyCoach(for: japanese)
        } label: {
            Label("Reply Coach", icon: .conversation)
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
        .accessibilityLabel("Open reply coach")
        .accessibilityHint(isSubscribed ? "" : "Included with Kotoba Pro")
    }

    private func replyCoachSheet(for japanese: String, headerTopPadding: CGFloat? = nil) -> some View {
        ReplyCoachSheetView(
            messages: replyCoachMessages(for: japanese),
            isActive: activeReplyCoachSource == japanese,
            isLoading: replyCoachService.isLoading,
            errorMessage: replyCoachService.errorMessage,
            nextSpeaker: nextReplyCoachSpeaker(for: japanese),
            canRequestSuggestion: canRequestReplyCoachSuggestion(for: japanese),
            canClearThread: canClearReplyCoachThread(for: japanese),
            isFinished: isReplyCoachFinished(for: japanese),
            colorScheme: colorScheme,
            headerTopPadding: headerTopPadding,
            onAppear: {
                ensureReplyCoachThread(for: japanese)
            },
            onClose: {
                activeReplyCoachSheet = nil
                // The cover ends the session in its onDismiss; the column has no dismissal.
                if showsDictionaryColumn {
                    replyCoachService.cancel()
                    activeReplyCoachSource = ""
                }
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
        guard hasAIConsent else {
            actionAwaitingConsent = { requestSuggestReply(japanese: japanese) }
            return
        }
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
#if DEBUG
        if replyCoachThreads[japanese] == nil, let replies = debugReplyCoachReplies(for: japanese) {
            replyCoachThreads[japanese] = [
                ReplyCoachMessage(
                    speaker: initialReplyCoachSpeaker(),
                    japanese: japanese,
                    translation: initialReplyCoachTranslation()
                )
            ] + replies
            return
        }
#endif
        if var messages = replyCoachThreads[japanese], !messages.isEmpty {
            if (messages[0].translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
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
                speaker: initialReplyCoachSpeaker(),
                japanese: japanese,
                translation: initialReplyCoachTranslation()
            )
        ]
    }

#if DEBUG
    /// Debug only: replays a Reply Coach conversation recorded on a device, for screenshots on
    /// simulators, which have no App Attest and so get no suggestions. Turn on like
    /// `KotobaDebugForcePro` (see `StoreKitManager`), with the key `KotobaDebugReplyCoachThread` set
    /// to a JSON string `{"source": "<Japanese translation>", "replies": [{"speaker": "them" or "me",
    /// "japanese": "…", "translation": "…", "ends": true}]}`, then relaunch and tap Reply on that translation.
    private func debugReplyCoachReplies(for japanese: String) -> [ReplyCoachMessage]? {
        guard let json = UserDefaults.standard.string(forKey: "KotobaDebugReplyCoachThread"),
              let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              (object["source"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == japanese,
              let replies = object["replies"] as? [[String: Any]] else { return nil }
        return replies.compactMap { reply in
            guard let speaker = (reply["speaker"] as? String).flatMap(ReplyCoachSpeaker.init(rawValue:)),
                  let text = reply["japanese"] as? String else { return nil }
            return ReplyCoachMessage(
                speaker: speaker,
                japanese: text,
                translation: reply["translation"] as? String,
                endsConversation: reply["ends"] as? Bool ?? false
            )
        }
    }
#endif

    private func replyCoachMessages(for japanese: String) -> [ReplyCoachMessage] {
        replyCoachThreads[japanese] ?? [
            ReplyCoachMessage(
                speaker: initialReplyCoachSpeaker(),
                japanese: japanese,
                translation: initialReplyCoachTranslation()
            )
        ]
    }

    /// The translation opens the practice conversation. When the user typed in their
    /// own language, it is what they want to say, so it is "Me" and the other person
    /// answers next. Japanese input is usually a message they received, so it is "Them".
    private func initialReplyCoachSpeaker() -> ReplyCoachSpeaker {
        let containsKana = speechRecognizer.transcribedText.unicodeScalars.contains {
            (0x3040...0x30FF).contains($0.value)
        }
        return containsKana ? .them : .me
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
        !replyCoachService.isLoading
            && !replyCoachMessages(for: japanese).isEmpty
            && !isReplyCoachFinished(for: japanese)
    }

    private func isReplyCoachFinished(for japanese: String) -> Bool {
        let messages = replyCoachMessages(for: japanese)
        return messages.last?.endsConversation == true
            || messages.count >= ReplyCoachMessage.maxThreadMessages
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
        withAnimation(KotobaMotion.fade(reduceMotion)) {
            replyCoachThreads[trimmed] = [
                ReplyCoachMessage(
                    speaker: initialReplyCoachSpeaker(),
                    japanese: trimmed,
                    translation: initialReplyCoachTranslation()
                )
            ]
        }
    }

    private func startReplyCoachSuggestion(for japanese: String) {
        let trimmed = japanese.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard hasAIConsent else {
            actionAwaitingConsent = { startReplyCoachSuggestion(for: japanese) }
            return
        }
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
                    translation: suggestion.translation,
                    endsConversation: suggestion.endsConversation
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
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(section.vocabularyEntries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    KotobaSeparator()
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

        return HStack(alignment: .center, spacing: 8) {
            Button {
                presentWordDetail(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(parsed.word)
                        .kotobaFont(.listTitle, weight: .semibold)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !parsed.reading.isEmpty && parsed.reading != parsed.word {
                        Text(parsed.reading)
                            .kotobaFont(.listPreview)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !parsed.meaning.isEmpty {
                        Text(parsed.meaning)
                            .kotobaFont(.listPreview)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(KotobaPressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens word details")

            // A filled heart marks a saved word; the selected fill would only repeat it.
            KotobaIconButton(
                icon: isWordSaved ? .heartFill : .heart,
                label: isWordSaved ? "Saved. Remove \(parsed.word) from saved words" : "Save \(parsed.word)"
            ) {
                guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
                guard featureGate.proFeatureDecision() == .allowed else {
                    showPaywall = true
                    return
                }
                favorites.toggleWord(
                    word: parsed.favoriteWord,
                    reading: parsed.favoriteReading,
                    meaning: parsed.favoriteMeaning,
                    alternateWord: parsed.word,
                    alternateReading: parsed.reading
                )
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            .accessibilityAddTraits(isWordSaved ? .isSelected : [])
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

    // MARK: - Focus

    /// Keeps the focused editor visible above the keyboard. Immediate under Reduce Motion.
    private func revealCard(with scrollProxy: ScrollViewProxy, id: String) {
        withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
            scrollProxy.scrollTo(id, anchor: .top)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard isTranscriptionFocused || isContextFocused else { return }
            withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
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
        // Nothing is sent to the AI provider until the user allows it (DeepSeek's terms and
        // Japan's rules on sharing personal data abroad both require consent).
        guard hasAIConsent else {
            actionAwaitingConsent = {
                requestTranslation(for: text, consumeUsage: consumeUsage, resetOutput: resetOutput, recordRecent: recordRecent)
            }
            return
        }

        suggestReplyService.cancel()
        replyCoachService.cancel()
        activeReplyCoachSheet = nil
        activeReplyCoachSource = ""

        let contextTag = effectiveContextTag
        let customContext = effectiveCustomContext
        let context = composedTranslationContext(contextTag: contextTag, customContext: customContext)
        let showVocabulary = true
        let sourceLanguage = sourceLanguageCode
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

        let requestGate = featureGate
        if consumeUsage, requestGate.translationDecision(quota: freeTranslationQuota) == .paywall {
            refreshFreeTranslationQuota()
            showPaywall = true
            return
        }
        refreshFreeTranslationQuota()

        contextRetranslationTask?.cancel()
        translationService.cancelTranslation(clearOutput: resetOutput)
        translationService.currentTask = Task { @MainActor in
            await translationService.translate(
                text: trimmedText,
                tone: contextTag,
                context: customContext,
                showVocabulary: showVocabulary,
                sourceLanguage: sourceLanguage,
                resetOutput: resetOutput
            )

            guard !Task.isCancelled else { return }
            guard translationService.errorMessage == nil else { return }
            guard !translationService.translatedText.isEmpty else { return }

            if consumeUsage {
                requestGate.recordSuccessfulTranslation(quota: freeTranslationQuota)
                refreshFreeTranslationQuota()
            }
            ratingPromptPolicy.recordSuccessfulTranslation()
            scheduleRatingPromptIfDue()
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

    /// Asks for an App Store rating a moment after a translation lands, never from a tap and never
    /// over a sheet, the paywall, onboarding, the keyboard, or a recording. Nothing is offered in
    /// return (App Review Guideline 3.2.2). Settings keeps its own "Rate on the App Store" link.
    private func scheduleRatingPromptIfDue() {
        let appVersion = RatingPromptPolicy.currentAppVersion
        guard ratingPromptPolicy.shouldRequestReview(appVersion: appVersion) else { return }

        Task { @MainActor in
            // Let the completion check and haptic finish first.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard isClearForRatingPrompt,
                  ratingPromptPolicy.shouldRequestReview(appVersion: appVersion) else { return }
            ratingPromptPolicy.recordReviewRequest(appVersion: appVersion)
            requestReview()
        }
    }

    /// Checked when the delayed prompt fires, not when the translation lands.
    private var isClearForRatingPrompt: Bool {
        UIApplication.shared.applicationState == .active
            && UserDefaults.standard.bool(forKey: KotobaOnboarding.completedKey)
            && !showPaywall
            && !showSettings
            && !showFavorites
            && !showTranslationHistory
            && !showDictionarySheet
            && !showWordDetail
            && activeReplyCoachSheet == nil
            && actionAwaitingConsent == nil
            && !isTranscriptionFocused
            && !isContextFocused
            && micGestureState.phase == .idle
            && !speechRecognizer.isRecording
            && !speechRecognizer.isFinalizing
            && !translationService.isTranslating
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
        speechRecognizer.transcribedText = phrase.sourceText
        translationService.translatedText = phrase.translatedText
        translationService.errorMessage = nil
        restoreSuggestedReply(for: suggestedReplySource(from: phrase.translatedText))
        let restoredCustomContext = phrase.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        applyContextTag(phrase.contextTag)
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
            sourceLanguage: sourceLanguageCode,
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
        speechRecognizer.transcribedText = translation.sourceText
        translationService.translatedText = translation.translatedText
        translationService.errorMessage = nil
        restoreSuggestedReply(for: suggestedReplySource(from: translation.translatedText))
        let restoredCustomContext = translation.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        applyContextTag(translation.contextTag)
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
            sourceLanguage: sourceLanguageCode,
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

    private func applyContextTag(_ contextTag: String?) {
        selectedContextTag = TranslationContextTag.tone(from: contextTag)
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

    private func copyTranslationContent(_ text: String, id: String) {
        guard !shouldSuppressHomeActionForDictionaryInteraction else { return }
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(KotobaMotion.quick(reduceMotion)) { copiedId = id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(KotobaMotion.quick(reduceMotion)) {
                if copiedId == id { copiedId = nil }
            }
        }
    }

    // MARK: - Errors

    private func errorCallout(_ message: String, isSpeechError: Bool) -> some View {
        let isNoSpeech = message == "No speech detected."
        let needsPermission = message.localizedCaseInsensitiveContains("permission denied")
        let canRetryTranslation = !isSpeechError
            && !translationService.isTranslating
            && !speechRecognizer.transcribedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (message.localizedCaseInsensitiveContains("try again")
                || message.hasPrefix("Connection failed")
                || message == "No response from server.")

        return KotobaCallout(icon: isNoSpeech ? .info : .alert, tone: isNoSpeech ? .warning : .danger) {
            HStack(alignment: .top, spacing: 8) {
                Text(message)
                    .kotobaFont(.listPreview)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // The full 44 pt target overlaps the callout's padding, so the row stays one line tall.
                KotobaIconButton(icon: .close, label: "Dismiss message", size: 16, tint: KotobaTheme.textSecondary) {
                    if isSpeechError {
                        speechRecognizer.errorMessage = nil
                    } else {
                        translationService.errorMessage = nil
                    }
                }
                .padding(.vertical, -12)
                .padding(.trailing, -10)
            }

            if needsPermission {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
                .accessibilityHint("Opens Kotoba in the Settings app to allow access")
            } else if isNoSpeech {
                Text("Hold the microphone while you speak, or type your phrase.")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if canRetryTranslation {
                Button("Try again") {
                    submitTranscription()
                }
                .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
                .accessibilityLabel("Try translating again")
            }
        }
    }

    // MARK: - Bottom Controls

    /// An opaque, separated control area. It sits below the scroll view, so content
    /// always scrolls above it rather than underneath it.
    private func bottomBar(hugsSafeArea: Bool) -> some View {
        VStack(spacing: 0) {
            KotobaSeparator()

            // Favorites and Dictionary sit centered in the halves on either side of the mic,
            // so the bar is balanced; Settings lives in the header (user decision, October 1, 2026).
            // On a Duo the mic's circle sits on the safe-area edge and they stay level with it.
            ZStack(alignment: hugsSafeArea ? .bottom : .center) {
                micButton(hugsSafeArea: hugsSafeArea)

                HStack(alignment: .center, spacing: 0) {
                    bottomItem(title: "Favorites", icon: .heart) {
                        if featureGate.proFeatureDecision() == .allowed {
                            showFavorites = true
                        } else {
                            showPaywall = true
                        }
                    }
                    .accessibilityHint(isSubscribed ? "" : "Included with Kotoba Pro")
                    .frame(maxWidth: .infinity)

                    Spacer(minLength: micHitTargetSize)
                        .frame(maxWidth: micHitTargetSize)

                    if showsDictionaryColumn {
                        // The dictionary is already open beside the translator; keep the mic centered.
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    } else {
                        bottomItem(title: "Dictionary", icon: .dictionary, isActive: showDictionarySheet) {
                            presentDictionary()
                        }
                        .accessibilityLabel("Open dictionary")
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: hugsSafeArea ? micVisualSize : nil)
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
        .id(bottomBarThemeRefreshID)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .background(KotobaTheme.canvas.ignoresSafeArea(edges: .bottom))
    }

    private func bottomItem(
        title: String,
        icon: KotobaIcon,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                KotobaSymbol(icon, size: 20)
                Text(title)
                    .kotobaFont(.tag)
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isActive ? KotobaTheme.textPrimary : KotobaTheme.textSecondary)
            .frame(minWidth: 64, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle(radius: KotobaTheme.controlRadius))
        // Like a tab bar, the control row keeps its size at accessibility text sizes; the
        // large-content viewer shows the enlarged label and icon on long press.
        .accessibilityShowsLargeContentViewer {
            Label(title, menuIcon: icon)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Recording Control

    private func micButton(hugsSafeArea: Bool) -> some View {
        ZStack {
            Circle()
                .fill(micFill)
                .frame(width: micVisualSize, height: micVisualSize)

            micGlyph
        }
        // On a Duo the circle sits on the safe-area edge, and the touch ring stops at the circle's
        // bottom so it never reaches into the home-indicator band (user decision, October 26, 2026).
        .frame(
            width: micHitTargetSize,
            height: hugsSafeArea ? (micHitTargetSize + micVisualSize) / 2 : micHitTargetSize,
            alignment: hugsSafeArea ? .bottom : .center
        )
        .contentShape(MicTouchShape())
        // The control follows the user's actual cancellation drag and returns without bounce.
        .offset(x: isMicGestureActive ? clampedDragOffset.width : 0,
                y: isMicGestureActive ? clampedDragOffset.height : 0)
        .animation(isMicGestureActive ? nil : KotobaMotion.move(reduceMotion), value: dragOffset)
        .overlay(alignment: .top) {
            if let micHint {
                Text(micHint)
                    .kotobaFont(.meta, weight: .medium)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(KotobaTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous)
                            .strokeBorder(KotobaTheme.controlBorder.opacity(0.6))
                    }
                    .fixedSize()
                    .offset(y: -40)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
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
        .onChange(of: speechRecognizer.isRecording) { _ in
            updateRecordingPulse()
        }
        .onChange(of: reduceMotion) { _ in
            updateRecordingPulse()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Record speech")
        .accessibilityValue(micAccessibilityValue)
        .accessibilityHint("Double tap to start or stop recording. Touch and hold when using the onscreen button.")
        .accessibilityAction {
            toggleAccessibleRecording()
        }
    }

    @ViewBuilder
    private var micGlyph: some View {
        if isCancelling {
            KotobaSymbol(.close, size: 26)
                .foregroundStyle(KotobaTheme.textPrimary)
        } else if speechRecognizer.isRecording {
            KotobaSymbol(.mic, size: 26)
                .foregroundStyle(KotobaTheme.onAction)
                .opacity(isRecordingPulseDimmed ? 0.55 : 1)
        } else if speechRecognizer.isFinalizing && !isMicGestureActive {
            ProgressView()
                .tint(KotobaTheme.onAction)
        } else {
            KotobaSymbol(.mic, size: 26)
                .foregroundStyle(KotobaTheme.onAction)
        }
    }

    /// A bounded opacity pulse while recording; static under Reduce Motion.
    private func updateRecordingPulse() {
        guard speechRecognizer.isRecording, !reduceMotion else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isRecordingPulseDimmed = false }
            return
        }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            isRecordingPulseDimmed = true
        }
    }

    private var micAccessibilityValue: String {
        if isCancelling { return "Release to cancel" }
        if speechRecognizer.isRecording { return "Recording" }
        if speechRecognizer.isFinalizing { return "Transcribing" }
        return "Stopped"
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
        withAnimation(KotobaMotion.fade(reduceMotion)) {
            micHint = message
        }
        UIAccessibility.post(notification: .announcement, argument: message)
        micHintDismissalTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(KotobaMotion.fade(reduceMotion)) {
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

    /// Neutral at rest, a localized danger accent while arming or recording, and a
    /// quiet selected surface while a release would cancel.
    private var micFill: Color {
        if isCancelling { return KotobaTheme.surfaceSelected }
        if speechRecognizer.isRecording || isMicArming { return KotobaTheme.dangerText }
        return KotobaTheme.actionFill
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
    @State private var searchText = ""
    @State private var showClearAllAlert = false
    @State private var showDictionarySheet = false
    @FocusState private var isSearchFocused: Bool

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

    var body: some View {
        NavigationStack {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    // The same header as Favorites, Dictionary, and Settings.
                    VStack(alignment: .leading, spacing: 12) {
                        KotobaPageHeader("History") {
                            HStack(spacing: 4) {
                                historyActionsMenu
                                Button("Done") { dismiss() }
                                    .buttonStyle(.kotobaTertiary)
                            }
                        }

                        searchField
                    }
                    .kotobaPageInsets()
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                    Group {
                        if recentPhrases.phrases.isEmpty {
                            emptyState(
                                icon: .history,
                                title: "No history yet",
                                message: "Phrases you translate appear here, so you can restore them with their language and context.",
                                mascot: .sleep,
                                showsBackAction: true
                            )
                        } else if filteredPhrases.isEmpty {
                            emptyState(
                                icon: .search,
                                title: "No matches",
                                message: "No saved phrase matches “\(searchText)”. Try another word or phrase.",
                                mascot: .puzzled,
                                showsBackAction: false
                            )
                        } else {
                            historyList
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .dictionaryAccess(isPresented: $showDictionarySheet)
                }
            }
            .navigationBarHidden(true)
            .alert("Clear History?", isPresented: $showClearAllAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Clear All", role: .destructive) {
                    recentPhrases.clear()
                }
            } message: {
                Text("This removes all saved translation history. Your current draft stays unchanged.")
            }
        }
    }

    private var historyActionsMenu: some View {
        Menu {
            Button(role: .destructive) {
                showClearAllAlert = true
            } label: {
                Label("Clear All History", menuIcon: .trash)
            }
        } label: {
            KotobaSymbol(.more, size: 20)
                .foregroundStyle(KotobaTheme.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(recentPhrases.phrases.isEmpty)
        .accessibilityLabel("History actions")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            KotobaSymbol(.search, size: 17)
                .foregroundStyle(KotobaTheme.textSecondary)

            TextField("Search translations", text: $searchText, prompt: kotobaPrompt("Search translations"))
                .kotobaFont(.body)
                .focused($isSearchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !searchText.isEmpty {
                KotobaIconButton(icon: .clear, label: "Clear search", tint: KotobaTheme.textSecondary) {
                    searchText = ""
                }
                .padding(.trailing, -10)
            }
        }
        .kotobaField(focused: isSearchFocused, minHeight: 48, horizontalPadding: 12)
    }

    private var historyList: some View {
        List {
            ForEach(groupedPhrases) { group in
                Section {
                    ForEach(group.phrases) { phrase in
                        historyRow(phrase)
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparatorTint(KotobaTheme.separator)
                            .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    onDelete(phrase)
                                } label: {
                                    Label("Delete", menuIcon: .trash)
                                }
                            }
                    }
                } header: {
                    Text(dateTitle(for: group.date))
                        .kotobaFont(.sectionHeading)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .textCase(nil)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                        .accessibilityAddTraits(.isHeader)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
        .background(KotobaTheme.canvas)
    }

    private func historyRow(_ phrase: RecentPhrase) -> some View {
        Button {
            onSelect(phrase)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(phrase.sourceText)
                    .kotobaFont(.listTitle, script: KotobaScript.forSourceLanguage(phrase.sourceLanguage))
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                let preview = japanesePreview(from: phrase.translatedText)
                if !preview.isEmpty {
                    Text(preview)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Text(metadataLabel(for: phrase))
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Restores this translation")
    }

    private func emptyState(icon: KotobaIcon, title: String, message: String, mascot: KotobaMascotPose, showsBackAction: Bool) -> some View {
        ScrollView {
            KotobaEmptyState(icon: icon, title: title, message: message, mascot: mascot) {
                if showsBackAction {
                    Button("Back to translation") {
                        dismiss()
                    }
                    .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
                }
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.top, 24)
        }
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

    private func metadataLabel(for phrase: RecentPhrase) -> String {
        var parts = [languageTitle(for: phrase)]
        let customContext = phrase.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tag = phrase.contextTag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !customContext.isEmpty {
            parts.append("Custom context")
        } else if !tag.isEmpty {
            parts.append(tag)
        }
        parts.append(timeTitle(for: phrase.timestamp))
        return parts.joined(separator: " · ")
    }

    private func languageTitle(for phrase: RecentPhrase) -> String {
        SupportedLanguage(rawValue: phrase.sourceLanguage)?.displayName ?? phrase.sourceLanguage
    }

    private func japanesePreview(from translatedText: String) -> String {
        TranslationResponseParser.preview(from: translatedText)
    }
}

// MARK: - Translation Section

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
        case .vocabulary: return "Key vocabulary"
        case .plain: return "Translation"
        }
    }

    var bodyStyle: KotobaTextStyle {
        switch self {
        case .japanese, .furigana:
            return KotobaTextStyle.body.weight(.medium)
        case .reading, .correctedEnglish, .plain, .vocabulary:
            return .body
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

private extension View {
    /// Marks a scroll target `clearance` above this view, so `scrollTo(id, anchor: .top)`
    /// leaves the view `clearance` below the safe-area edge instead of on it. The marker must take
    /// part in layout: `scrollTo` ignores a marker placed by an overlay's alignment guide or an
    /// offset. The negative padding keeps this view's frame, so nothing around it moves.
    func scrollTarget<ID: Hashable>(_ id: ID, clearance: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: clearance)
                .id(id)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            self
        }
        .padding(.top, -clearance)
    }
}

// MARK: - Reply Coach Conversation

/// The mic's round touch area. In a frame shorter than it is wide, the circle's bottom is cut
/// flat at the frame's bottom edge.
private struct MicTouchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + radius)
        let cut = rect.maxY - center.y
        guard cut < radius else {
            return Path(ellipseIn: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.width))
        }
        let angle = asin(cut / radius)
        var path = Path()
        // From the cut's right end over the top to its left end, then straight across.
        path.addArc(center: center, radius: radius, startAngle: .radians(angle), endAngle: .radians(.pi - angle), clockwise: true)
        path.closeSubpath()
        return path
    }
}

struct ReplyCoachSheetView: View {
    let messages: [ReplyCoachMessage]
    let isActive: Bool
    let isLoading: Bool
    let errorMessage: String?
    let nextSpeaker: ReplyCoachSpeaker
    let canRequestSuggestion: Bool
    let canClearThread: Bool
    var isFinished = false
    let colorScheme: ColorScheme
    /// Replaces the page headers' 16 pt plus bare-edge inset above the header.
    var headerTopPadding: CGFloat? = nil
    let onAppear: () -> Void
    let onClose: () -> Void
    let onClear: () -> Void
    let onGenerate: () -> Void

    @State private var showDictionarySheet = false
    @Environment(\.kotobaTopEdgeInset) private var topEdgeInset
    @Environment(\.kotobaBottomHugsSafeArea) private var bottomHugsSafeArea
    @Environment(\.isBesideDictionaryColumn) private var isBesideDictionaryColumn
    @Environment(\.kotobaIgnoredKeyboardRegions) private var ignoredKeyboardRegions

    /// In a Duo's left column nothing sits below Generate, so it rests on the safe-area edge,
    /// level with the dictionary column's search bar.
    private var actionBottomPadding: CGFloat {
        isBesideDictionaryColumn && bottomHugsSafeArea ? 0 : 12
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // The same header as Favorites, Dictionary, and Settings.
                KotobaPageHeader("Reply Coach") {
                    HStack(spacing: 4) {
                        Button(role: .destructive, action: onClear) {
                            KotobaSymbol(.trash, size: 20)
                                .foregroundStyle(canClearThread ? KotobaTheme.dangerText : KotobaTheme.textQuiet)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(!canClearThread)
                        .accessibilityLabel("Clear practice conversation")

                        Button("Done", action: onClose)
                            .buttonStyle(.kotobaTertiary)
                    }
                }
                .kotobaPageInsets()
                .padding(.top, headerTopPadding ?? 16 + topEdgeInset)
                .padding(.bottom, 8)

                ReplyCoachConversationList(
                    messages: messages,
                    isActive: isActive,
                    isLoading: isLoading,
                    errorMessage: errorMessage,
                    isScrollDisabled: showDictionarySheet,
                    colorScheme: colorScheme
                )
                .equatable()

                KotobaSeparator()

                if isFinished {
                    startOverButton
                } else {
                    generateButton
                }
            }
            .background(KotobaTheme.canvas.ignoresSafeArea())
            .dictionaryAccess(isPresented: $showDictionarySheet)
            .ignoresSafeArea(ignoredKeyboardRegions, edges: .bottom)
            .navigationBarHidden(true)
        }
        .onAppear(perform: onAppear)
    }

    /// Replaces Generate once the conversation has wrapped up, so it can't drift off topic.
    private var startOverButton: some View {
        VStack(spacing: 8) {
            Text("Conversation finished")
                .kotobaFont(.meta)
                .foregroundStyle(KotobaTheme.textSecondary)

            Button(action: onClear) {
                HStack(spacing: 8) {
                    KotobaSymbol(.restart, size: 16)
                    Text("Start over")
                }
            }
            .buttonStyle(.kotobaPrimary)
            .accessibilityLabel("Start the practice conversation over")
        }
        .kotobaReadingWidth()
        .padding(.horizontal, KotobaTheme.pageInset)
        .padding(.top, 12)
        .padding(.bottom, actionBottomPadding)
        .background(KotobaTheme.canvas)
#if DEBUG
        .dictionaryAccessLayoutFrame("bottom-action-button")
#endif
    }

    private var generateButton: some View {
        Button(action: onGenerate) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(KotobaTheme.textSecondary)
                } else {
                    KotobaSymbol(.sparkles, size: 16)
                }
                Text(nextSpeaker == .me ? "Generate Me" : "Generate Them")
            }
        }
        .buttonStyle(.kotobaPrimary)
        .disabled(!canRequestSuggestion)
        .kotobaReadingWidth()
        .padding(.horizontal, KotobaTheme.pageInset)
        .padding(.top, 12)
        .padding(.bottom, actionBottomPadding)
        .background(KotobaTheme.canvas)
        .accessibilityLabel(nextSpeaker == .me ? "Generate my next practice message" : "Generate their next practice message")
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text("Practice conversation. Messages are generated for study and are not sent to anyone.")
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 4)

                    ForEach(messages) { message in
                        ReplyCoachMessageBubbleView(message: message)
                            .id(message.id)
                    }

                    if isActive {
                        generationStatus
                    }
                }
                .kotobaReadingWidth()
                .padding(.horizontal, KotobaTheme.pageInset)
                .padding(.top, 16)
                .padding(.bottom, 20)
            }
            .scrollDisabled(isScrollDisabled)
            .onChange(of: lastMessageID) { messageID in
                guard let messageID else { return }
                withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
                    proxy.scrollTo(messageID, anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private var generationStatus: some View {
        if isLoading {
            KotobaLoadingLine(text: "Generating…")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        } else if let errorMessage {
            KotobaCallout(icon: .alert, tone: .danger) {
                Text(errorMessage)
                    .kotobaFont(.listPreview)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Use the button below to try again.")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }
}

private struct ReplyCoachMessageBubbleView: View, Equatable {
    let message: ReplyCoachMessage

    private var isMine: Bool {
        message.speaker == .me
    }

    var body: some View {
        HStack {
            if isMine {
                Spacer(minLength: 40)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(isMine ? "Me" : "Them")
                    .kotobaFont(.tag)
                    .foregroundStyle(KotobaTheme.textSecondary)

                FuriganaSentenceText(
                    text: message.japanese,
                    baseStyle: KotobaTextStyle.body.weight(.medium),
                    rubyStyle: .ruby
                )

                if let translation = message.translation, !translation.isEmpty {
                    Text(translation)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .background(
                isMine ? KotobaTheme.surfaceSubtle : KotobaTheme.canvas,
                in: RoundedRectangle(cornerRadius: KotobaTheme.bubbleRadius, style: .continuous)
            )
            .overlay {
                if !isMine {
                    RoundedRectangle(cornerRadius: KotobaTheme.bubbleRadius, style: .continuous)
                        .strokeBorder(KotobaTheme.separator)
                }
            }
            .accessibilityElement(children: .combine)

            if !isMine {
                Spacer(minLength: 40)
            }
        }
    }
}

#if DEBUG
/// Debug only: tints each safe-area inset of the window red, outlines the safe area in blue,
/// and labels the sizes in points.
private struct SafeAreaDebugOverlay: View {
    let insets: EdgeInsets
    let topEdgeInset: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let safeWidth = size.width - insets.leading - insets.trailing
            let safeHeight = size.height - insets.top - insets.bottom
            ZStack(alignment: .topLeading) {
                Color.red.opacity(0.35)
                    .frame(width: size.width, height: insets.top)
                Color.red.opacity(0.35)
                    .frame(width: size.width, height: insets.bottom)
                    .offset(y: size.height - insets.bottom)
                Color.red.opacity(0.35)
                    .frame(width: insets.leading, height: size.height)
                Color.red.opacity(0.35)
                    .frame(width: insets.trailing, height: size.height)
                    .offset(x: size.width - insets.trailing)
                Rectangle()
                    .strokeBorder(Color.blue, lineWidth: 2)
                    .frame(width: safeWidth, height: safeHeight)
                    .offset(x: insets.leading, y: insets.top)
                Text("""
                    window \(Int(size.width)) × \(Int(size.height))
                    safe area: top \(Int(insets.top)), bottom \(Int(insets.bottom)), \
                    leading \(Int(insets.leading)), trailing \(Int(insets.trailing))
                    bare top edge: \(topEdgeInset > 0 ? "yes, +\(Int(topEdgeInset)) pt" : "no")
                    """)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(Color.blue)
                    .offset(x: insets.leading + 8, y: insets.top + safeHeight * 0.45)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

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

/// Places items in rows that wrap. An item wider than the row (a long choice at a large
/// text size) is offered the row width so its text can wrap instead of overflowing.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat? = nil
    var horizontalAlignment: FlowHorizontalAlignment = .leading
    /// Sits shorter items on the bottom of their row, so text of one font shares a baseline.
    var alignsRowBottoms = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrange(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, position) in result.positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: result.proposals[index]
            )
        }
    }

    private func arrange(
        proposal: ProposedViewSize,
        subviews: Subviews
    ) -> (positions: [CGPoint], proposals: [ProposedViewSize], size: CGSize) {
        let proposedWidth = proposal.width
        let maxWidth = proposedWidth ?? .infinity
        let rowSpacing = lineSpacing ?? spacing
        let shouldAlignRows = horizontalAlignment != .leading
            && proposedWidth.map { $0.isFinite } == true
        var positions: [CGPoint] = []
        var proposals: [ProposedViewSize] = []
        var heights: [CGFloat] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0
        var rowStartIndex = 0

        for subview in subviews {
            var itemProposal = ProposedViewSize.unspecified
            var size = subview.sizeThatFits(.unspecified)
            if maxWidth.isFinite, size.width > maxWidth {
                itemProposal = ProposedViewSize(width: maxWidth, height: nil)
                size = subview.sizeThatFits(itemProposal)
            }

            if x + size.width > maxWidth, x > 0 {
                alignRowBottoms(positions: &positions, heights: heights, startIndex: rowStartIndex, rowHeight: rowHeight)
                alignRow(
                    positions: &positions,
                    startIndex: rowStartIndex,
                    endIndex: positions.count,
                    rowWidth: x - spacing,
                    availableWidth: proposedWidth
                )
                x = 0
                y += rowHeight + rowSpacing
                rowHeight = 0
                rowStartIndex = positions.count
            }
            positions.append(CGPoint(x: x, y: y))
            proposals.append(itemProposal)
            heights.append(size.height)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
        }

        alignRowBottoms(positions: &positions, heights: heights, startIndex: rowStartIndex, rowHeight: rowHeight)
        alignRow(
            positions: &positions,
            startIndex: rowStartIndex,
            endIndex: positions.count,
            rowWidth: x - spacing,
            availableWidth: proposedWidth
        )

        // Never report more than the offered width; an oversized item must not widen the page.
        let naturalWidth = shouldAlignRows ? (proposedWidth ?? maxX) : maxX
        let width = maxWidth.isFinite ? min(naturalWidth, maxWidth) : naturalWidth
        return (positions, proposals, CGSize(width: width, height: y + rowHeight))
    }

    private func alignRowBottoms(
        positions: inout [CGPoint],
        heights: [CGFloat],
        startIndex: Int,
        rowHeight: CGFloat
    ) {
        guard alignsRowBottoms else { return }
        for index in startIndex..<positions.count {
            positions[index].y += rowHeight - heights[index]
        }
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
