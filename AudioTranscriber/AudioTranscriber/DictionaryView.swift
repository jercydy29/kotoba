import SwiftUI
import UIKit
import PencilKit
import Vision
#if canImport(MLKitDigitalInkRecognition)
import MLKitCommon
import MLKitDigitalInkRecognition
#endif

/// Cancels in-progress UIScrollView panning when blocking is active.
/// Placed as a zero-size child inside a ScrollView.
struct ScrollViewGestureBlocker: UIViewRepresentable {
    var isBlocking: Bool
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ uiView: UIView, context: Context) {
        guard isBlocking else { return }
        DispatchQueue.main.async {
            var view: UIView? = uiView.superview
            while let v = view {
                if let scrollView = v as? UIScrollView {
                    scrollView.panGestureRecognizer.isEnabled = false
                    scrollView.panGestureRecognizer.isEnabled = true
                    break
                }
                view = v.superview
            }
        }
    }
}

enum HorizontalNavigationDirection {
    case left
    case right
}

private enum DictionaryInputMode {
    case keyboard
    case handwriting
}

private enum HandwritingRecognitionResult {
    case success([String])
    case failure(String)
}

/// Shared thresholds and intent checks for dictionary/detail horizontal navigation.
enum HorizontalNavigationGestureProfile {
    static let activationDistance: CGFloat = 10
    static let directionDominancePadding: CGFloat = 4
    static let commitDistanceRatio: CGFloat = 0.33
    static let flickCommitRatio: CGFloat = 0.45
    static let resultTapSuppressionHorizontalMovement: CGFloat = 2
    static let resultTapSuppressionVerticalMovement: CGFloat = 8
    static let resultTapSuppressionTotalMovement: CGFloat = 8
    static let settleAnimation: Animation = .easeOut(duration: 0.2)
    static let dismissDuration: Double = 0.22
    static let cancelDuration: Double = 0.18
    static let resultTapSuppressionResetDelay: Duration = .milliseconds(120)

    static func direction(for translation: CGSize) -> HorizontalNavigationDirection? {
        let horizontalMovement = translation.width
        let verticalMovement = abs(translation.height)

        guard max(abs(horizontalMovement), verticalMovement) >= activationDistance else { return nil }
        guard abs(horizontalMovement) > verticalMovement + directionDominancePadding else { return nil }

        return horizontalMovement > 0 ? .right : .left
    }

    static func effectiveTravel(_ translationWidth: CGFloat, direction: HorizontalNavigationDirection) -> CGFloat {
        switch direction {
        case .right:
            return max(translationWidth - activationDistance, 0)
        case .left:
            return max(-translationWidth - activationDistance, 0)
        }
    }

    static func shouldCommit(
        translationWidth: CGFloat,
        predictedTranslationWidth: CGFloat,
        direction: HorizontalNavigationDirection,
        containerWidth: CGFloat
    ) -> Bool {
        let travel = effectiveTravel(translationWidth, direction: direction)
        let predictedTravel = effectiveTravel(predictedTranslationWidth, direction: direction)

        return travel >= containerWidth * commitDistanceRatio ||
            predictedTravel >= containerWidth * flickCommitRatio
    }
}

/// A word chosen outside the dictionary (a translation's vocabulary) to open in the dictionary column.
struct DictionaryWordRequest: Equatable {
    let id = UUID()
    let word: String
    let reading: String
    let prefetchedWord: JishoWord?
    let vocabularyContext: VocabularyDetailContext?

    /// Each tap is a new request, even for the same word.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct DictionaryView: View {
    private struct DetailSnapshot {
        let word: String
        let reading: String
        let prefetchedWord: JishoWord?
        var vocabularyContext: VocabularyDetailContext? = nil
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var searchResults = DictionarySearchResults.empty
    @State private var isSearching = false
    @State private var lastVisibleSearchQuery = ""
    @State private var hasSearched = false
    @State private var errorMessage: String?
    @StateObject private var searchHistory: SearchHistoryStore
    @State private var showDetail = false
    @State private var detailWord = ""
    @State private var detailReading = ""
    @State private var detailPrefetchedWord: JishoWord?
    @State private var detailVocabularyContext: VocabularyDetailContext?
    /// Changes only for an outside word request, so an open detail rebuilds with the new word
    /// instead of keeping the old one (its onChange reads stale values on iOS 16).
    @State private var detailViewID = UUID()
    @State private var lastViewedDetail: DetailSnapshot?
    @State private var detailPresentationOffset: CGFloat = 0
    @State private var interactiveReopenOffset: CGFloat = 0
    @State private var isInteractiveReopenActive = false
    @State private var liveSearchTask: Task<Void, Never>?
    @State private var activeSearchID = UUID()
    @State private var suppressNextLiveSearch = false
    @State private var lastMeaningfulQuery = ""
    @State private var isScrollLocked = false
    @State private var isResultTapSuppressed = false
    @State private var resultTapSuppressionResetTask: Task<Void, Never>?
    @State private var exampleWarmupTask: Task<Void, Never>?
    @State private var selectedKanjiDetail: KanjiDetail?
    @State private var kanjiDetailPresentationOffset: CGFloat = 0
    @State private var pageSlideDistance: CGFloat = 0
    @Environment(\.kotobaTopEdgeInset) private var topEdgeInset
    @Environment(\.kotobaBottomHugsSafeArea) private var bottomHugsSafeArea
    @ObservedObject private var keyboard = KotobaKeyboard.shared
    @State private var kanjiPresentationRequestID = UUID()
    @State private var inputMode: DictionaryInputMode = .keyboard
    @State private var handwritingDrawing = PKDrawing()
    @State private var handwritingCandidates: [String] = []
    @State private var handwritingMessage: String?
    @State private var handwritingRecognitionTask: Task<Void, Never>?
    @State private var handwritingCompositionBaseQuery: String?
    @State private var activeHandwritingRecognitionID = UUID()
    @FocusState private var isSearchFocused: Bool

    var isPresented: Bool
    var onDismiss: () -> Void
    var onDetailPresentationChanged: (Bool) -> Void = { _ in }
    /// Reports when the search field gains or loses focus, so the page beside the column can stay put under the keyboard.
    var onSearchFocusChanged: (Bool) -> Void = { _ in }
    /// False when the dictionary is a permanent side column on a wide window, which has nothing to close.
    var showsCloseButton: Bool
    /// A word to open from outside; each new request replaces the word on screen.
    var wordRequest: DictionaryWordRequest?

    init(
        isPresented: Bool,
        onDismiss: @escaping () -> Void,
        onDetailPresentationChanged: @escaping (Bool) -> Void = { _ in },
        onSearchFocusChanged: @escaping (Bool) -> Void = { _ in },
        showsCloseButton: Bool = true,
        wordRequest: DictionaryWordRequest? = nil,
        searchHistoryStore: SearchHistoryStore = .shared
    ) {
        self.isPresented = isPresented
        self.onDismiss = onDismiss
        self.onDetailPresentationChanged = onDetailPresentationChanged
        self.onSearchFocusChanged = onSearchFocusChanged
        self.showsCloseButton = showsCloseButton
        self.wordRequest = wordRequest
        _searchHistory = StateObject(wrappedValue: searchHistoryStore)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var currentBottomSafeAreaInset: CGFloat {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) {
                return keyWindow.safeAreaInsets.bottom
            }
        }
        return 0
    }

    /// On a Duo the search bar sits on the safe-area edge. Above the keyboard or the handwriting pad it keeps
    /// the iPhone's 12 pt, and so does a form sheet with no bottom safe area (user decision, October 26, 2026).
    private func searchBarBottomPadding(bottomSafeAreaInset: CGFloat) -> CGFloat {
        let isBottomCovered = keyboard.isVisible || inputMode == .handwriting
        return bottomHugsSafeArea && bottomSafeAreaInset > 0 && !isBottomCovered ? 0 : 12
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                KotobaPageHeader("Dictionary") {
                    if showsCloseButton {
                        Button("Done", action: dismissDictionary)
                            .buttonStyle(.kotobaTertiary)
                            .accessibilityLabel("Close dictionary")
                    }
                }
                .kotobaPageInsets()
                .padding(.top, 16 + topEdgeInset)
                .padding(.bottom, 8)

                Group {
                    if !hasSearched {
                        searchHistoryList
                    } else {
                        searchResultsScrollView(containerWidth: proxy.size.width)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .simultaneousGesture(navigationSwipeGesture(containerWidth: proxy.size.width))

                VStack(spacing: 0) {
                    KotobaSeparator()
                    searchBar
                        .kotobaPageInsets()
                        .padding(.top, 12)
                        .padding(.bottom, searchBarBottomPadding(bottomSafeAreaInset: proxy.safeAreaInsets.bottom))
                }
                .background(KotobaTheme.canvas)
            }
            .background(KotobaTheme.canvas.ignoresSafeArea(.all))
            .compositingGroup()
            .contentShape(Rectangle())
            // The detail screens cover the search page; keep VoiceOver from reaching it underneath.
            .accessibilityHidden(showDetail || selectedKanjiDetail != nil)
            .overlay {
                if let snapshot = currentDetailSnapshot {
                    WordDetailView(
                        initialWord: snapshot.word,
                        initialReading: snapshot.reading,
                        initialWordData: snapshot.prefetchedWord,
                        vocabularyContext: snapshot.vocabularyContext,
                        isPresented: $showDetail
                    ) { word, reading in
                        updateCurrentDetail(word: word, reading: reading)
                    }
                    .id(detailViewID)
                    .allowsHitTesting(showDetail)
                    .accessibilityHidden(!showDetail || selectedKanjiDetail != nil)
                    .offset(x: detailOverlayOffset)
                    .animation(KotobaMotion.move(reduceMotion), value: detailOverlayOffset)
                    .zIndex(1)
                }
            }
            .overlay {
                if let selectedKanjiDetail {
                    KanjiCharacterDetailScreen(
                        initialDetail: selectedKanjiDetail,
                        isPresented: Binding(
                            get: { self.selectedKanjiDetail != nil },
                            set: { isPresented in
                                guard !isPresented else { return }
                                dismissKanjiDetail()
                            }
                        )
                    )
                    .offset(x: kanjiDetailPresentationOffset)
                    .animation(KotobaMotion.move(reduceMotion), value: kanjiDetailPresentationOffset)
                    .zIndex(2)
                }
            }
        }
        .onPageSlideDistanceChange { pageSlideDistance = $0 }
        .onAppear {
            isSearchFocused = false
            detailPresentationOffset = 0
            interactiveReopenOffset = 0
            isInteractiveReopenActive = false
            detailPrefetchedWord = nil
            onDetailPresentationChanged(showDetail)
        }
        .onDisappear {
            activeSearchID = UUID()
            liveSearchTask?.cancel()
            resultTapSuppressionResetTask?.cancel()
            exampleWarmupTask?.cancel()
            handwritingRecognitionTask?.cancel()
            finishHandwritingComposition()
            detailPresentationOffset = 0
            interactiveReopenOffset = 0
            isInteractiveReopenActive = false
            isResultTapSuppressed = false
            detailPrefetchedWord = nil
            selectedKanjiDetail = nil
            kanjiDetailPresentationOffset = 0
            onDetailPresentationChanged(false)
            onSearchFocusChanged(false)
        }
        .onChange(of: showDetail) { detailPresented in
            if !detailPresented { detailPresentationOffset = 0 }
            onDetailPresentationChanged(detailPresented)
        }
        // Use the passed value: this onChange form runs the previous render's closure, whose wordRequest is stale.
        .onChange(of: wordRequest) { request in
            openRequestedWord(request)
        }
        .onChange(of: isPresented) { presented in
            guard presented else { return }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if inputMode == .handwriting {
                DictionaryHandwritingInputPanel(
                    drawing: $handwritingDrawing,
                    candidates: handwritingCandidates,
                    message: handwritingMessage,
                    bottomSafeAreaInset: currentBottomSafeAreaInset,
                    onDrawingChanged: handleHandwritingDrawingChanged,
                    onStrokeEnded: handleHandwritingStrokeEnded,
                    onCandidateSelected: insertHandwritingCandidate,
                    onUndo: undoHandwritingStroke,
                    onDelete: deleteLastSearchCharacterAndClearHandwriting,
                    onDismissPad: dismissHandwritingPad,
                    onKeyboard: {
                        switchToKeyboard(focusSearch: true)
                    }
                )
                .ignoresSafeArea(.container, edges: .bottom)
                .padding(.bottom, -currentBottomSafeAreaInset)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: inputMode)
        .kotobaFont(.body)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                KotobaSymbol(.search, size: 17)
                    .foregroundStyle(KotobaTheme.textSecondary)

                TextField("Search dictionary", text: $query, prompt: kotobaPrompt("Search a word or phrase…"))
                    .kotobaFont(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onChange(of: query) { newValue in
                        // Save to history when search is cleared (user tapped X)
                        if newValue.isEmpty, !lastMeaningfulQuery.isEmpty, lastMeaningfulQuery.count >= 2 {
                            searchHistory.add(lastMeaningfulQuery)
                        }
                        // Track the last non-empty query for clear detection
                        lastMeaningfulQuery = newValue

                        if suppressNextLiveSearch {
                            suppressNextLiveSearch = false
                            return
                        }
                        scheduleLiveSearch(for: newValue)
                    }
                    .onSubmit {
                        performSearch(addToHistory: true, dismissKeyboard: true)
                    }
                    .onChange(of: isSearchFocused) { focused in
                        onSearchFocusChanged(focused)
                        // A tap on the text itself focuses the field without the box's tap gesture,
                        // so typing must close the handwriting pad here too.
                        if focused, inputMode == .handwriting {
                            switchToKeyboard(focusSearch: false)
                        }
                        if !focused {
                            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.count >= 2 {
                                searchHistory.add(trimmed)
                            }
                        }
                    }

                if !query.isEmpty {
                    KotobaIconButton(icon: .clear, label: "Clear search", tint: KotobaTheme.textSecondary) {
                        liveSearchTask?.cancel()
                        handwritingCompositionBaseQuery = nil
                        query = ""
                        searchResults = .empty
                        isSearching = false
                        lastVisibleSearchQuery = ""
                        hasSearched = false
                        errorMessage = nil
                    }
                    .padding(.trailing, -10)
                }
            }
            .kotobaField(focused: isSearchFocused, minHeight: 48, horizontalPadding: 12)
            .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius))
            .onTapGesture {
                switchToKeyboard(focusSearch: true)
            }

            // The handwriting pad has its own keyboard and hide controls.
            if inputMode == .keyboard {
                KotobaIconButton(icon: .handwriting, label: "Switch to handwriting") {
                    toggleInputMode()
                }
            }
        }
    }

    // MARK: - Input Mode

    private func toggleInputMode() {
        if inputMode == .keyboard {
            switchToHandwriting()
        } else {
            switchToKeyboard(focusSearch: true)
        }
    }

    private func switchToHandwriting() {
        inputMode = .handwriting
        isSearchFocused = false
    }

    private func switchToKeyboard(focusSearch: Bool) {
        finishHandwritingComposition()
        inputMode = .keyboard
        if focusSearch {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
    }

    private func retractHandwritingForDetailPresentation() {
        guard inputMode == .handwriting else { return }
        clearHandwriting(keepingCurrentQuery: true)
        inputMode = .keyboard
        isSearchFocused = false
    }

    private func dismissHandwritingPad() {
        clearHandwriting(keepingCurrentQuery: true)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            inputMode = .keyboard
        }
        isSearchFocused = false
    }

    private func handleHandwritingDrawingChanged(_ drawing: PKDrawing) {
        handwritingDrawing = drawing
        scheduleHandwritingRecognition(for: drawing, delay: drawing.strokes.isEmpty ? 0 : 0.18)
    }

    private func handleHandwritingStrokeEnded(_ drawing: PKDrawing) {
        handwritingDrawing = drawing
        scheduleHandwritingRecognition(for: drawing)
    }

    private func scheduleHandwritingRecognition(for drawing: PKDrawing, delay: TimeInterval = 0) {
        handwritingRecognitionTask?.cancel()

        guard !drawing.strokes.isEmpty else {
            handwritingCandidates = []
            handwritingMessage = nil
            restoreHandwritingCompositionBase()
            return
        }

        let recognitionID = UUID()
        let preContext = handwritingCompositionBaseQuery ?? query
        activeHandwritingRecognitionID = recognitionID
        handwritingMessage = "Reading..."

        handwritingRecognitionTask = Task {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }

            let result = await recognizeHandwritingCandidates(from: drawing, preContext: preContext) { message in
                await MainActor.run {
                    guard activeHandwritingRecognitionID == recognitionID else { return }
                    handwritingCandidates = []
                    handwritingMessage = message
                    restoreHandwritingCompositionBase()
                }
            }
            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard activeHandwritingRecognitionID == recognitionID else { return }

                switch result {
                case .success(let candidates):
                    handwritingCandidates = candidates
                    handwritingMessage = candidates.isEmpty ? "No match" : nil
                    applyHandwritingAutoSelection(from: candidates)
                case .failure(let message):
                    handwritingCandidates = []
                    handwritingMessage = message
                    restoreHandwritingCompositionBase()
                }
            }
        }
    }

    private func applyHandwritingAutoSelection(from candidates: [String]) {
        guard let candidate = candidates.first else {
            restoreHandwritingCompositionBase()
            return
        }

        let baseQuery = handwritingCompositionBaseQuery ?? query
        handwritingCompositionBaseQuery = baseQuery
        setQueryFromHandwriting(baseQuery + candidate)
    }

    private func restoreHandwritingCompositionBase() {
        guard let baseQuery = handwritingCompositionBaseQuery else { return }
        handwritingCompositionBaseQuery = nil
        setQueryFromHandwriting(baseQuery)
    }

    private func finishHandwritingComposition() {
        handwritingCompositionBaseQuery = nil
    }

    private func setQueryFromHandwriting(_ newQuery: String) {
        if query != newQuery {
            suppressNextLiveSearch = true
            query = newQuery
        }
        scheduleLiveSearch(for: newQuery)
    }

    /// `onModelDownload` shows a status while the handwriting model downloads; the result arrives afterwards.
    private func recognizeHandwritingCandidates(
        from drawing: PKDrawing,
        preContext: String,
        onModelDownload: @escaping @Sendable (String) async -> Void
    ) async -> HandwritingRecognitionResult {
#if canImport(MLKitDigitalInkRecognition)
        if MLKitJapaneseHandwritingRecognizer.shared.isAvailable {
            return await MLKitJapaneseHandwritingRecognizer.shared.recognize(
                drawing: drawing,
                preContext: preContext,
                onModelDownload: onModelDownload
            )
        }
#endif

        return await recognizeHandwritingCandidatesWithVision(from: drawing)
    }

    private func recognizeHandwritingCandidatesWithVision(from drawing: PKDrawing) async -> HandwritingRecognitionResult {
        await Task.detached(priority: .userInitiated) {
            let bounds = drawing.bounds.insetBy(dx: -28, dy: -28)
            guard bounds.width > 2, bounds.height > 2 else {
                return .success([])
            }

            let renderedDrawing = drawing.image(from: bounds, scale: 3)
            let format = UIGraphicsImageRendererFormat()
            format.scale = renderedDrawing.scale
            format.opaque = true

            let image = UIGraphicsImageRenderer(size: renderedDrawing.size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: renderedDrawing.size))
                renderedDrawing.draw(in: CGRect(origin: .zero, size: renderedDrawing.size))
            }

            guard let cgImage = image.cgImage else {
                return .failure("Could not read writing")
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["ja-JP"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            do {
                try handler.perform([request])
                let candidates = (request.results ?? [])
                    .flatMap { observation in
                        observation.topCandidates(12).map(\.string)
                    }
                    .flatMap(candidateFragments)

                return .success(deduplicatedHandwritingCandidates(candidates))
            } catch {
                return .failure("Handwriting unavailable")
            }
        }.value
    }

    private func insertHandwritingCandidate(_ candidate: String) {
        guard !candidate.isEmpty else { return }
        let baseQuery = handwritingCompositionBaseQuery ?? query
        handwritingCompositionBaseQuery = nil
        setQueryFromHandwriting(baseQuery + candidate)
        clearHandwriting(keepingCurrentQuery: true)
    }

    private func undoHandwritingStroke() {
        guard !handwritingDrawing.strokes.isEmpty else { return }
        var strokes = handwritingDrawing.strokes
        strokes.removeLast()
        handwritingDrawing = PKDrawing(strokes: strokes)
        scheduleHandwritingRecognition(for: handwritingDrawing)
    }

    private func deleteLastSearchCharacter() {
        if handwritingCompositionBaseQuery != nil {
            restoreHandwritingCompositionBase()
            return
        }

        guard !query.isEmpty else { return }
        query.removeLast()
        scheduleLiveSearch(for: query)
    }

    private func deleteLastSearchCharacterAndClearHandwriting() {
        deleteLastSearchCharacter()
        clearHandwriting(keepingCurrentQuery: true)
    }

    private func clearHandwriting(keepingCurrentQuery: Bool = false) {
        handwritingRecognitionTask?.cancel()
        handwritingDrawing = PKDrawing()
        handwritingCandidates = []
        handwritingMessage = nil

        if keepingCurrentQuery {
            finishHandwritingComposition()
        } else {
            restoreHandwritingCompositionBase()
        }
    }

    private func searchResultsScrollView(containerWidth: CGFloat) -> some View {
        Group {
            if let error = errorMessage, !isSearching {
                ScrollView {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                    KotobaEmptyState(
                        icon: .search,
                        title: error,
                        message: "Check the spelling, or try a shorter word or its dictionary form. The dictionary works offline.",
                        mascot: .puzzled
                    )
                    .kotobaReadingWidth()
                    .kotobaPageInsets()
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
            } else if isSearching && searchResults.isEmpty {
                ScrollView {
                    KotobaLoadingLine(text: "Searching…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .kotobaPageInsets()
                        .padding(.top, 24)
                }
                .scrollDisabled(true)
            } else {
                List {
                    if Self.isOctopusQuery(lastVisibleSearchQuery) {
                        octopusGreetingRow
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparator(.hidden)
                            .listRowInsets(resultRowInsets)
                    }

                    if let kanjiMatch = searchResults.kanjiMatch {
                        searchSectionHeader("Kanji")
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        kanjiRow(kanjiMatch)
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparatorTint(KotobaTheme.separator)
                            .listRowInsets(resultRowInsets)
                    }

                    if !searchResults.primaryMatches.isEmpty, searchResults.kanjiMatch != nil {
                        searchSectionHeader("Words")
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                    }

                    ForEach(searchResults.primaryMatches) { match in
                        wordRow(match)
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparatorTint(KotobaTheme.separator)
                            .listRowInsets(resultRowInsets)
                    }

                    if !searchResults.partialMatches.isEmpty {
                        searchSectionHeader(searchResults.isPhraseBreakdown ? "Words in this phrase" : "Partial matches")
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        ForEach(searchResults.partialMatches) { match in
                            wordRow(match)
                                .listRowBackground(KotobaTheme.canvas)
                                .listRowSeparatorTint(KotobaTheme.separator)
                                .listRowInsets(resultRowInsets)
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .scrollContentBackground(.hidden)
                .background(KotobaTheme.canvas)
                .overlay(alignment: .topLeading) {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                }
            }
        }
        .scrollDisabled(isNavigationScrollBlocked)
        .simultaneousGesture(scrollLockGesture)
    }

    private var resultRowInsets: EdgeInsets {
        EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset)
    }

    private func searchSectionHeader(_ title: String) -> some View {
        Text(title)
            .kotobaFont(.sectionHeading)
            .foregroundStyle(KotobaTheme.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, KotobaTheme.pageInset)
            .padding(.top, 20)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isNavigationScrollBlocked: Bool {
        isScrollLocked ||
        isInteractiveReopenActive
    }

    private var isRowSelectionBlocked: Bool {
        showDetail ||
        isInteractiveReopenActive ||
        isResultTapSuppressed ||
        selectedKanjiDetail != nil
    }

    private func presentDetail(
        word: String,
        reading: String,
        prefetchedWord: JishoWord? = nil,
        vocabularyContext: VocabularyDetailContext? = nil,
        animateInFromRight: Bool = true
    ) {
        detailWord = word
        detailReading = reading
        detailPrefetchedWord = prefetchedWord
        detailVocabularyContext = vocabularyContext
        lastViewedDetail = DetailSnapshot(
            word: word,
            reading: reading,
            prefetchedWord: prefetchedWord,
            vocabularyContext: vocabularyContext
        )
        guard animateInFromRight, !reduceMotion else {
            detailPresentationOffset = 0
            showDetail = true
            return
        }

        detailPresentationOffset = pageSlideDistance
        showDetail = true
        withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
            detailPresentationOffset = 0
        }
    }

    private func updateCurrentDetail(word: String, reading: String) {
        detailWord = word
        detailReading = reading
        detailPrefetchedWord = nil
        // Keep a translation's meaning while its own word loads; drop it once the reader moves on.
        if detailVocabularyContext?.word != word {
            detailVocabularyContext = nil
        }
        lastViewedDetail = DetailSnapshot(
            word: word,
            reading: reading,
            prefetchedWord: nil,
            vocabularyContext: detailVocabularyContext
        )
    }

    private func openRequestedWord(_ wordRequest: DictionaryWordRequest?) {
        guard let wordRequest else { return }
        isSearchFocused = false
        dismissKanjiDetail()
        if showDetail {
            detailViewID = UUID()
        }
        presentDetail(
            word: wordRequest.word,
            reading: wordRequest.reading,
            prefetchedWord: wordRequest.prefetchedWord,
            vocabularyContext: wordRequest.vocabularyContext,
            animateInFromRight: !showDetail
        )
    }

    private func dismissDictionary() {
        activeSearchID = UUID()
        isSearchFocused = false
        liveSearchTask?.cancel()
        onDismiss()
    }

    private var currentDetailSnapshot: DetailSnapshot? {
        if showDetail {
            return DetailSnapshot(
                word: detailWord,
                reading: detailReading,
                prefetchedWord: detailPrefetchedWord,
                vocabularyContext: detailVocabularyContext
            )
        }

        if isInteractiveReopenActive {
            return lastViewedDetail
        }

        return nil
    }

    private var detailOverlayOffset: CGFloat {
        if isInteractiveReopenActive {
            return interactiveReopenOffset
        }

        return detailPresentationOffset
    }

    private var scrollLockGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                updateResultTapSuppression(for: value.translation)
                guard !isScrollLocked else { return }
                if HorizontalNavigationGestureProfile.direction(for: value.translation) != nil {
                    isScrollLocked = true
                }
            }
            .onEnded { _ in
                isScrollLocked = false
                scheduleResultTapSuppressionReset()
            }
    }

    private func navigationSwipeGesture(containerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                handleNavigationSwipeChanged(value, containerWidth: containerWidth)
            }
            .onEnded { value in
                handleNavigationSwipeEnded(value, containerWidth: containerWidth)
            }
    }

    private func handleNavigationSwipeChanged(_ value: DragGesture.Value, containerWidth: CGFloat) {
        guard !showDetail else { return }
        guard selectedKanjiDetail == nil else { return }

        if !isInteractiveReopenActive {
            guard let direction = HorizontalNavigationGestureProfile.direction(for: value.translation) else { return }

            if direction == .left, let lastViewedDetail {
                isSearchFocused = false
                detailWord = lastViewedDetail.word
                detailReading = lastViewedDetail.reading
                interactiveReopenOffset = containerWidth
                isInteractiveReopenActive = true
            }
        }

        if isInteractiveReopenActive {
            let revealedDistance = HorizontalNavigationGestureProfile.effectiveTravel(value.translation.width, direction: .left)
            interactiveReopenOffset = max(containerWidth - revealedDistance, 0)
        }
    }

    private func handleNavigationSwipeEnded(_ value: DragGesture.Value, containerWidth: CGFloat) {
        guard isInteractiveReopenActive else { return }

        if HorizontalNavigationGestureProfile.shouldCommit(
            translationWidth: value.translation.width,
            predictedTranslationWidth: value.predictedEndTranslation.width,
            direction: .left,
            containerWidth: containerWidth
        ) {
            showInteractiveReopen()
            return
        }

        cancelInteractiveReopen(to: containerWidth)
    }

    private func showInteractiveReopen() {
        showDetail = true

        withKotobaAnimation(reduceMotion ? nil : HorizontalNavigationGestureProfile.settleAnimation) {
            interactiveReopenOffset = 0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + HorizontalNavigationGestureProfile.dismissDuration) {
            isInteractiveReopenActive = false
            interactiveReopenOffset = 0
        }
    }

    private func cancelInteractiveReopen(to containerWidth: CGFloat) {
        withKotobaAnimation(reduceMotion ? nil : .easeOut(duration: HorizontalNavigationGestureProfile.cancelDuration)) {
            interactiveReopenOffset = containerWidth
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + HorizontalNavigationGestureProfile.cancelDuration) {
            isInteractiveReopenActive = false
            interactiveReopenOffset = 0
        }
    }

    private func updateResultTapSuppression(for translation: CGSize) {
        let horizontalMovement = abs(translation.width)
        let verticalMovement = abs(translation.height)
        let totalMovement = hypot(horizontalMovement, verticalMovement)

        guard horizontalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionHorizontalMovement ||
            verticalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionVerticalMovement ||
            totalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionTotalMovement
        else {
            return
        }

        resultTapSuppressionResetTask?.cancel()
        isResultTapSuppressed = true
    }

    private func scheduleResultTapSuppressionReset() {
        resultTapSuppressionResetTask?.cancel()
        resultTapSuppressionResetTask = Task { @MainActor in
            try? await Task.sleep(for: HorizontalNavigationGestureProfile.resultTapSuppressionResetDelay)
            isResultTapSuppressed = false
        }
    }

    // MARK: - Kanji Row

    private func kanjiRow(_ kanji: KanjiDetail) -> some View {
        let meanings = kanji.meanings.joined(separator: ", ")

        return Button {
            guard !isRowSelectionBlocked else { return }
            isSearchFocused = false
            retractHandwritingForDetailPresentation()
            addCurrentQueryToHistory()
            presentKanjiDetail(kanji)
        } label: {
            HStack(alignment: .top, spacing: 16) {
                Text(kanji.kanji)
                    .kotobaFont(KotobaTextStyle.studyCharacter.size(36))
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .frame(minWidth: 48)

                VStack(alignment: .leading, spacing: 4) {
                    if !kanji.meanings.isEmpty {
                        Text(meanings)
                            .kotobaFont(.listTitle, weight: .semibold)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !kanji.kunReadings.isEmpty {
                        readingLine(label: "Kun", value: kanji.kunReadings.joined(separator: ", "))
                    }

                    if !kanji.onReadings.isEmpty {
                        readingLine(label: "On", value: kanji.onReadings.joined(separator: ", "))
                    }
                }

                KotobaSymbol(.chevronRight, size: 16)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .padding(.top, 4)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens kanji details")
    }

    private func readingLine(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .kotobaFont(.listPreview, weight: .medium)
                .foregroundStyle(KotobaTheme.textSecondary)
            Text(value)
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textPrimary)
                .lineLimit(2)
        }
    }

    private func presentKanjiDetail(_ kanji: KanjiDetail) {
        let requestID = UUID()
        kanjiPresentationRequestID = requestID

        // Show the summary immediately and slide in. The expanded data
        // (compounds + stroke-order SVG) is fetched below and merged in
        // when ready, so the user never sees a loading spinner.
        kanjiDetailPresentationOffset = reduceMotion ? 0 : pageSlideDistance
        selectedKanjiDetail = kanji

        DispatchQueue.main.async {
            withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
                kanjiDetailPresentationOffset = 0
            }
        }

        Task.detached(priority: .userInitiated) {
            guard let loadedDetail = DictionaryDatabase.shared.kanjiDetail(for: kanji.kanji) else { return }

            await MainActor.run {
                guard kanjiPresentationRequestID == requestID else { return }
                selectedKanjiDetail = loadedDetail
            }
        }
    }

    private func dismissKanjiDetail() {
        selectedKanjiDetail = nil
        kanjiDetailPresentationOffset = 0
    }

    // MARK: - Word Row

    private func wordRow(_ match: DictionarySearchMatch) -> some View {
        let word = match.word
        let orderedDefinitions = prioritizedDefinitions(for: word, query: query)
        let firstDef = orderedDefinitions.first ?? ""
        let otherDefs = orderedDefinitions.dropFirst().prefix(3).joined(separator: ", ")
        let shouldHighlightEnglish = shouldHighlightEnglishResults(for: query)
        let shouldPreferJapaneseForRomaji = hasRomajiKanaMatch(for: word, query: query)
        let kanaDisplay = kanaDisplayForms(for: word, query: query)

        return Button {
            guard !isRowSelectionBlocked else { return }

            isSearchFocused = false
            retractHandwritingForDetailPresentation()
            addCurrentQueryToHistory()
            presentDetail(word: word.word, reading: word.reading, prefetchedWord: word)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if shouldHighlightEnglish && !shouldPreferJapaneseForRomaji {
                        primaryGlossLine(firstDefinition: firstDef, otherDefinitions: otherDefs)
                        secondaryJapaneseLine(displayWord: match.displayWord, displayReading: match.displayReading)
                    } else if let kanaDisplay {
                        primaryKanaJapaneseLine(primaryText: kanaDisplay.primary, variantForms: kanaDisplay.variants)
                        secondaryGlossLine(firstDefinition: firstDef, otherDefinitions: otherDefs)
                    } else {
                        primaryJapaneseLine(displayWord: match.displayWord, displayReading: match.displayReading)
                        secondaryGlossLine(firstDefinition: firstDef, otherDefinitions: otherDefs)
                    }

                    resultMetadata(for: word)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                KotobaSymbol(.chevronRight, size: 16)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .padding(.top, 4)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens word details")
    }

    @ViewBuilder
    private func resultMetadata(for word: JishoWord) -> some View {
        let partOfSpeech = word.senses.first?.displayPartsOfSpeech.first
        if word.jlptLevel != nil || word.isCommon || partOfSpeech != nil {
            FlowLayout(spacing: 6, lineSpacing: 4) {
                if let jlpt = word.jlptLevel {
                    KotobaTag(text: jlpt)
                }
                if word.isCommon {
                    KotobaTag(text: "Common")
                }
                if let partOfSpeech {
                    Text(partOfSpeech)
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder
    private func primaryJapaneseLine(displayWord: String, displayReading: String) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 2) {
            Text(highlightedText(displayWord))
                .kotobaFont(.listTitle, weight: .semibold)
                .foregroundStyle(KotobaTheme.textPrimary)

            if !displayReading.isEmpty && displayReading != displayWord {
                Text(highlightedReading(displayReading))
                    .kotobaFont(.property)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func secondaryJapaneseLine(displayWord: String, displayReading: String) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 2) {
            Text(highlightedText(displayWord))
                .kotobaFont(.property, weight: .medium)
                .foregroundStyle(KotobaTheme.textPrimary)

            if !displayReading.isEmpty && displayReading != displayWord {
                Text(highlightedReading(displayReading))
                    .kotobaFont(.property)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func primaryKanaJapaneseLine(primaryText: String, variantForms: [String]) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 2) {
            Text(highlightedText(primaryText))
                .kotobaFont(.listTitle, weight: .semibold)
                .foregroundStyle(KotobaTheme.textPrimary)

            if !variantForms.isEmpty {
                Text(highlightedReading(variantForms.joined(separator: ", ")))
                    .kotobaFont(.property)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func primaryGlossLine(firstDefinition: String, otherDefinitions: String) -> some View {
        if !firstDefinition.isEmpty {
            let glossText = [firstDefinition, otherDefinitions]
                .filter { !$0.isEmpty }
                .joined(separator: "; ")
            Text(highlightedText(glossText))
                .kotobaFont(.listTitle, weight: .semibold)
                .foregroundStyle(KotobaTheme.textPrimary)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private func secondaryGlossLine(firstDefinition: String, otherDefinitions: String) -> some View {
        if !firstDefinition.isEmpty {
            let glossText = [firstDefinition, otherDefinitions]
                .filter { !$0.isEmpty }
                .joined(separator: ", ")

            Text(highlightedText(glossText))
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textPrimary)
                .lineLimit(2)
        }
    }

    private var matchHighlightColor: Color {
        KotobaTheme.highlight
    }

    private func highlightedText(_ text: String) -> AttributedString {
        var attr = AttributedString(text)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !text.isEmpty else { return attr }

        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = text.range(
                of: trimmed,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: cursor..<text.endIndex
              ) {
            if let attrRange = Range(range, in: attr) {
                attr[attrRange].backgroundColor = matchHighlightColor
            }
            cursor = range.upperBound
        }
        return attr
    }

    private func highlightedReading(_ reading: String) -> AttributedString {
        var attr = AttributedString("【")
        attr.append(highlightedText(reading))
        attr.append(AttributedString("】"))
        return attr
    }

    /// The preview lists one sense: the one that matches the query best, otherwise the first.
    /// Listing glosses from every sense ran unrelated meanings together, crude ones included.
    private func prioritizedDefinitions(for word: JishoWord, query: String) -> [String] {
        let senses = word.senses
            .map { sense in
                sense.definitions
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
            .filter { !$0.isEmpty }
        guard var definitions = senses.first else { return [] }

        let normalizedQuery = normalizedGlossSearchTerm(query)
        guard !normalizedQuery.isEmpty else { return definitions }

        // The earliest sense wins a tie, so a query that matches nothing keeps the first sense.
        var bestScore = senseMatchScore(definitions, normalizedQuery: normalizedQuery)
        for sense in senses.dropFirst() {
            let score = senseMatchScore(sense, normalizedQuery: normalizedQuery)
            if score > bestScore {
                definitions = sense
                bestScore = score
            }
        }
        guard definitions.count > 1 else { return definitions }

        return definitions
            .enumerated()
            .sorted { lhs, rhs in
                let lhsScore = glossDisplayPriorityScore(lhs.element, normalizedQuery: normalizedQuery)
                let rhsScore = glossDisplayPriorityScore(rhs.element, normalizedQuery: normalizedQuery)
                if lhsScore != rhsScore {
                    return lhsScore > rhsScore
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func normalizedGlossSearchTerm(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func senseMatchScore(_ definitions: [String], normalizedQuery: String) -> Int {
        definitions.map { glossDisplayPriorityScore($0, normalizedQuery: normalizedQuery) }.max() ?? 0
    }

    private func glossDisplayPriorityScore(_ definition: String, normalizedQuery: String) -> Int {
        let normalizedDefinition = normalizedGlossSearchTerm(definition)
        guard !normalizedDefinition.isEmpty else { return 0 }

        if normalizedDefinition == normalizedQuery {
            return 500
        }
        if normalizedQuery.contains(" ") {
            if normalizedDefinition.hasPrefix(normalizedQuery + " ")
                || normalizedDefinition.hasPrefix(normalizedQuery + ",")
                || normalizedDefinition.hasPrefix(normalizedQuery + " (") {
                return 420
            }
            if containsWholeGlossPhrase(normalizedDefinition, phrase: normalizedQuery) {
                return 340
            }
            return 0
        }

        let tokens = glossDisplayTokens(in: normalizedDefinition)
        guard !tokens.isEmpty else { return 0 }

        if let firstToken = tokens.first {
            if firstToken == normalizedQuery {
                return 420
            }
            if firstToken.hasPrefix(normalizedQuery) {
                return 380
            }
        }
        if tokens.contains(normalizedQuery) {
            return 340
        }
        if tokens.contains(where: { $0.hasPrefix(normalizedQuery) }) {
            return 260
        }
        return 0
    }

    private func glossDisplayTokens(in text: String) -> [String] {
        text.split { character in
            character.unicodeScalars.allSatisfy { !CharacterSet.alphanumerics.contains($0) }
        }.map(String.init)
    }

    private func containsWholeGlossPhrase(_ text: String, phrase: String) -> Bool {
        guard !text.isEmpty, !phrase.isEmpty else { return false }

        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: phrase, range: searchStart..<text.endIndex) {
            let lower = range.lowerBound
            let upper = range.upperBound
            let previous = lower > text.startIndex ? text[text.index(before: lower)] : nil
            let next = upper < text.endIndex ? text[upper] : nil

            if isGlossBoundary(previous) && isGlossBoundary(next) {
                return true
            }

            searchStart = text.index(after: lower)
        }

        return false
    }

    private func isGlossBoundary(_ character: Character?) -> Bool {
        guard let character else { return true }
        return character.unicodeScalars.allSatisfy { !CharacterSet.alphanumerics.contains($0) }
    }

    private func kanaDisplayForms(for word: JishoWord, query: String) -> (primary: String, variants: [String])? {
        guard shouldHighlightKanaResults(for: query) else { return nil }

        let normalizedQuery = normalizedKanaSearchTerm(query)
        let kanaCandidates = deduplicatedJapaneseForms(
            [word.word, word.reading] + word.otherForms.flatMap { [$0.word, $0.reading] }
        )
        let primaryKana = kanaCandidates.first {
            isKanaOnly($0) && normalizedKanaSearchTerm($0) == normalizedQuery
        } ?? kanaCandidates.first(where: isKanaOnly)

        guard let primaryKana, !primaryKana.isEmpty else { return nil }

        let displayPrimaryKana = convertingKana(primaryKana, to: preferredKanaStyle(for: query)) ?? primaryKana
        let variantForms = deduplicatedJapaneseForms(
            [word.word] + word.otherForms.map(\.word)
        ).filter { $0 != primaryKana && $0 != displayPrimaryKana }

        return (displayPrimaryKana, variantForms)
    }

    private func shouldHighlightEnglishResults(for query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if trimmed.contains(where: isJapaneseSearchCharacter) {
            return false
        }

        let scalars = trimmed.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard !scalars.isEmpty else { return false }

        let allowedASCII = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-'")
        return scalars.allSatisfy { allowedASCII.contains($0) }
    }

    private func shouldHighlightKanaResults(for query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        return trimmed.unicodeScalars.contains(where: isKanaScalar)
            && !trimmed.contains(where: isKanjiSearchCharacter)
    }

    private func deduplicatedJapaneseForms(_ forms: [String]) -> [String] {
        var seen = Set<String>()
        var deduplicated: [String] = []

        for form in forms {
            let trimmed = form.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            deduplicated.append(trimmed)
        }

        return deduplicated
    }

    private func normalizedKanaSearchTerm(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let scalars = trimmed.unicodeScalars.map { scalar -> UnicodeScalar in
            let value = scalar.value
            if (0x30A1...0x30F6).contains(value), let hiragana = UnicodeScalar(value - 0x60) {
                return hiragana
            }
            return scalar
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private enum KanaStyle {
        case hiragana
        case katakana
    }

    private func preferredKanaStyle(for text: String) -> KanaStyle? {
        let kanaScalars = text.unicodeScalars.filter { scalar in
            let value = scalar.value
            return (0x3041...0x3096).contains(value) || (0x30A1...0x30F6).contains(value)
        }
        guard !kanaScalars.isEmpty else { return nil }

        let hasHiragana = kanaScalars.contains { (0x3041...0x3096).contains($0.value) }
        let hasKatakana = kanaScalars.contains { (0x30A1...0x30F6).contains($0.value) }

        if hasKatakana && !hasHiragana { return .katakana }
        if hasHiragana && !hasKatakana { return .hiragana }
        return nil
    }

    private func convertingKana(_ text: String, to style: KanaStyle?) -> String? {
        guard let style else { return nil }
        let scalars = text.unicodeScalars.map { scalar -> UnicodeScalar in
            let value = scalar.value
            switch style {
            case .hiragana:
                if (0x30A1...0x30F6).contains(value), let shifted = UnicodeScalar(value - 0x60) {
                    return shifted
                }
            case .katakana:
                if (0x3041...0x3096).contains(value), let shifted = UnicodeScalar(value + 0x60) {
                    return shifted
                }
            }
            return scalar
        }
        return String(String.UnicodeScalarView(scalars))
    }

    private func isKanaOnly(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard !scalars.isEmpty else { return false }
        return scalars.allSatisfy(isKanaScalar)
    }

    private func isKanaScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        return (0x3040...0x309F).contains(value)
            || (0x30A0...0x30FF).contains(value)
            || (0xFF66...0xFF9D).contains(value)
    }

    private func isKanjiSearchCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x4E00...0x9FFF).contains(value)
                || (0x3400...0x4DBF).contains(value)
        }
    }

    private func isJapaneseSearchCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x4E00...0x9FFF).contains(value)
                || (0x3400...0x4DBF).contains(value)
                || (0x3040...0x309F).contains(value)
                || (0x30A0...0x30FF).contains(value)
                || (0xFF66...0xFF9D).contains(value)
        }
    }

    // MARK: - Octopus easter egg

    /// Looking up the mascot's own name makes it wave from above the results.
    static func isOctopusQuery(_ query: String) -> Bool {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["たこ", "タコ", "ﾀｺ", "蛸", "章魚", "octopus", "tako"].contains(normalized)
    }

    private var octopusGreetingRow: some View {
        HStack(spacing: 12) {
            KotobaMascot(pose: .wave, size: 64)
            Text("That’s me! Kotoba’s octopus says hi.")
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kotobaMascotEntrance()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Search History

    private var searchHistoryList: some View {
        Group {
            if searchHistory.groupedEntries.isEmpty {
                ScrollView {
                    KotobaEmptyState(
                        icon: .wordBook,
                        title: "Search the dictionary",
                        message: "Look up a Japanese or English word, or write kanji by hand. The dictionary works offline, and your searches appear here."
                    )
                    .kotobaReadingWidth()
                    .kotobaPageInsets()
                    .padding(.top, 16)
                }
            } else {
                List {
                    ForEach(searchHistory.groupedEntries) { group in
                        historyDateRow(for: group.date)
                            .listRowBackground(KotobaTheme.canvas)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        ForEach(group.entries) { entry in
                            historyRow(entry)
                                .listRowBackground(KotobaTheme.canvas)
                                .listRowSeparatorTint(KotobaTheme.separator)
                                .listRowInsets(resultRowInsets)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        searchHistory.remove(entry)
                                    } label: {
                                        Label("Delete", menuIcon: .trash)
                                    }
                                }
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .scrollDisabled(isNavigationScrollBlocked)
                .scrollContentBackground(.hidden)
                .background(KotobaTheme.canvas)
                .overlay(alignment: .topLeading) {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                }
            }
        }
    }

    private func historyRow(_ entry: SearchHistoryEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            KotobaSymbol(.history, size: 16)
                .foregroundStyle(KotobaTheme.textSecondary)
            Text(entry.query)
                .kotobaFont(.listTitle)
                .foregroundStyle(KotobaTheme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isRowSelectionBlocked else { return }
            handleHistorySelection(entry.query)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Searches again")
    }

    private func historyDateRow(for date: Date) -> some View {
        Text(historyDateTitle(for: date))
            .kotobaFont(.sectionHeading)
            .foregroundStyle(KotobaTheme.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KotobaTheme.pageInset)
            .padding(.top, 20)
            .padding(.bottom, 4)
    }

    private func historyDateTitle(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    // MARK: - Search

    private func scheduleLiveSearch(for newValue: String) {
        liveSearchTask?.cancel()

        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            resetSearchState()
            return
        }

        let searchID = UUID()
        beginSearch(query: trimmed, searchID: searchID)

        liveSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }

            let words = await Task.detached(priority: .userInitiated) {
                let results = DictionaryDatabase.shared.searchResults(trimmed, mode: .fast)
                Self.prepareExampleSentences(for: results, limit: 3)
                return results
            }.value

            guard !Task.isCancelled else { return }

            await MainActor.run {
                applySearchResults(words, for: trimmed, searchID: searchID, addToHistory: false)
            }
        }
    }

    private func performSearch(addToHistory: Bool, dismissKeyboard: Bool) {
        liveSearchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            resetSearchState()
            return
        }

        let searchID = UUID()
        beginSearch(query: trimmed, searchID: searchID)
        if dismissKeyboard {
            isSearchFocused = false
        }

        Task.detached(priority: .userInitiated) {
            let words = DictionaryDatabase.shared.searchResults(trimmed)
            Self.prepareExampleSentences(for: words, limit: 3)

            await MainActor.run { [words] in
                applySearchResults(words, for: trimmed, searchID: searchID, addToHistory: addToHistory)
            }
        }
    }

    private func resetSearchState() {
        activeSearchID = UUID()
        liveSearchTask?.cancel()
        exampleWarmupTask?.cancel()
        searchResults = .empty
        isSearching = false
        lastVisibleSearchQuery = ""
        hasSearched = false
        errorMessage = nil
    }

    private func handleHistorySelection(_ selectedQuery: String) {
        liveSearchTask?.cancel()

        let trimmed = selectedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        suppressNextLiveSearch = true
        searchHistory.add(trimmed)
        query = trimmed
        performSearch(addToHistory: false, dismissKeyboard: true)
    }

    private func addCurrentQueryToHistory() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchHistory.add(trimmed)
    }

    private func applySearchResults(_ words: DictionarySearchResults, for query: String, searchID: UUID, addToHistory: Bool) {
        guard activeSearchID == searchID,
              self.query.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }

        isSearching = false
        lastVisibleSearchQuery = query
        if words.isEmpty {
            searchResults = .empty
            errorMessage = "No results found for \"\(query)\""
        } else {
            searchResults = words
            errorMessage = nil
            warmExampleSentences(for: words)
            if addToHistory {
                searchHistory.add(query)
            }
        }
    }

    private func warmExampleSentences(for results: DictionarySearchResults) {
        exampleWarmupTask?.cancel()

        let matches = Array((results.primaryMatches + results.partialMatches).prefix(8))
        guard !matches.isEmpty else { return }

        exampleWarmupTask = Task.detached(priority: .utility) {
            for match in matches {
                guard !Task.isCancelled else { return }
                DictionaryDatabase.shared.prepareExampleSentences(
                    for: match.word,
                    preferredForm: match.displayWord
                )
            }
        }
    }

    nonisolated private static func prepareExampleSentences(
        for results: DictionarySearchResults,
        limit: Int
    ) {
        for match in (results.primaryMatches + results.partialMatches).prefix(limit) {
            DictionaryDatabase.shared.prepareExampleSentences(
                for: match.word,
                preferredForm: match.displayWord
            )
        }
    }

    private func beginSearch(query: String, searchID: UUID) {
        activeSearchID = searchID
        isSearching = true
        hasSearched = true
        errorMessage = nil
        applyInstantResultsPreview(for: query)
    }

    private func applyInstantResultsPreview(for query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !searchResults.isEmpty else { return }

        let normalizedVisibleQuery = normalizedPreviewQuery(lastVisibleSearchQuery)
        let normalizedQuery = normalizedPreviewQuery(trimmed)
        guard !normalizedVisibleQuery.isEmpty,
              normalizedQuery != normalizedVisibleQuery,
              normalizedQuery.hasPrefix(normalizedVisibleQuery) else { return }

        let filteredPrimary = searchResults.primaryMatches.filter { wordMatchesPreviewQuery($0.word, query: trimmed) }
        let filteredPartial = searchResults.partialMatches.filter { wordMatchesPreviewQuery($0.word, query: trimmed) }
        guard !filteredPrimary.isEmpty || !filteredPartial.isEmpty else { return }

        searchResults = DictionarySearchResults(
            primaryMatches: filteredPrimary,
            partialMatches: filteredPartial,
            kanjiMatch: searchResults.kanjiMatch
        )
        lastVisibleSearchQuery = trimmed
    }

    private func normalizedPreviewQuery(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if trimmed.contains(where: isJapaneseSearchCharacter) {
            return normalizedKanaSearchTerm(trimmed)
        }

        return normalizedGlossSearchTerm(trimmed)
    }

    private func wordMatchesPreviewQuery(_ word: JishoWord, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        if trimmed.contains(where: isJapaneseSearchCharacter) {
            let normalizedQuery = normalizedKanaSearchTerm(trimmed)
            let japaneseForms = deduplicatedJapaneseForms(
                [word.word, word.reading] + word.otherForms.flatMap { [$0.word, $0.reading] }
            )

            return japaneseForms.contains { form in
                normalizedKanaSearchTerm(form).contains(normalizedQuery)
            }
        }

        let normalizedQuery = normalizedGlossSearchTerm(trimmed)
        let latinCandidates =
            [word.word, word.reading]
            + word.senses.flatMap(\.definitions)
            + word.otherForms.flatMap { [$0.word, $0.reading] }

        return latinCandidates.contains { candidate in
            normalizedGlossSearchTerm(candidate).contains(normalizedQuery)
        } || hasRomajiKanaMatch(for: word, query: trimmed)
    }

    private func hasRomajiKanaMatch(for word: JishoWord, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard !trimmed.contains(where: isJapaneseSearchCharacter) else { return false }

        let kanaQueries = RomajiNormalizer.kanaForms(for: normalizedGlossSearchTerm(trimmed))
        guard !kanaQueries.isEmpty else { return false }

        let japaneseForms = deduplicatedJapaneseForms(
            [word.word, word.reading] + word.otherForms.flatMap { [$0.word, $0.reading] }
        )

        return japaneseForms.contains { form in
            let normalizedForm = normalizedKanaSearchTerm(form)
            return kanaQueries.contains { kana in
                normalizedForm.contains(normalizedKanaSearchTerm(kana))
            }
        }
    }
}

private struct DictionaryHandwritingInputPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var drawing: PKDrawing

    let candidates: [String]
    let message: String?
    let bottomSafeAreaInset: CGFloat
    let onDrawingChanged: (PKDrawing) -> Void
    let onStrokeEnded: (PKDrawing) -> Void
    let onCandidateSelected: (String) -> Void
    let onUndo: () -> Void
    let onDelete: () -> Void
    let onDismissPad: () -> Void
    let onKeyboard: () -> Void

    private var handwritingInkColor: UIColor {
        KotobaTheme.UI.textPrimary.resolvedColor(with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light))
    }

    private var handwritingPencilKitInkColor: UIColor {
        guard colorScheme == .dark else { return handwritingInkColor }
        return PKInkingTool.convertColor(handwritingInkColor, from: .light, to: .dark)
    }

    private var handwritingCanvasBackgroundColor: UIColor {
        .clear
    }

    private var handwritingCanvasInterfaceStyle: UIUserInterfaceStyle {
        colorScheme == .dark ? .dark : .light
    }

    /// A status for the recognizer and its model: reading, no match, downloading, or unavailable.
    private var statusIcon: KotobaIcon? {
        guard let message else { return nil }
        if message.localizedCaseInsensitiveContains("download") { return .download }
        if message.localizedCaseInsensitiveContains("connection") { return .offline }
        if message.localizedCaseInsensitiveContains("unavailable") || message.hasPrefix("Could not") { return .alert }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            KotobaSeparator()

            candidateBar

            KotobaSeparator()

            HStack(spacing: 0) {
                ZStack {
                    KotobaTheme.canvas

                    HandwritingGridView()
                        .stroke(KotobaTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    HandwritingCanvasView(
                        drawing: $drawing,
                        backgroundColor: handwritingCanvasBackgroundColor,
                        inkColor: handwritingPencilKitInkColor,
                        interfaceStyle: handwritingCanvasInterfaceStyle,
                        onDrawingChanged: onDrawingChanged,
                        onStrokeEnded: onStrokeEnded
                    )
                    .accessibilityLabel("Handwriting area")
                    .accessibilityHint("Write a Japanese character with your finger")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle()
                    .fill(KotobaTheme.separator)
                    .frame(width: 1)

                VStack(spacing: 0) {
                    handwritingControlButton(.deleteBackward, label: "Delete last character", action: onDelete)
                    KotobaSeparator()
                    handwritingControlButton(.undo, label: "Undo last stroke", action: onUndo)
                        .disabled(drawing.strokes.isEmpty)
                    KotobaSeparator()
                    handwritingControlButton(.chevronDown, label: "Hide handwriting pad", action: onDismissPad)
                }
                .frame(width: 60)
                .background(KotobaTheme.surfaceSubtle)
            }
        }
        .frame(height: 310 + bottomSafeAreaInset)
        .background(KotobaTheme.surfaceSubtle)
        .accessibilityElement(children: .contain)
    }

    private var candidateBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if candidates.isEmpty {
                        HStack(spacing: 8) {
                            if let statusIcon {
                                KotobaSymbol(statusIcon, size: 16)
                                    .foregroundStyle(KotobaTheme.textSecondary)
                            }
                            Text(message ?? "Write a character")
                                .kotobaFont(.control)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                        .accessibilityElement(children: .combine)
                    } else {
                        ForEach(candidates, id: \.self) { candidate in
                            Button {
                                onCandidateSelected(candidate)
                            } label: {
                                Text(candidate)
                                    .kotobaFont(KotobaTextStyle.learning.size(24))
                                    .foregroundStyle(KotobaTheme.textPrimary)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .padding(.horizontal, 4)
                                    .background(KotobaTheme.canvas, in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous)
                                            .strokeBorder(KotobaTheme.controlBorder)
                                    }
                            }
                            .buttonStyle(.plain)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                            .accessibilityLabel("Use \(candidate)")
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            KotobaIconButton(icon: .keyboard, label: "Switch to keyboard", action: onKeyboard)
        }
        .padding(.horizontal, 8)
        .background(KotobaTheme.surfaceSubtle)
    }

    private func handwritingControlButton(_ icon: KotobaIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            KotobaSymbol(icon, size: 20)
                .foregroundStyle(KotobaTheme.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
        .accessibilityLabel(label)
    }
}

private struct HandwritingCanvasView: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    let backgroundColor: UIColor
    let inkColor: UIColor
    let interfaceStyle: UIUserInterfaceStyle
    let onDrawingChanged: (PKDrawing) -> Void
    let onStrokeEnded: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            inkColor: inkColor,
            onDrawingChanged: onDrawingChanged,
            onStrokeEnded: onStrokeEnded
        )
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvasView = EdgePinnedPKCanvasView()
        canvasView.delegate = context.coordinator
        canvasView.backgroundColor = backgroundColor
        canvasView.overrideUserInterfaceStyle = interfaceStyle
        canvasView.isOpaque = false
        canvasView.drawingPolicy = .anyInput
        canvasView.tool = PKInkingTool(.pen, color: inkColor, width: 8)
        canvasView.alwaysBounceVertical = false
        canvasView.alwaysBounceHorizontal = false
        canvasView.contentInset = .zero
        canvasView.scrollIndicatorInsets = .zero
        canvasView.contentInsetAdjustmentBehavior = .never
        canvasView.pinDrawableAreaToVisibleBounds()
        return canvasView
    }

    func updateUIView(_ canvasView: PKCanvasView, context: Context) {
        context.coordinator.inkColor = inkColor
        canvasView.backgroundColor = backgroundColor
        canvasView.overrideUserInterfaceStyle = interfaceStyle
        canvasView.tool = PKInkingTool(.pen, color: inkColor, width: 8)
        canvasView.contentInset = .zero
        canvasView.scrollIndicatorInsets = .zero
        canvasView.contentInsetAdjustmentBehavior = .never
        if let canvasView = canvasView as? EdgePinnedPKCanvasView {
            canvasView.pinDrawableAreaToVisibleBounds()
        }

        let currentData = canvasView.drawing.dataRepresentation()
        let incomingData = drawing.dataRepresentation()
        guard currentData != incomingData else { return }

        context.coordinator.isApplyingExternalDrawing = true
        canvasView.drawing = drawing
        context.coordinator.isApplyingExternalDrawing = false
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var isApplyingExternalDrawing = false
        var inkColor: UIColor
        private let onDrawingChanged: (PKDrawing) -> Void
        private let onStrokeEnded: (PKDrawing) -> Void

        init(
            inkColor: UIColor,
            onDrawingChanged: @escaping (PKDrawing) -> Void,
            onStrokeEnded: @escaping (PKDrawing) -> Void
        ) {
            self.inkColor = inkColor
            self.onDrawingChanged = onDrawingChanged
            self.onStrokeEnded = onStrokeEnded
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalDrawing else { return }
            onDrawingChanged(canvasView.drawing)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalDrawing else { return }
            onStrokeEnded(canvasView.drawing)
        }
    }
}

private final class EdgePinnedPKCanvasView: PKCanvasView {
    override func layoutSubviews() {
        super.layoutSubviews()
        pinDrawableAreaToVisibleBounds()
    }

    override func adjustedContentInsetDidChange() {
        super.adjustedContentInsetDidChange()
        pinDrawableAreaToVisibleBounds()
    }

    func pinDrawableAreaToVisibleBounds() {
        let targetSize = bounds.size
        guard targetSize.width > 0, targetSize.height > 0 else { return }

        if contentSize != targetSize {
            contentSize = targetSize
        }

        if contentInset != .zero {
            contentInset = .zero
        }

        scrollIndicatorInsets = .zero

        if contentOffset != .zero {
            setContentOffset(.zero, animated: false)
        }
    }
}

private struct HandwritingGridView: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let columns = 4
        let rows = 3

        for index in 1..<columns {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(columns)
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }

        for index in 1..<rows {
            let y = rect.minY + rect.height * CGFloat(index) / CGFloat(rows)
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }

        return path
    }
}

private func candidateFragments(_ candidate: String) -> [String] {
    let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return [] }

    let japaneseCharacters = trimmed.filter { containsJapaneseWritingCharacter($0) }
    if !japaneseCharacters.isEmpty {
        return japaneseCharacters.map(String.init)
    }

    return []
}

private func deduplicatedHandwritingCandidates(_ candidates: [String]) -> [String] {
    var seen = Set<String>()
    var deduplicated: [String] = []

    for candidate in candidates {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
        deduplicated.append(trimmed)
        if deduplicated.count == 12 { break }
    }

    return deduplicated
}

#if canImport(MLKitDigitalInkRecognition)
private actor MLKitJapaneseHandwritingRecognizer {
    static let shared = MLKitJapaneseHandwritingRecognizer()

    let isAvailable: Bool

    private let model: DigitalInkRecognitionModel?
    private let recognizer: DigitalInkRecognizer?
    private var downloadInProgress = false
    private var downloadFailed = false
    private var downloadObservers: [NSObjectProtocol] = []
    private var downloadWaiters: [CheckedContinuation<Bool, Never>] = []

    private static let retryMessage = "Retrying Japanese handwriting download. Check your connection."

    private init() {
        guard let modelIdentifier = DigitalInkRecognitionModelIdentifier(forLanguageTag: "ja") else {
            isAvailable = false
            model = nil
            recognizer = nil
            return
        }

        let model = DigitalInkRecognitionModel(modelIdentifier: modelIdentifier)
        let options = DigitalInkRecognizerOptions(model: model)
        self.isAvailable = true
        self.model = model
        self.recognizer = DigitalInkRecognizer.digitalInkRecognizer(options: options)
    }

    func recognize(
        drawing: PKDrawing,
        preContext: String,
        onModelDownload: @Sendable (String) async -> Void
    ) async -> HandwritingRecognitionResult {
        guard !drawing.strokes.isEmpty else { return .success([]) }
        guard let model, let recognizer else { return .failure("Japanese handwriting unavailable") }

        let modelManager = ModelManager.modelManager()
        if !modelManager.isModelDownloaded(model) {
            let retrying = downloadFailed
            requestModelDownloadIfNeeded(model, modelManager: modelManager)
            await onModelDownload(retrying ? Self.retryMessage : "Downloading Japanese handwriting model...")
            // Read this drawing as soon as the model arrives instead of waiting for another stroke.
            guard await waitForModelDownload() else { return .failure(Self.retryMessage) }
            guard !Task.isCancelled else { return .success([]) }
        }

        let ink = Self.ink(from: drawing)
        let context = DigitalInkRecognitionContext(
            preContext: String(preContext.suffix(20)),
            writingArea: nil
        )

        do {
            let result = try await recognizer.recognize(ink: ink, context: context)
            let candidates = result.candidates
                .map(\.text)
                .flatMap(candidateFragments)

            return .success(deduplicatedHandwritingCandidates(candidates))
        } catch {
            return .failure("Japanese handwriting unavailable")
        }
    }

    private func requestModelDownloadIfNeeded(
        _ model: DigitalInkRecognitionModel,
        modelManager: ModelManager
    ) {
        guard !downloadInProgress else { return }
        downloadInProgress = true
        downloadFailed = false

        let modelName = model.name
        for name in [Notification.Name.mlkitModelDownloadDidSucceed, .mlkitModelDownloadDidFail] {
            let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                guard let completedModel = notification.userInfo?[ModelDownloadUserInfoKey.remoteModel] as? RemoteModel,
                      completedModel.name == modelName else { return }
                let failed = notification.name == .mlkitModelDownloadDidFail
                Task { await self?.finishModelDownload(failed: failed) }
            }
            downloadObservers.append(observer)
        }

        let conditions = ModelDownloadConditions(
            allowsCellularAccess: true,
            allowsBackgroundDownloading: true
        )
        _ = modelManager.download(model, conditions: conditions)
    }

    /// True when the download requested by `recognize` succeeded.
    private func waitForModelDownload() async -> Bool {
        guard downloadInProgress else { return !downloadFailed }
        return await withCheckedContinuation { downloadWaiters.append($0) }
    }

    private func finishModelDownload(failed: Bool) {
        downloadInProgress = false
        downloadFailed = failed
        downloadObservers.forEach { NotificationCenter.default.removeObserver($0) }
        downloadObservers.removeAll()
        downloadWaiters.forEach { $0.resume(returning: !failed) }
        downloadWaiters.removeAll()
    }

    private static func ink(from drawing: PKDrawing) -> Ink {
        var mlStrokes: [Stroke] = []
        var timeBase = 0

        for stroke in drawing.strokes {
            var mlPoints: [StrokePoint] = []
            var lastTimestamp = timeBase

            for point in stroke.path {
                let timestamp = timeBase + max(0, Int(point.timeOffset * 1000))
                lastTimestamp = max(lastTimestamp, timestamp)
                mlPoints.append(
                    StrokePoint(
                        x: Float(point.location.x),
                        y: Float(point.location.y),
                        t: timestamp
                    )
                )
            }

            guard !mlPoints.isEmpty else { continue }
            mlStrokes.append(Stroke(points: mlPoints))
            timeBase = lastTimestamp + 1
        }

        return Ink(strokes: mlStrokes)
    }
}
#endif

private func containsJapaneseWritingCharacter(_ character: Character) -> Bool {
    character.unicodeScalars.contains { scalar in
        let value = scalar.value
        return (0x4E00...0x9FFF).contains(value)
            || (0x3400...0x4DBF).contains(value)
            || (0x3040...0x309F).contains(value)
            || (0x30A0...0x30FF).contains(value)
            || (0xFF66...0xFF9D).contains(value)
    }
}

struct DictionaryAccessButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                KotobaSymbol(.dictionary, size: 18)
                Text("Dictionary")
                    .kotobaFont(.control)
            }
            .foregroundStyle(KotobaTheme.textPrimary)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle(radius: KotobaTheme.controlRadius))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityShowsLargeContentViewer {
            Label("Dictionary", menuIcon: .dictionary)
        }
        .accessibilityIdentifier("dictionary-access-button")
        .accessibilityLabel("Open dictionary")
        .accessibilityHint("Search for a Japanese or English word")
    }
}

enum DictionaryAccessLayout {
    static let minimumBottomClearance: CGFloat = 34
}

#if DEBUG
struct DictionaryAccessLayoutFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newValue in newValue })
    }
}

extension View {
    func dictionaryAccessLayoutFrame(_ identifier: String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: DictionaryAccessLayoutFrameKey.self,
                    value: [identifier: proxy.frame(in: .global)]
                )
            }
        }
    }
}
#endif

private struct DictionarySheetContent: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DictionaryView(
            isPresented: true,
            onDismiss: { dismiss() }
        )
        // A sheet's card already sets it off the top edge, wherever it was opened from.
        .environment(\.kotobaTopEdgeInset, 0)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct BesideDictionaryColumnKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True for a page shown beside the dictionary column on a wide window, which needs no
    /// Dictionary button of its own.
    var isBesideDictionaryColumn: Bool {
        get { self[BesideDictionaryColumnKey.self] }
        set { self[BesideDictionaryColumnKey.self] = newValue }
    }
}

private struct DictionaryAccessModifier: ViewModifier {
    @Binding var isPresented: Bool
    let showsButton: Bool
    @Environment(\.isBesideDictionaryColumn) private var isBesideDictionaryColumn
    @Environment(\.kotobaBottomHugsSafeArea) private var bottomHugsSafeArea
    @State private var bottomSafeAreaInset: CGFloat = 0
    @ObservedObject private var keyboard = KotobaKeyboard.shared

    /// On a Duo the keyboard covers the bar, the way it covers Home's mic bar, instead of lifting it
    /// (user decision, October 26, 2026). Other iPhones lift it above the keyboard.
    private var isCoveredByKeyboard: Bool {
        bottomHugsSafeArea && keyboard.isVisible
    }

    /// The button keeps the minimum clearance from the screen bottom. A Duo counts the safe area
    /// toward it, so the button sits on the safe-area edge; other iPhones add it on top.
    private var bottomPadding: CGFloat {
        guard bottomHugsSafeArea else { return DictionaryAccessLayout.minimumBottomClearance }
        return max(0, DictionaryAccessLayout.minimumBottomClearance - bottomSafeAreaInset)
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsButton && !isBesideDictionaryColumn && !isCoveredByKeyboard {
                    // A reserved, opaque bar rather than a floating button over content.
                    VStack(spacing: 0) {
                        KotobaSeparator()
                        HStack {
                            Spacer()
                            DictionaryAccessButton {
                                isPresented = true
                            }
#if DEBUG
                            .dictionaryAccessLayoutFrame("dictionary-access-button")
#endif
                            Spacer()
                        }
                        .padding(.top, 4)
                        .padding(.bottom, bottomPadding)
                    }
                    .background(KotobaTheme.canvas.ignoresSafeArea(edges: .bottom))
                }
            }
            // Read outside the bar's inset, so the value is the container's own safe area.
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.bottom
            } action: { inset in
                bottomSafeAreaInset = inset
            }
            .sheet(isPresented: $isPresented) {
                DictionarySheetContent()
            }
    }
}

extension View {
    func dictionarySheet(isPresented: Binding<Bool>) -> some View {
        modifier(DictionaryAccessModifier(isPresented: isPresented, showsButton: false))
    }

    func dictionaryAccess(isPresented: Binding<Bool>, showsButton: Bool = true) -> some View {
        modifier(DictionaryAccessModifier(isPresented: isPresented, showsButton: showsButton))
    }
}

#if DEBUG
#Preview("History") {
    let calendar = Calendar(identifier: .gregorian)
    let today = Date()
    let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
    let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: today) ?? today

    let previewHistory = SearchHistoryStore.preview(entries: [
        SearchHistoryEntry(query: "結婚", date: today),
        SearchHistoryEntry(query: "Discontinued", date: today),
        SearchHistoryEntry(query: "それが", date: today),
        SearchHistoryEntry(query: "Run", date: yesterday),
        SearchHistoryEntry(query: "To discontinue", date: yesterday),
        SearchHistoryEntry(query: "Finding", date: yesterday),
        SearchHistoryEntry(query: "Discontinue", date: yesterday),
        SearchHistoryEntry(query: "Hello", date: twoDaysAgo),
        SearchHistoryEntry(query: "Discovery", date: twoDaysAgo)
    ])

    DictionaryView(
        isPresented: true,
        onDismiss: {},
        searchHistoryStore: previewHistory
    )
    .preferredColorScheme(.dark)
}
#endif
