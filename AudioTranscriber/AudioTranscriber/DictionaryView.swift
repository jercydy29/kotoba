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
    static let settleAnimation: Animation = .spring(response: 0.26, dampingFraction: 0.88)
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

struct DictionaryView: View {
    private struct DetailSnapshot {
        let word: String
        let reading: String
        let prefetchedWord: JishoWord?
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

    init(
        isPresented: Bool,
        onDismiss: @escaping () -> Void,
        onDetailPresentationChanged: @escaping (Bool) -> Void = { _ in },
        searchHistoryStore: SearchHistoryStore = .shared
    ) {
        self.isPresented = isPresented
        self.onDismiss = onDismiss
        self.onDetailPresentationChanged = onDetailPresentationChanged
        _searchHistory = StateObject(wrappedValue: searchHistoryStore)
    }

    private var glassTint: Color {
        AppTheme.glassTint(for: colorScheme)
    }

    private var chromeStroke: Color {
        AppTheme.chromeStroke(for: colorScheme)
    }

    private var surfaceShadow: Color {
        AppTheme.surfaceShadow(for: colorScheme)
    }

    private var primaryIconColor: Color {
        AppTheme.primaryIconColor(for: colorScheme)
    }

    private var secondaryIconColor: Color {
        AppTheme.secondaryIconColor(for: colorScheme)
    }

    private var tertiaryIconColor: Color {
        AppTheme.tertiaryIconColor(for: colorScheme)
    }

    private var dictionaryCardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.94)
    }

    private var dictionaryCardBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var historySeparatorTint: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var resultsSectionHeaderText: Color {
        AppTheme.secondaryIconColor(for: colorScheme)
    }

    private var currentBottomSafeAreaInset: CGFloat {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) {
                return keyWindow.safeAreaInsets.bottom
            }
        }
        return 0
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack {
                    Text("Dictionary")
                        .font(.system(.title2, design: .serif, weight: .semibold))
                        .foregroundStyle(primaryIconColor)

                    Spacer()

                    Button("Done", action: dismissDictionary)
                        .font(AppTypography.ui(size: 16, relativeTo: .body, weight: .semibold))
                        .foregroundStyle(primaryIconColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 12)

                Group {
                    if !hasSearched {
                        searchHistoryList
                    } else {
                        searchResultsScrollView(containerWidth: proxy.size.width)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .animation(.easeInOut(duration: 0.18), value: hasSearched)
                .simultaneousGesture(navigationSwipeGesture(containerWidth: proxy.size.width))

                searchBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
            }
            .background(AppTheme.screenBackground(for: colorScheme).ignoresSafeArea(.all))
            .compositingGroup()
            .contentShape(Rectangle())
            .overlay {
                if let snapshot = currentDetailSnapshot {
                    WordDetailView(
                        initialWord: snapshot.word,
                        initialReading: snapshot.reading,
                        initialWordData: snapshot.prefetchedWord,
                        isPresented: $showDetail
                    ) { word, reading in
                        updateCurrentDetail(word: word, reading: reading)
                    }
                    .allowsHitTesting(showDetail)
                    .offset(x: detailOverlayOffset)
                    .animation(.spring(response: 0.32, dampingFraction: 0.88), value: detailOverlayOffset)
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
                    .animation(.spring(response: 0.32, dampingFraction: 0.88), value: kanjiDetailPresentationOffset)
                    .zIndex(2)
                }
            }
        }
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
        }
        .onChange(of: showDetail) { detailPresented in
            if !detailPresented { detailPresentationOffset = 0 }
            onDetailPresentationChanged(detailPresented)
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
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: inputMode)
        .font(AppTypography.ui(size: 17, relativeTo: .body))
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(secondaryIconColor)

            TextField("Search word or phrase...", text: $query)
                .font(JapaneseFont.font(
                    for: query,
                    size: 15,
                    weight: .regular,
                    fallback: AppTypography.ui(size: 15, relativeTo: .body)
                ))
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
                    if !focused {
                        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.count >= 2 {
                            searchHistory.add(trimmed)
                        }
                    }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        if isPresented {
                            Spacer()

                            Button {
                                toggleInputMode()
                            } label: {
                                Label(inputModeToggleAccessibilityLabel, systemImage: inputModeToggleIcon)
                            }
                            .accessibilityLabel(inputModeToggleAccessibilityLabel)
                        }
                    }
                }

            Button {
                liveSearchTask?.cancel()
                handwritingCompositionBaseQuery = nil
                query = ""
                searchResults = .empty
                isSearching = false
                lastVisibleSearchQuery = ""
                hasSearched = false
                errorMessage = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(secondaryIconColor)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")
            .opacity(query.isEmpty ? 0 : 1)
            .allowsHitTesting(!query.isEmpty)
        }
        .frame(minHeight: 56)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .textInputSurface(colorScheme: colorScheme, cornerRadius: 24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(
                    isSearchFocused ? .brandSecondary.opacity(0.85) : Color.clear,
                    lineWidth: 1.5
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .onTapGesture {
            switchToKeyboard(focusSearch: true)
        }
    }

    // MARK: - Input Mode

    private var inputModeToggleIcon: String {
        inputMode == .keyboard ? "pencil.tip" : "keyboard"
    }

    private var inputModeToggleAccessibilityLabel: String {
        inputMode == .keyboard ? "Switch to handwriting" : "Switch to keyboard"
    }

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

            let result = await recognizeHandwritingCandidates(from: drawing, preContext: preContext)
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

    private func recognizeHandwritingCandidates(from drawing: PKDrawing, preContext: String) async -> HandwritingRecognitionResult {
#if canImport(MLKitDigitalInkRecognition)
        if MLKitJapaneseHandwritingRecognizer.shared.isAvailable {
            return await MLKitJapaneseHandwritingRecognizer.shared.recognize(
                drawing: drawing,
                preContext: preContext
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
                ScrollView(showsIndicators: false) {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(tertiaryIconColor)
                        Text(error)
                            .font(AppTypography.content(for: error, size: 14, weight: .medium))
                            .foregroundStyle(secondaryIconColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 60)
                    .padding(.bottom, 40)
                }
            } else {
                List {
                    if let kanjiMatch = searchResults.kanjiMatch {
                        searchSectionHeader("Kanji")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        kanjiRow(kanjiMatch)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }

                    if !searchResults.primaryMatches.isEmpty, searchResults.kanjiMatch != nil {
                        searchSectionHeader("Words")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                    }

                    ForEach(searchResults.primaryMatches) { match in
                        wordRow(match)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowSeparatorTint(historySeparatorTint)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }

                    if !searchResults.partialMatches.isEmpty {
                        searchSectionHeader(searchResults.isPhraseBreakdown ? "Words in phrase" : "Partial matches")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        ForEach(searchResults.partialMatches) { match in
                            wordRow(match)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowSeparatorTint(historySeparatorTint)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .overlay(alignment: .topLeading) {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                }
            }
        }
        .scrollDisabled(isNavigationScrollBlocked)
        .simultaneousGesture(scrollLockGesture)
    }

    private func searchSectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(AppTypography.ui(size: 11, relativeTo: .caption, weight: .semibold))
            .tracking(1.5)
            .foregroundStyle(resultsSectionHeaderText)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 7)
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
        animateInFromRight: Bool = true
    ) {
        detailWord = word
        detailReading = reading
        detailPrefetchedWord = prefetchedWord
        lastViewedDetail = DetailSnapshot(word: word, reading: reading, prefetchedWord: prefetchedWord)
        guard animateInFromRight else {
            detailPresentationOffset = 0
            showDetail = true
            return
        }

        detailPresentationOffset = UIScreen.main.bounds.width
        showDetail = true
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            detailPresentationOffset = 0
        }
    }

    private func updateCurrentDetail(word: String, reading: String) {
        detailWord = word
        detailReading = reading
        detailPrefetchedWord = nil
        lastViewedDetail = DetailSnapshot(word: word, reading: reading, prefetchedWord: nil)
    }

    private func dismissDictionary() {
        activeSearchID = UUID()
        isSearchFocused = false
        liveSearchTask?.cancel()
        onDismiss()
    }

    private var currentDetailSnapshot: DetailSnapshot? {
        if showDetail {
            return DetailSnapshot(word: detailWord, reading: detailReading, prefetchedWord: detailPrefetchedWord)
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

        withAnimation(HorizontalNavigationGestureProfile.settleAnimation) {
            interactiveReopenOffset = 0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + HorizontalNavigationGestureProfile.dismissDuration) {
            isInteractiveReopenActive = false
            interactiveReopenOffset = 0
        }
    }

    private func cancelInteractiveReopen(to containerWidth: CGFloat) {
        withAnimation(.easeOut(duration: HorizontalNavigationGestureProfile.cancelDuration)) {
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
            HStack(alignment: .top, spacing: 14) {
                Text(kanji.kanji)
                    .font(JapaneseFont.font(size: 40, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 52)

                VStack(alignment: .leading, spacing: 4) {
                    if !kanji.meanings.isEmpty {
                        Text(meanings)
                            .font(AppTypography.content(for: meanings, size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !kanji.kunReadings.isEmpty {
                        (
                            Text("Kun: ").font(AppTypography.ui(size: 14, weight: .medium))
                            + Text(kanji.kunReadings.joined(separator: ", "))
                                .font(JapaneseFont.font(size: 14, weight: .medium))
                        )
                            .foregroundStyle(secondaryIconColor)
                            .lineLimit(1)
                    }

                    if !kanji.onReadings.isEmpty {
                        (
                            Text("On: ").font(AppTypography.ui(size: 14, weight: .medium))
                            + Text(kanji.onReadings.joined(separator: ", "))
                                .font(JapaneseFont.font(size: 14, weight: .medium))
                        )
                            .foregroundStyle(secondaryIconColor)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(secondaryIconColor)
                    .padding(.top, 10)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 13)
            .background(dictionaryCardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(dictionaryCardBorder, lineWidth: 0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Open kanji details for \(kanji.kanji)")
    }

    private func presentKanjiDetail(_ kanji: KanjiDetail) {
        let requestID = UUID()
        kanjiPresentationRequestID = requestID

        // Show the summary immediately and slide in. The expanded data
        // (compounds + stroke-order SVG) is fetched below and merged in
        // when ready, so the user never sees a loading spinner.
        kanjiDetailPresentationOffset = UIScreen.main.bounds.width
        selectedKanjiDetail = kanji

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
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
            HStack(alignment: .top) {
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
                }

                Spacer()

                if word.isCommon {
                    Text("C")
                        .font(AppTypography.ui(size: 10, weight: .semibold))
                        .foregroundStyle(Color.jade)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
                        .accessibilityLabel("Common")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .background(dictionaryCardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(dictionaryCardBorder, lineWidth: 0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func primaryJapaneseLine(displayWord: String, displayReading: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(highlightedText(displayWord))
                .font(JapaneseFont.font(size: 18, relativeTo: .title3, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !displayReading.isEmpty && displayReading != displayWord {
                Text(highlightedReading(displayReading))
                    .font(JapaneseFont.font(size: 17, relativeTo: .body, weight: .medium))
                    .foregroundStyle(Color.brandSecondary)
                    .lineLimit(1)
                }
        }
    }

    @ViewBuilder
    private func secondaryJapaneseLine(displayWord: String, displayReading: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(highlightedText(displayWord))
                .font(JapaneseFont.font(size: 16, relativeTo: .body, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !displayReading.isEmpty && displayReading != displayWord {
                Text(highlightedReading(displayReading))
                    .font(JapaneseFont.font(size: 15, relativeTo: .body, weight: .medium))
                    .foregroundStyle(secondaryIconColor)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func primaryKanaJapaneseLine(primaryText: String, variantForms: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(highlightedText(primaryText))
                .font(JapaneseFont.font(size: 18, relativeTo: .title3, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !variantForms.isEmpty {
                Text(highlightedReading(variantForms.joined(separator: ", ")))
                    .font(JapaneseFont.font(size: 17, relativeTo: .body, weight: .medium))
                    .foregroundStyle(Color.brandSecondary)
                    .lineLimit(1)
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
                .font(AppTypography.content(for: glossText, size: 18, relativeTo: .headline, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func secondaryGlossLine(firstDefinition: String, otherDefinitions: String) -> some View {
        if !firstDefinition.isEmpty {
            let glossText = [firstDefinition, otherDefinitions]
                .filter { !$0.isEmpty }
                .joined(separator: ", ")

            Text(highlightedText(glossText))
                .font(AppTypography.content(for: glossText, size: 16, relativeTo: .body, weight: .medium))
                .foregroundStyle(secondaryIconColor)
                .lineLimit(1)
        }
    }

    private var matchHighlightColor: Color {
        AppTheme.highlight.opacity(colorScheme == .dark ? 0.34 : 0.45)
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

    private func prioritizedDefinitions(for word: JishoWord, query: String) -> [String] {
        let definitions = word.senses
            .flatMap(\.definitions)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard definitions.count > 1 else { return definitions }

        let normalizedQuery = normalizedGlossSearchTerm(query)
        guard !normalizedQuery.isEmpty else { return definitions }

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

    // MARK: - Search History

    private var searchHistoryList: some View {
        Group {
            if searchHistory.groupedEntries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(tertiaryIconColor)
                    Text("Search for a Japanese or English word")
                        .font(AppTypography.ui(size: 14, weight: .medium))
                        .foregroundStyle(secondaryIconColor)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
            } else {
                List {
                    ForEach(searchHistory.groupedEntries) { group in
                        historyDateRow(for: group.date)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())

                        ForEach(group.entries) { entry in
                            historyRow(entry)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowSeparatorTint(historySeparatorTint)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        searchHistory.remove(entry)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                }
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 1)
                .scrollDisabled(isNavigationScrollBlocked)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .overlay(alignment: .topLeading) {
                    ScrollViewGestureBlocker(isBlocking: isNavigationScrollBlocked)
                        .frame(width: 0, height: 0)
                }
            }
        }
    }

    private func historyRow(_ entry: SearchHistoryEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(secondaryIconColor)
            Text(entry.query)
                .font(JapaneseFont.font(
                    for: entry.query,
                    size: 16,
                    weight: .semibold,
                    fallback: AppTypography.ui(size: 16, relativeTo: .body, weight: .semibold)
                ))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 13)
        .background(dictionaryCardFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(dictionaryCardBorder, lineWidth: 0.8)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isRowSelectionBlocked else { return }
            handleHistorySelection(entry.query)
        }
        .accessibilityAddTraits(.isButton)
    }

    private func historyDateRow(for date: Date) -> some View {
        Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
            .font(AppTypography.ui(size: 11, relativeTo: .caption, weight: .semibold))
            .tracking(1.3)
            .textCase(.uppercase)
            .foregroundStyle(resultsSectionHeaderText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 7)
    }

    @ViewBuilder
    private func circularControlButton(icon: String, iconSize: CGFloat, size: CGFloat) -> some View {
        let shape = Circle()

        Image(systemName: icon)
            .font(.system(size: iconSize, weight: .bold))
            .foregroundStyle(primaryIconColor)
            .frame(width: size, height: size)
            .iconSurface(colorScheme: colorScheme, shape: shape, tint: AppTheme.iconGlassTint(for: colorScheme))
            .overlay {
                shape.strokeBorder(chromeStroke, lineWidth: 0.75)
            }
            .shadow(color: surfaceShadow, radius: 8, y: 4)
            .minimumTapTarget()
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

    private var panelBackground: Color {
        colorScheme == .dark ? Color(uiColor: .systemGray6) : Color(uiColor: .systemGray5)
    }

    private var keyBackground: Color {
        colorScheme == .dark ? Color(uiColor: .secondarySystemBackground) : Color.white.opacity(0.92)
    }

    private var handwritingInkColor: UIColor {
        colorScheme == .dark ? .white : .black
    }

    private var handwritingPencilKitInkColor: UIColor {
        guard colorScheme == .dark else { return handwritingInkColor }
        return PKInkingTool.convertColor(handwritingInkColor, from: .light, to: .dark)
    }

    private var handwritingPadColor: Color {
        colorScheme == .dark ? Color(uiColor: .systemGray6) : .white
    }

    private var handwritingCanvasBackgroundColor: UIColor {
        colorScheme == .dark ? .systemGray6 : .white
    }

    private var handwritingCanvasInterfaceStyle: UIUserInterfaceStyle {
        colorScheme == .dark ? .dark : .light
    }

    private var handwritingGridColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
    }

    var body: some View {
        VStack(spacing: 0) {
            candidateBar

            HStack(spacing: 0) {
                ZStack {
                    handwritingPadColor

                    HandwritingGridView()
                        .stroke(handwritingGridColor, lineWidth: 0.7)

                    HandwritingCanvasView(
                        drawing: $drawing,
                        backgroundColor: handwritingCanvasBackgroundColor,
                        inkColor: handwritingPencilKitInkColor,
                        interfaceStyle: handwritingCanvasInterfaceStyle,
                        onDrawingChanged: onDrawingChanged,
                        onStrokeEnded: onStrokeEnded
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 0) {
                    handwritingControlButton("delete.left.fill", action: onDelete)
                    Divider()
                    handwritingControlButton("arrow.uturn.backward", action: onUndo)
                    Divider()
                    handwritingControlButton("chevron.down", action: onDismissPad)
                }
                .frame(width: 58)
                .background(Color(uiColor: .systemGray4).opacity(colorScheme == .dark ? 0.45 : 0.7))
            }
        }
        .frame(height: 310 + bottomSafeAreaInset)
        .background(panelBackground)
        .overlay(alignment: .top) {
            Divider()
        }
        .accessibilityElement(children: .contain)
    }

    private var candidateBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if candidates.isEmpty {
                        Text(message ?? "Write kanji")
                            .font(AppTypography.content(for: message ?? "Write kanji", size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(height: 44)
                            .padding(.horizontal, 8)
                    } else {
                        ForEach(candidates, id: \.self) { candidate in
                            Button {
                                onCandidateSelected(candidate)
                            } label: {
                                Text(candidate)
                                    .font(JapaneseFont.font(size: 24, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .frame(minWidth: 46, minHeight: 44)
                                    .padding(.horizontal, 6)
                                    .background(keyBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Use \(candidate)")
                        }
                    }
                }
            }

            Button(action: onKeyboard) {
                Image(systemName: "keyboard")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.brandSecondary)
                    .frame(width: 46, height: 44)
                    .background(keyBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch to keyboard")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(panelBackground)
    }

    private func handwritingControlButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        canvasView.isOpaque = true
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

    func recognize(drawing: PKDrawing, preContext: String) async -> HandwritingRecognitionResult {
        guard !drawing.strokes.isEmpty else { return .success([]) }
        guard let model, let recognizer else { return .failure("Japanese handwriting unavailable") }

        let modelManager = ModelManager.modelManager()
        guard modelManager.isModelDownloaded(model) else {
            let retrying = downloadFailed
            requestModelDownloadIfNeeded(model, modelManager: modelManager)
            return .failure(retrying
                ? "Retrying Japanese handwriting download. Check your connection."
                : "Downloading Japanese handwriting model...")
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

    private func finishModelDownload(failed: Bool) {
        downloadInProgress = false
        downloadFailed = failed
        downloadObservers.forEach { NotificationCenter.default.removeObserver($0) }
        downloadObservers.removeAll()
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "book.closed")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct DictionaryAccessModifier: ViewModifier {
    @Binding var isPresented: Bool
    let showsButton: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsButton {
                    HStack {
                        Spacer()
                        DictionaryAccessButton {
                            isPresented = true
                        }
                        .padding(4)
                        .background(AppTheme.cardFill(for: colorScheme), in: Circle())
                        .overlay {
                            Circle().strokeBorder(
                                AppTheme.chromeStroke(for: colorScheme),
                                lineWidth: 0.75
                            )
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
#if DEBUG
                        .dictionaryAccessLayoutFrame("dictionary-access-button")
#endif
                        Spacer()
                    }
                    .padding(.top, 8)
                    .padding(.bottom, DictionaryAccessLayout.minimumBottomClearance)
                }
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

    func dictionaryAccess(isPresented: Binding<Bool>) -> some View {
        modifier(DictionaryAccessModifier(isPresented: isPresented, showsButton: true))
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
