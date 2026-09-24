import SwiftUI
import WebKit

struct VocabularyDetailContext: Equatable, Sendable {
    let word: String
    let reading: String
    let meaning: String

    init(word: String, reading: String, meaning: String) {
        self.word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        self.meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isPresentable: Bool {
        !word.isEmpty && (!reading.isEmpty || !meaning.isEmpty)
    }

    func shouldUseGeneratedDetail(resolvedWord: JishoWord?) -> Bool {
        guard isPresentable else { return false }
        guard let resolvedWord else { return true }

        let targetForms = Set(
            [word, reading]
                .map(Self.normalizedDictionaryForm)
                .filter { !$0.isEmpty }
        )
        guard !targetForms.isEmpty else { return false }

        let resolvedForms = ([resolvedWord.word, resolvedWord.reading] + resolvedWord.otherForms.flatMap { [$0.word, $0.reading] })
            .map(Self.normalizedDictionaryForm)
            .filter { !$0.isEmpty }

        return resolvedForms.allSatisfy { !targetForms.contains($0) }
    }

    private static func normalizedDictionaryForm(_ value: String) -> String {
        let trimmed = value
            .precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let normalized = NSMutableString(string: trimmed)
        CFStringTransform(normalized, nil, kCFStringTransformHiraganaKatakana, true)
        return normalized as String
    }
}

struct WordDetailView: View {
    let initialWord: String
    let initialReading: String
    let initialWordData: JishoWord?
    let vocabularyContext: VocabularyDetailContext?
    @Binding var isPresented: Bool
    var onDisplayedWordChanged: (String, String) -> Void = { _, _ in }

    @StateObject private var favorites = FavoritesStore.shared
    @AppStorage("isSubscribed") private var isSubscribed = false
    @State private var jishoWord: JishoWord?
    @State private var viewState: ViewState = .loading
    @State private var currentSearchWord: String = ""
    @State private var showPaywall = false
    @State private var kanjiDetails: [KanjiDetail] = []
    @State private var conjugationTable: ConjugationTable?
    @State private var exampleSentences: [ExampleSentence] = []
    @State private var selectedKanjiDetail: KanjiDetail?
    @State private var isLoadingExampleSentences = false
    @State private var examplesRequestID = UUID()
    @StateObject private var speechPlayback = SpeechPlaybackService()
    @State private var loadedExtrasKey: String?
    @State private var kanjiPresentationRequestID = UUID()
    @State private var kanjiDetailPresentationOffset: CGFloat = 0
    @State private var presentedDictionaryMatch: JishoWord?
    @State private var dictionaryMatchPresentationOffset: CGFloat = 0
    @State private var isDetailRowTapSuppressed = false
    @State private var detailRowTapSuppressionResetTask: Task<Void, Never>?
    @State private var horizontalDragOffset: CGFloat = 0
    @State private var isEdgeSwipeActive = false
    @State private var isScrollLocked = false
    @Environment(\.colorScheme) private var colorScheme

    private var featureGate: FeatureAccessGate {
        FeatureAccessGate(isSubscribed: isSubscribed)
    }

    enum ViewState {
        case loading
        case loaded
        case notFound
    }

    init(
        initialWord: String,
        initialReading: String,
        initialWordData: JishoWord? = nil,
        vocabularyContext: VocabularyDetailContext? = nil,
        isPresented: Binding<Bool>,
        onDisplayedWordChanged: @escaping (String, String) -> Void = { _, _ in }
    ) {
        self.initialWord = initialWord
        self.initialReading = initialReading
        self.initialWordData = initialWordData
        self.vocabularyContext = vocabularyContext
        _isPresented = isPresented
        self.onDisplayedWordChanged = onDisplayedWordChanged

        let trimmedWord = initialWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefetched = Self.prefetchedWordIfMatching(
            targetWord: trimmedWord,
            initialWordData: initialWordData
        )
        _currentSearchWord = State(initialValue: trimmedWord)
        _jishoWord = State(initialValue: prefetched)
        _viewState = State(initialValue: prefetched == nil ? .loading : .loaded)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                backgroundColor.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, proxy.safeAreaInsets.top)

                    Group {
                        switch viewState {
                        case .loading:
                            loadingView
                        case .loaded:
                            if let context = activeGeneratedPhraseContext {
                                generatedPhraseContent(context, dictionaryMatch: jishoWord)
                            } else if let word = jishoWord {
                                detailContent(word)
                            }
                        case .notFound:
                            if let context = activeGeneratedPhraseContext {
                                generatedPhraseContent(context, dictionaryMatch: nil)
                            } else {
                                notFoundView
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .compositingGroup()
            .contentShape(Rectangle())
            .offset(x: horizontalDragOffset)
            .overlay {
                if let presentedDictionaryMatch {
                    WordDetailView(
                        initialWord: presentedDictionaryMatch.word,
                        initialReading: presentedDictionaryMatch.reading,
                        initialWordData: presentedDictionaryMatch,
                        isPresented: Binding(
                            get: { self.presentedDictionaryMatch != nil },
                            set: { isPresented in
                                guard !isPresented else { return }
                                self.presentedDictionaryMatch = nil
                                self.dictionaryMatchPresentationOffset = 0
                            }
                        )
                    )
                    .offset(x: dictionaryMatchPresentationOffset)
                    .animation(
                        .spring(response: 0.32, dampingFraction: 0.88),
                        value: dictionaryMatchPresentationOffset
                    )
                    .zIndex(1)
                }

                if let selectedKanjiDetail {
                    KanjiCharacterDetailScreen(
                        initialDetail: selectedKanjiDetail,
                        isPresented: Binding(
                            get: { self.selectedKanjiDetail != nil },
                            set: { isPresented in
                                guard !isPresented else { return }
                                self.selectedKanjiDetail = nil
                                self.kanjiDetailPresentationOffset = 0
                            }
                        )
                    )
                    .offset(x: kanjiDetailPresentationOffset)
                    .animation(.spring(response: 0.32, dampingFraction: 0.88), value: kanjiDetailPresentationOffset)
                    .zIndex(1)
                }
            }
            .simultaneousGesture(edgeSwipeBackGesture(containerWidth: proxy.size.width))
            .simultaneousGesture(scrollLockGesture)
        }
        .fullScreenCover(isPresented: $showPaywall) {
            PaywallView()
        }
        .onAppear {
            syncDisplayedWord()
        }
        .onChange(of: initialWord) { _ in
            syncDisplayedWord()
        }
        .onChange(of: initialReading) { _ in
            syncDisplayedWord()
        }
        .onChange(of: isPresented) { presented in
            if !presented {
                speechPlayback.stop()
                horizontalDragOffset = 0
                examplesRequestID = UUID()
                isLoadingExampleSentences = false
                kanjiPresentationRequestID = UUID()
                selectedKanjiDetail = nil
                kanjiDetailPresentationOffset = 0
                presentedDictionaryMatch = nil
                dictionaryMatchPresentationOffset = 0
            }
        }
        .font(AppTypography.ui(size: 17, relativeTo: .body))
    }

    private var backgroundColor: Color {
        AppTheme.screenBackground(for: colorScheme)
    }

    private var activeGeneratedPhraseContext: VocabularyDetailContext? {
        guard let vocabularyContext,
              vocabularyContext.word == currentSearchWord.trimmingCharacters(in: .whitespacesAndNewlines),
              vocabularyContext.shouldUseGeneratedDetail(resolvedWord: jishoWord) else {
            return nil
        }

        return vocabularyContext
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

    private var sectionSeparatorColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.10)
            : Color.brandPrimary.opacity(0.14)
    }

    private var supportingNoteColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.76)
            : Color.brandPrimary.opacity(0.72)
    }

    private var furiganaTextColor: Color {
        colorScheme == .dark
            ? Color.brandHighlight.opacity(0.90)
            : Color.brandPrimary.opacity(0.68)
    }

    private var relatedWordTextColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.96)
            : Color.brandPrimary.opacity(0.92)
    }

    private var relatedWordBorderColor: Color {
        colorScheme == .dark
            ? Color.brandHighlight.opacity(0.32)
            : Color.brandPrimary.opacity(0.18)
    }

    private var detailCardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.94)
    }

    private var detailCardBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var relatedWordFill: AnyShapeStyle {
        if colorScheme == .dark {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.brandSecondary.opacity(0.34),
                        Color.brandPrimary.opacity(0.42),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        return AnyShapeStyle(
            LinearGradient(
                colors: [
                    Color.brandHighlight.opacity(0.42),
                    Color.brandSecondary.opacity(0.20),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private var conjugationLabelColor: Color {
        colorScheme == .dark
            ? Color.brandHighlight.opacity(0.94)
            : Color.brandPrimary.opacity(0.86)
    }

    private var conjugationAlternateColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.82)
            : Color.brandPrimary.opacity(0.70)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismissDetail()
            } label: {
                circularControlButton(icon: "chevron.left", iconSize: 16, size: 42)
            }
            .buttonStyle(.plain)

            Spacer()

            Text(currentSearchWord.isEmpty ? initialWord : currentSearchWord)
                .font(AppTypography.content(
                    for: currentSearchWord.isEmpty ? initialWord : currentSearchWord,
                    size: 20,
                    relativeTo: .title3,
                    weight: .semibold
                ))
                .lineLimit(1)

            Spacer()

            Color.clear
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(backgroundColor.opacity(0.96))
    }

    private func dismissDetail() {
        dismissDetail(to: UIScreen.main.bounds.width)
    }

    private func dismissDetail(to containerWidth: CGFloat) {
        withAnimation(.easeOut(duration: HorizontalNavigationGestureProfile.dismissDuration)) {
            horizontalDragOffset = containerWidth
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + HorizontalNavigationGestureProfile.dismissDuration) {
            isPresented = false
            horizontalDragOffset = 0
            isEdgeSwipeActive = false
        }
    }

    private func syncDisplayedWord() {
        let targetWord = initialWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetReading = initialReading.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !targetWord.isEmpty else { return }
        guard currentSearchWord != targetWord || jishoWord?.word != targetWord || jishoWord?.reading != targetReading else {
            if let word = jishoWord {
                let extrasKey = extrasKey(for: word)
                if loadedExtrasKey != extrasKey && !isLoadingExampleSentences {
                    fetchExtras(word)
                }
            }
            return
        }

        currentSearchWord = targetWord

        if let prefetchedWord = matchedInitialWordData(for: targetWord) {
            applyLoadedWord(prefetchedWord)
            if let context = activeGeneratedPhraseContext {
                loadGeneratedPhraseExtras(context)
            } else {
                fetchExtras(prefetchedWord)
            }
            return
        }

        onDisplayedWordChanged(targetWord, targetReading)
        fetchWord(targetWord)
    }

    private var scrollLockGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                updateDetailRowTapSuppression(for: value.translation)
                guard !isScrollLocked else { return }
                if HorizontalNavigationGestureProfile.direction(for: value.translation) != nil {
                    isScrollLocked = true
                }
            }
            .onEnded { _ in
                isScrollLocked = false
                scheduleDetailRowTapSuppressionReset()
            }
    }

    private func edgeSwipeBackGesture(containerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                handleEdgeSwipeChanged(value, containerWidth: containerWidth)
            }
            .onEnded { value in
                handleEdgeSwipeEnded(value, containerWidth: containerWidth)
            }
    }

    private func handleEdgeSwipeChanged(_ value: DragGesture.Value, containerWidth: CGFloat) {
        guard selectedKanjiDetail == nil, presentedDictionaryMatch == nil else { return }

        if !isEdgeSwipeActive {
            guard HorizontalNavigationGestureProfile.direction(for: value.translation) == .right else { return }

            isEdgeSwipeActive = true
        }

        guard isEdgeSwipeActive else { return }
        horizontalDragOffset = min(
            HorizontalNavigationGestureProfile.effectiveTravel(value.translation.width, direction: .right),
            containerWidth
        )
    }

    private func handleEdgeSwipeEnded(_ value: DragGesture.Value, containerWidth: CGFloat) {
        guard selectedKanjiDetail == nil, presentedDictionaryMatch == nil else { return }
        guard isEdgeSwipeActive else { return }
        isEdgeSwipeActive = false

        if HorizontalNavigationGestureProfile.shouldCommit(
            translationWidth: value.translation.width,
            predictedTranslationWidth: value.predictedEndTranslation.width,
            direction: .right,
            containerWidth: containerWidth
        ) {
            dismissDetail(to: containerWidth)
            return
        }

        withAnimation(HorizontalNavigationGestureProfile.settleAnimation) {
            horizontalDragOffset = 0
        }
    }

    private var isDetailRowSelectionBlocked: Bool {
        selectedKanjiDetail != nil ||
        presentedDictionaryMatch != nil ||
        isEdgeSwipeActive ||
        horizontalDragOffset > 0 ||
        isDetailRowTapSuppressed
    }

    private func presentDictionaryMatch(_ word: JishoWord) {
        guard !isDetailRowSelectionBlocked else { return }

        dictionaryMatchPresentationOffset = UIScreen.main.bounds.width
        presentedDictionaryMatch = word

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                dictionaryMatchPresentationOffset = 0
            }
        }
    }

    private func presentKanjiDetail(_ kanjiDetail: KanjiDetail) {
        guard !isDetailRowSelectionBlocked else { return }

        let requestID = UUID()
        kanjiPresentationRequestID = requestID

        // Show the summary immediately and slide in. The expanded data
        // (compounds + stroke-order SVG) is fetched below and merged in
        // when ready, so the user never sees a loading spinner.
        kanjiDetailPresentationOffset = UIScreen.main.bounds.width
        selectedKanjiDetail = kanjiDetail

        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                kanjiDetailPresentationOffset = 0
            }
        }

        Task.detached(priority: .userInitiated) {
            guard let loadedDetail = DictionaryDatabase.shared.kanjiDetail(for: kanjiDetail.kanji) else { return }

            await MainActor.run {
                guard kanjiPresentationRequestID == requestID else { return }
                selectedKanjiDetail = loadedDetail
            }
        }
    }

    private func updateDetailRowTapSuppression(for translation: CGSize) {
        let horizontalMovement = abs(translation.width)
        let verticalMovement = abs(translation.height)
        let totalMovement = hypot(horizontalMovement, verticalMovement)

        guard horizontalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionHorizontalMovement ||
            verticalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionVerticalMovement ||
            totalMovement >= HorizontalNavigationGestureProfile.resultTapSuppressionTotalMovement
        else {
            return
        }

        detailRowTapSuppressionResetTask?.cancel()
        isDetailRowTapSuppressed = true
    }

    private func scheduleDetailRowTapSuppressionReset() {
        detailRowTapSuppressionResetTask?.cancel()
        detailRowTapSuppressionResetTask = Task { @MainActor in
            try? await Task.sleep(for: HorizontalNavigationGestureProfile.resultTapSuppressionResetDelay)
            isDetailRowTapSuppressed = false
        }
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)
            (
                Text("Looking up ").font(AppTypography.ui(size: 16, weight: .medium))
                + Text(currentSearchWord).font(JapaneseFont.font(size: 16, weight: .medium))
                + Text("...").font(AppTypography.ui(size: 16, weight: .medium))
            )
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var notFoundView: some View {
        VStack(spacing: 12) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 40))
                .foregroundStyle(tertiaryIconColor)
            Text("Word not found")
                .font(AppTypography.ui(size: 18, weight: .semibold))
                .foregroundStyle(secondaryIconColor)
            Text(currentSearchWord)
                .font(JapaneseFont.font(
                    for: currentSearchWord,
                    size: 16,
                    weight: .medium,
                    fallback: AppTypography.ui(size: 16, weight: .medium)
                ))
                .foregroundStyle(secondaryIconColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Detail Content

    private func detailContent(_ word: JishoWord) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 14) {
                detailCard { headerSection(word) }
                detailBodyContent(word)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .padding(.top, 12)
        }
        .scrollDisabled(isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
    }

    @ViewBuilder
    private func detailBodyContent(_ word: JishoWord) -> some View {
        detailCard { definitionsSection(word) }

        if !kanjiDetails.isEmpty {
            detailCard { kanjiSection }
        }

        if !word.otherForms.isEmpty {
            detailCard { otherFormsSection(word) }
        }

        if let table = conjugationTable {
            detailCard { conjugationSection(table) }
        }

        if !word.relatedWords.isEmpty {
            detailCard { relatedWordsSection(word) }
        }

        if !exampleSentences.isEmpty {
            detailCard { examplesSection }
        }
    }

    private func generatedPhraseContent(
        _ context: VocabularyDetailContext,
        dictionaryMatch: JishoWord?
    ) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 14) {
                detailCard { generatedPhraseHeader(context) }
                detailCard { generatedPhraseMeaningSection(context) }

                if let dictionaryMatch {
                    detailCard { generatedPhraseDictionaryMatchSection(dictionaryMatch) }
                }

                if !kanjiDetails.isEmpty {
                    detailCard { kanjiSection }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .padding(.top, 12)
        }
        .scrollDisabled(isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
    }

    private func generatedPhraseHeader(_ context: VocabularyDetailContext) -> some View {
        let isSaved = favorites.isWordSaved(word: context.word, reading: context.reading)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.reading.isEmpty ? context.word : context.reading)
                        .font(AppTypography.content(
                            for: context.reading.isEmpty ? context.word : context.reading,
                            size: 34,
                            relativeTo: .largeTitle,
                            weight: .semibold
                        ))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !context.reading.isEmpty && context.reading != context.word {
                        Text("【\(context.word)】")
                            .font(AppTypography.content(for: context.word, size: 22, relativeTo: .title2, weight: .medium))
                            .foregroundStyle(Color.brandSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .layoutPriority(1)

                Spacer()

                Button {
                    speechPlayback.toggleJapaneseSpeech(for: context.word)
                } label: {
                    speechPlaybackButton(isActive: speechPlayback.isSpeaking && speechPlayback.activeText == context.word)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    speechPlayback.isSpeaking && speechPlayback.activeText == context.word
                        ? "Stop reading phrase"
                        : "Read phrase aloud"
                )

                Button {
                    guard featureGate.proFeatureDecision() == .allowed else {
                        showPaywall = true
                        return
                    }
                    favorites.toggleWord(word: context.word, reading: context.reading, meaning: context.meaning)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    favoriteButton(isSaved: isSaved)
                }
                .buttonStyle(.plain)
            }

            tagBadge("Phrase", color: .secondary)
        }
    }

    private func generatedPhraseMeaningSection(_ context: VocabularyDetailContext) -> some View {
        let meaning = context.meaning.isEmpty ? "No generated meaning available." : context.meaning

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Meaning")

            Text(meaning)
                .font(AppTypography.content(for: meaning, size: 19, relativeTo: .body, weight: .medium))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Generated from the key vocabulary card because the dictionary did not have an exact entry for the full phrase.")
                .font(AppTypography.ui(size: 14, relativeTo: .footnote, weight: .medium))
                .foregroundColor(supportingNoteColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func generatedPhraseDictionaryMatchSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Dictionary Match")

            Button {
                presentDictionaryMatch(word)
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(word.reading.isEmpty ? word.word : word.reading)
                            .font(AppTypography.content(
                                for: word.reading.isEmpty ? word.word : word.reading,
                                size: 18,
                                relativeTo: .title3,
                                weight: .semibold
                            ))
                            .foregroundStyle(.primary)

                        if !word.reading.isEmpty && word.reading != word.word {
                            Text("【\(word.word)】")
                                .font(AppTypography.content(for: word.word, size: 15, relativeTo: .body, weight: .medium))
                                .foregroundStyle(Color.brandSecondary)
                        }

                        if let definition = word.senses.first?.definitions.first, !definition.isEmpty {
                            Text(definition)
                                .font(AppTypography.content(for: definition, size: 14, relativeTo: .footnote, weight: .medium))
                                .foregroundStyle(secondaryIconColor)
                                .lineLimit(2)
                        }
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(secondaryIconColor)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(AppTheme.controlFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!isDetailRowSelectionBlocked)
        }
    }

    // MARK: - Header

    private func headerSection(_ word: JishoWord) -> some View {
        let fallback = favoriteFallback(for: word)
        let isSaved: Bool
        if let fallback {
            isSaved = favorites.isWordSaved(
                word: word.word,
                reading: word.reading,
                alternateWord: fallback.word,
                alternateReading: fallback.reading
            )
        } else {
            isSaved = favorites.isWordSaved(word: word.word, reading: word.reading)
        }

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                headerTitle(word)
                    .layoutPriority(1)

                Spacer()

                Button {
                    speechPlayback.toggleJapaneseSpeech(for: word.word)
                } label: {
                    speechPlaybackButton(isActive: speechPlayback.isSpeaking && speechPlayback.activeText == word.word)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    speechPlayback.isSpeaking && speechPlayback.activeText == word.word
                        ? "Stop reading word"
                        : "Read word aloud"
                )

                Button {
                    guard featureGate.proFeatureDecision() == .allowed else {
                        showPaywall = true
                        return
                    }
                    let meaning = word.senses.first?.definitions.first ?? ""
                    if let fallback {
                        favorites.toggleWord(
                            word: word.word,
                            reading: word.reading,
                            meaning: meaning,
                            alternateWord: fallback.word,
                            alternateReading: fallback.reading
                        )
                    } else {
                        favorites.toggleWord(word: word.word, reading: word.reading, meaning: meaning)
                    }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    favoriteButton(isSaved: isSaved)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                if let jlpt = word.jlptLevel {
                    tagBadge(jlpt, color: .vermillion)
                }

                if let pos = word.senses.first?.partsOfSpeech.first {
                    tagBadge(pos, color: .secondary)
                }

                if word.isCommon {
                    tagBadge("Common", color: .jade)
                }
            }
        }
    }

    private func favoriteFallback(for word: JishoWord) -> (word: String, reading: String)? {
        let trimmedInitialWord = initialWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInitialReading = initialReading.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCurrentSearchWord = currentSearchWord.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedInitialWord.isEmpty else { return nil }
        guard trimmedCurrentSearchWord == trimmedInitialWord else { return nil }
        guard trimmedInitialWord != word.word || trimmedInitialReading != word.reading else { return nil }
        guard trimmedInitialReading.isEmpty || trimmedInitialReading == word.reading else { return nil }

        return (trimmedInitialWord, trimmedInitialReading)
    }

    @ViewBuilder
    private func headerTitle(_ word: JishoWord) -> some View {
        let displayWord = headerDisplayWord(for: word)
        let primaryText = Text(word.reading.isEmpty ? displayWord : word.reading)
            .font(AppTypography.content(
                for: word.reading.isEmpty ? displayWord : word.reading,
                size: 34,
                relativeTo: .largeTitle,
                weight: .semibold
            ))
            .foregroundStyle(.primary)
        let bracketedWord = Text("【\(displayWord)】")
            .font(AppTypography.content(for: displayWord, size: 22, relativeTo: .title2, weight: .medium))
            .foregroundStyle(Color.brandSecondary)

        if !word.reading.isEmpty && word.reading != displayWord {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    primaryText
                    bracketedWord
                }
                .fixedSize(horizontal: true, vertical: false)

                VStack(alignment: .leading, spacing: 4) {
                    primaryText
                    bracketedWord
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            primaryText
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headerDisplayWord(for word: JishoWord) -> String {
        let tappedWord = initialWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tappedWord.isEmpty else { return word.word }
        guard currentSearchWord.trimmingCharacters(in: .whitespacesAndNewlines) == tappedWord else { return word.word }
        guard tappedWord == word.word || word.otherForms.contains(where: { $0.word == tappedWord }) else { return word.word }
        return tappedWord
    }

    private func tagBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(AppTypography.ui(size: 12, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }

    @ViewBuilder
    private func circularControlButton(
        icon: String,
        iconSize: CGFloat,
        size: CGFloat,
        foregroundColor: Color? = nil
    ) -> some View {
        let shape = Circle()
        let resolvedForegroundColor = foregroundColor ?? primaryIconColor

        Image(systemName: icon)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(resolvedForegroundColor)
            .frame(width: size, height: size)
            .iconSurface(colorScheme: colorScheme, shape: shape, tint: AppTheme.iconGlassTint(for: colorScheme), interactive: false)
            .overlay {
                shape.strokeBorder(chromeStroke, lineWidth: 0.75)
            }
            .shadow(color: surfaceShadow, radius: 8, y: 4)
            .minimumTapTarget()
    }

    private func favoriteButton(isSaved: Bool) -> some View {
        let shape = Circle()

        return Image(systemName: isSaved ? "heart.fill" : "heart")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isSaved ? Color.white.opacity(0.98) : secondaryIconColor)
            .frame(width: 38, height: 38)
            .background {
                if isSaved {
                    shape
                        .fill(AppTheme.selectedFill(for: colorScheme))
                } else {
                    EmptyView()
                }
            }
            .iconSurface(
                colorScheme: colorScheme,
                shape: shape,
                tint: isSaved ? Color.brandSecondary.opacity(colorScheme == .dark ? 0.24 : 0.18) : AppTheme.iconGlassTint(for: colorScheme),
                interactive: false
            )
            .overlay {
                shape.strokeBorder(
                    isSaved ? Color.brandHighlight.opacity(colorScheme == .dark ? 0.48 : 0.22) : chromeStroke,
                    lineWidth: isSaved ? 1.0 : 0.75
                )
            }
            .shadow(color: surfaceShadow, radius: 8, y: 4)
            .minimumTapTarget()
    }

    private func speechPlaybackButton(isActive: Bool) -> some View {
        let shape = Circle()

        return Image(systemName: isActive ? "speaker.wave.2.fill" : "speaker.wave.2")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(isActive ? Color.white.opacity(0.98) : secondaryIconColor)
            .frame(width: 38, height: 38)
            .background {
                if isActive {
                    shape
                        .fill(AppTheme.selectedFill(for: colorScheme))
                } else {
                    EmptyView()
                }
            }
            .iconSurface(
                colorScheme: colorScheme,
                shape: shape,
                tint: isActive ? Color.brandSecondary.opacity(colorScheme == .dark ? 0.24 : 0.18) : AppTheme.iconGlassTint(for: colorScheme),
                interactive: false
            )
            .overlay {
                shape.strokeBorder(
                    isActive ? Color.brandHighlight.opacity(colorScheme == .dark ? 0.48 : 0.22) : chromeStroke,
                    lineWidth: isActive ? 1.0 : 0.75
                )
            }
            .shadow(color: surfaceShadow, radius: 8, y: 4)
            .minimumTapTarget()
    }

    // MARK: - Definitions

    private func definitionsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Definitions")

            ForEach(Array(word.senses.enumerated()), id: \.offset) { index, sense in
                VStack(alignment: .leading, spacing: 6) {
                    if !sense.partsOfSpeech.isEmpty {
                        let partsOfSpeech = sense.partsOfSpeech.joined(separator: ", ")
                        Text(partsOfSpeech)
                            .font(AppTypography.content(for: partsOfSpeech, size: 13, relativeTo: .footnote, weight: .semibold))
                            .foregroundColor(Color.brandSecondary.opacity(0.90))
                    }

                    let definition = sense.definitions.joined(separator: "; ")
                    let text = "\(circledNumber(index + 1))  \(definition)"
                    Text(text)
                        .font(AppTypography.content(for: text, size: 18, relativeTo: .body, weight: .medium))
                        .foregroundColor(.primary)

                    if !sense.info.isEmpty {
                        let info = sense.info.joined(separator: ". ")
                        Text(info)
                            .font(AppTypography.content(for: info, size: 15, relativeTo: .callout, weight: .medium))
                            .foregroundColor(supportingNoteColor)
                            .italic()
                    }
                }
            }
        }
    }

    private func circledNumber(_ n: Int) -> String {
        let circled = ["①","②","③","④","⑤","⑥","⑦","⑧","⑨","⑩"]
        return n <= circled.count ? circled[n - 1] : "\(n)."
    }

    // MARK: - Other Forms

    private func otherFormsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Other Forms")

            FlowLayout(spacing: 8) {
                ForEach(Array(word.otherForms.enumerated()), id: \.offset) { _, form in
                    HStack(spacing: 6) {
                        Text(form.reading.isEmpty ? form.word : form.reading)
                            .font(JapaneseFont.font(size: 16, weight: .medium))
                            .foregroundColor(.primary)
                        if !form.reading.isEmpty && form.reading != form.word {
                            Text("【\(form.word)】")
                                .font(JapaneseFont.font(size: 15, weight: .medium))
                                .foregroundColor(Color.brandSecondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(AppTheme.controlFill(for: colorScheme), in: Capsule())
                }
            }
        }
    }

    // MARK: - Related Words

    private func relatedWordsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Related Words")

            FlowLayout(spacing: 8) {
                ForEach(word.relatedWords, id: \.self) { related in
                    Button {
                        guard !isDetailRowSelectionBlocked else { return }
                        currentSearchWord = related
                        fetchWord(related)
                    } label: {
                        Text(related)
                            .font(JapaneseFont.font(
                                for: related,
                                size: 15,
                                weight: .medium,
                                fallback: AppTypography.ui(size: 15, weight: .medium)
                            ))
                            .foregroundColor(relatedWordTextColor)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(relatedWordFill, in: Capsule())
                            .overlay {
                                Capsule()
                                    .strokeBorder(relatedWordBorderColor, lineWidth: 0.9)
                            }
                            .shadow(color: surfaceShadow.opacity(colorScheme == .dark ? 0.55 : 0.25), radius: 6, y: 3)
                            .minimumTapTarget()
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isDetailRowSelectionBlocked)
                }
            }
        }
    }

    // MARK: - Kanji Breakdown

    private var kanjiSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Kanji")

            ForEach(Array(kanjiDetails.enumerated()), id: \.element.kanji) { index, kanji in
                if index > 0 {
                    sectionSeparator
                }
                Button {
                    presentKanjiDetail(kanji)
                } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Text(kanji.kanji)
                            .font(JapaneseFont.font(size: 44, weight: .medium))
                            .frame(width: 56)

                        VStack(alignment: .leading, spacing: 6) {
                            if kanji.meanings.isEmpty {
                                Text("…")
                                    .font(AppTypography.ui(size: 17, weight: .medium))
                                    .foregroundColor(.secondary.opacity(0.55))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                let meanings = kanji.meanings.joined(separator: ", ")
                                Text(meanings)
                                    .font(AppTypography.content(for: meanings, size: 17, weight: .medium))
                                    .foregroundColor(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            if !kanji.kunReadings.isEmpty {
                                (
                                    Text("Kun: ").font(AppTypography.ui(size: 15, weight: .medium))
                                    + Text(kanji.kunReadings.joined(separator: ", "))
                                        .font(JapaneseFont.font(size: 15, weight: .medium))
                                )
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            if !kanji.onReadings.isEmpty {
                                (
                                    Text("On: ").font(AppTypography.ui(size: 15, weight: .medium))
                                    + Text(kanji.onReadings.joined(separator: ", "))
                                        .font(JapaneseFont.font(size: 15, weight: .medium))
                                )
                                    .foregroundColor(.secondary.opacity(0.7))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            Text("Open kanji details")
                                .font(AppTypography.ui(size: 13, weight: .semibold))
                                .foregroundStyle(Color.brandSecondary)
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(secondaryIconColor)
                            .padding(.top, 8)
                    }
                    .contentShape(Rectangle())
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(!isDetailRowSelectionBlocked)
                .accessibilityLabel("Open details for \(kanji.kanji)")
            }
        }
    }

    // MARK: - Conjugation

    private func conjugationSection(_ table: ConjugationTable) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(table.sections.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 0) {
                    sectionHeader(section.title)

                    ForEach(Array(section.forms.enumerated()), id: \.offset) { _, form in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(form.label)
                                .font(AppTypography.ui(size: 15, weight: .semibold))
                                .foregroundColor(conjugationLabelColor)
                                .frame(width: 142, alignment: .trailing)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(form.value)
                                    .font(JapaneseFont.font(size: 17, weight: .medium))
                                    .foregroundColor(.primary)

                                if let alt = form.alternateValue {
                                    Text("(\(alt))")
                                        .font(JapaneseFont.font(
                                            for: alt,
                                            size: 15,
                                            weight: .medium,
                                            fallback: AppTypography.ui(size: 15, weight: .medium)
                                        ))
                                        .foregroundColor(conjugationAlternateColor)
                                }
                            }

                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    // MARK: - Example Sentences

    private var examplesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Examples")

            ForEach(Array(exampleSentences.enumerated()), id: \.offset) { index, sentence in
                if index > 0 {
                    sectionSeparator
                }
                VStack(alignment: .leading, spacing: 6) {
                    furiganaSentenceView(sentence)
                    Text(sentence.english)
                        .font(AppTypography.ui(size: 16, weight: .medium))
                        .foregroundColor(secondaryIconColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private func furiganaSentenceView(_ sentence: ExampleSentence) -> some View {
        FuriganaSentenceText(
            text: sentence.japanese,
            tokens: sentence.furiganaTokens,
            readingColor: furiganaTextColor
        )
    }

    // MARK: - Section Header

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(AppTypography.ui(size: 11, relativeTo: .caption, weight: .semibold))
            .tracking(1.5)
            .foregroundStyle(secondaryIconColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 2)
    }

    private func detailCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(detailCardFill, in: shape)
            .overlay {
                shape.strokeBorder(detailCardBorder, lineWidth: 0.8)
            }
    }

    private func loadingSection(title: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title)
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("Loading \(title.lowercased())...")
                    .font(AppTypography.ui(size: 15, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var sectionSeparator: some View {
        Rectangle()
            .fill(sectionSeparatorColor)
            .frame(height: 1)
    }

    // MARK: - Fetch

    private func matchedInitialWordData(for targetWord: String) -> JishoWord? {
        _ = targetWord
        return initialWordData
    }

    private static func prefetchedWordIfMatching(targetWord: String, initialWordData: JishoWord?) -> JishoWord? {
        _ = targetWord
        return initialWordData
    }

    private func extrasKey(for word: JishoWord) -> String {
        "\(word.word)|\(word.reading)"
    }

    private func applyLoadedWord(_ word: JishoWord) {
        jishoWord = word
        viewState = .loaded
        onDisplayedWordChanged(word.word, word.reading)
    }

    private func fetchWord(_ searchWord: String) {
        speechPlayback.stop()
        viewState = .loading
        jishoWord = nil
        kanjiDetails = []
        conjugationTable = nil
        exampleSentences = []
        isLoadingExampleSentences = false
        examplesRequestID = UUID()
        loadedExtrasKey = nil

        Task.detached(priority: .userInitiated) {
            let word = DictionaryDatabase.shared.resolve(searchWord)

            await MainActor.run {
                guard currentSearchWord == searchWord else { return }
                if let word {
                    applyLoadedWord(word)
                    if let context = activeGeneratedPhraseContext {
                        loadGeneratedPhraseExtras(context)
                    } else {
                        fetchExtras(word)
                    }
                } else {
                    if let context = activeGeneratedPhraseContext {
                        loadGeneratedPhraseExtras(context)
                    }
                    viewState = .notFound
                }
            }
        }
    }

    private func loadGeneratedPhraseExtras(_ context: VocabularyDetailContext) {
        speechPlayback.stop()
        conjugationTable = nil
        exampleSentences = []
        isLoadingExampleSentences = false
        examplesRequestID = UUID()
        loadedExtrasKey = "phrase|\(context.word)|\(context.reading)"
        kanjiDetails = DictionaryDatabase.shared.kanjiDetails(for: context.word)
    }

    private func fetchExtras(_ word: JishoWord) {
        let allPOS = word.senses.flatMap { $0.partsOfSpeech }
        let displayWord = headerDisplayWord(for: word)
        conjugationTable = ConjugationEngine.conjugate(word: displayWord, reading: word.reading, partsOfSpeech: allPOS)
        kanjiDetails = DictionaryDatabase.shared.kanjiDetails(for: displayWord)

        if let cachedSentences = DictionaryDatabase.shared.cachedExampleSentences(for: word, preferredForm: displayWord) {
            exampleSentences = cachedSentences
            isLoadingExampleSentences = false
            loadedExtrasKey = extrasKey(for: word)
            return
        }

        exampleSentences = []
        isLoadingExampleSentences = true

        let requestID = UUID()
        examplesRequestID = requestID

        Task.detached(priority: .userInitiated) {
            let sentences = DictionaryDatabase.shared.exampleSentences(for: word, preferredForm: displayWord)

            await MainActor.run {
                guard examplesRequestID == requestID else { return }
                exampleSentences = sentences
                isLoadingExampleSentences = false
                loadedExtrasKey = extrasKey(for: word)
            }
        }
    }
}

struct KanjiCharacterDetailScreen: View {
    let initialDetail: KanjiDetail
    @Binding var isPresented: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: KanjiDetail?
    @State private var horizontalDragOffset: CGFloat = 0
    @State private var isEdgeSwipeActive = false
    @State private var isScrollLocked = false

    init(initialDetail: KanjiDetail, isPresented: Binding<Bool>) {
        self.initialDetail = initialDetail
        _isPresented = isPresented
        _detail = State(initialValue: initialDetail.isExpanded ? initialDetail : nil)
    }

    private var displayedDetail: KanjiDetail {
        detail ?? initialDetail
    }

    private var backgroundColor: Color {
        AppTheme.screenBackground(for: colorScheme)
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

    private var sectionSeparatorColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.10)
            : Color.brandPrimary.opacity(0.14)
    }

    private var kanjiWritingPanelFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.06)
            : Color.brandSecondary.opacity(0.12)
    }

    private var kanjiWritingGuideColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.12)
            : Color.brandPrimary.opacity(0.14)
    }

    private var kanjiWritingBorderColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.16)
            : Color.brandPrimary.opacity(0.16)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                backgroundColor.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, proxy.safeAreaInsets.top)

                    detailContent(displayedDetail)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
            .compositingGroup()
            .contentShape(Rectangle())
            .offset(x: horizontalDragOffset)
            .simultaneousGesture(edgeSwipeBackGesture(containerWidth: proxy.size.width))
            .simultaneousGesture(scrollLockGesture)
        }
        .task(id: initialDetail.id) {
            await loadKanjiDetail()
        }
        .font(AppTypography.ui(size: 17, relativeTo: .body))
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismissDetail()
            } label: {
                circularControlButton(icon: "chevron.left", iconSize: 16, size: 42)
            }
            .buttonStyle(.plain)

            Spacer()

            Text(displayedDetail.kanji)
                .font(JapaneseFont.font(size: 20, weight: .semibold))
                .lineLimit(1)

            Spacer()

            Color.clear
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(backgroundColor.opacity(0.96))
    }

    private func detailContent(_ detail: KanjiDetail) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 24) {
                writingSection(detail)
                sectionSeparator
                meaningsSection(detail)
                sectionSeparator
                readingsSection(detail)
                sectionSeparator
                infoSection(detail)

                if !detail.compounds.isEmpty {
                    sectionSeparator
                    compoundsSection(detail)
                }

            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .padding(.top, 12)
        }
        .scrollDisabled(isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
    }

    private func dismissDetail() {
        dismissDetail(to: UIScreen.main.bounds.width)
    }

    private func dismissDetail(to containerWidth: CGFloat) {
        withAnimation(.easeOut(duration: HorizontalNavigationGestureProfile.dismissDuration)) {
            horizontalDragOffset = containerWidth
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + HorizontalNavigationGestureProfile.dismissDuration) {
            isPresented = false
            horizontalDragOffset = 0
            isEdgeSwipeActive = false
        }
    }

    private var scrollLockGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                guard !isScrollLocked else { return }
                if HorizontalNavigationGestureProfile.direction(for: value.translation) != nil {
                    isScrollLocked = true
                }
            }
            .onEnded { _ in
                isScrollLocked = false
            }
    }

    private func edgeSwipeBackGesture(containerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                handleEdgeSwipeChanged(value, containerWidth: containerWidth)
            }
            .onEnded { value in
                handleEdgeSwipeEnded(value, containerWidth: containerWidth)
            }
    }

    private func handleEdgeSwipeChanged(_ value: DragGesture.Value, containerWidth: CGFloat) {
        if !isEdgeSwipeActive {
            guard HorizontalNavigationGestureProfile.direction(for: value.translation) == .right else { return }
            isEdgeSwipeActive = true
        }

        guard isEdgeSwipeActive else { return }
        horizontalDragOffset = min(
            HorizontalNavigationGestureProfile.effectiveTravel(value.translation.width, direction: .right),
            containerWidth
        )
    }

    private func handleEdgeSwipeEnded(_ value: DragGesture.Value, containerWidth: CGFloat) {
        guard isEdgeSwipeActive else { return }
        isEdgeSwipeActive = false

        if HorizontalNavigationGestureProfile.shouldCommit(
            translationWidth: value.translation.width,
            predictedTranslationWidth: value.predictedEndTranslation.width,
            direction: .right,
            containerWidth: containerWidth
        ) {
            dismissDetail(to: containerWidth)
            return
        }

        withAnimation(HorizontalNavigationGestureProfile.settleAnimation) {
            horizontalDragOffset = 0
        }
    }

    private func writingSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Writing")

            if let kanjiVGSVG = detail.kanjiVGSVG {
                KanjiVGBoardView(
                    svg: kanjiVGSVG,
                    strokeCount: max(detail.strokeCount ?? 1, 1),
                    colorScheme: colorScheme
                )
                .frame(height: kanjiVGBoardHeight(for: detail))
                .background(kanjiWritingPanelFill)
                .clipShape(.rect(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(kanjiWritingBorderColor, lineWidth: 1)
                }
            } else {
                fallbackWritingBoard(detail)
            }

            if detail.kanjiVGSVG == nil {
                Text("KanjiVG diagram missing for this character. Fallback use local stroke count preview.")
                    .font(AppTypography.ui(size: 13, weight: .medium))
                    .foregroundStyle(secondaryIconColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func kanjiVGBoardHeight(for detail: KanjiDetail) -> CGFloat {
        let columns = 4
        let rows = CGFloat((max(detail.strokeCount ?? 1, 1) - 1) / columns + 1)
        return 188 + (rows * 84)
    }

    private func fallbackWritingBoard(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(kanjiWritingPanelFill)
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(kanjiWritingBorderColor, lineWidth: 1)

                    VStack(spacing: 0) {
                        Text(detail.kanji)
                            .font(JapaneseFont.font(size: 86, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("Kanji")
                            .font(AppTypography.ui(size: 13, weight: .semibold))
                            .foregroundStyle(secondaryIconColor)
                    }
                }
                .frame(width: 132, height: 132)

                VStack(alignment: .leading, spacing: 10) {
                    let meanings = detail.meanings.prefix(3).joined(separator: ", ")
                    Text(meanings)
                        .font(AppTypography.content(for: meanings, size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let strokes = detail.strokeCount {
                        infoBadge("\(strokes) strokes")
                    }

                    if let radical = detail.radicalDisplay {
                        infoBadge(radical)
                    }

                    if let jlptLevel = detail.jlptLevel {
                        infoBadge(jlptLevel)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(1...max(detail.strokeCount ?? 1, 1), id: \.self) { step in
                        writingStepCell(
                            kanji: detail.kanji,
                            step: step,
                            totalSteps: max(detail.strokeCount ?? 1, 1)
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func meaningsSection(_ detail: KanjiDetail) -> some View {
        let meanings = detail.meanings.joined(separator: ", ")

        return VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Meaning")

            Text(meanings)
                .font(AppTypography.content(for: meanings, size: 18, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func readingsSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Readings")

            VStack(alignment: .leading, spacing: 10) {
                readingRow(title: "On", values: detail.onReadings)
                readingRow(title: "Kun", values: detail.kunReadings)

                if !detail.nanoriReadings.isEmpty {
                    readingRow(title: "Nanori", values: detail.nanoriReadings)
                }
            }
        }
    }

    private func infoSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Info")

            FlowLayout(spacing: 10) {
                if let strokes = detail.strokeCount {
                    metricBadge(title: "Strokes", value: "\(strokes)")
                }

                if let grade = detail.grade {
                    metricBadge(title: "Grade", value: "\(grade)")
                }

                if let jlptLevel = detail.jlptLevel {
                    metricBadge(title: "JLPT", value: jlptLevel)
                }

                if let frequency = detail.frequency {
                    metricBadge(title: "Frequency", value: "\(frequency)")
                }

                if let radical = detail.radicalDisplay {
                    metricBadge(title: "Radical", value: radical)
                }
            }
        }
    }

    private func compoundsSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Compounds")

            ForEach(Array(detail.compounds.enumerated()), id: \.element.id) { index, compound in
                if index > 0 {
                    sectionSeparator
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(compound.word)
                            .font(JapaneseFont.font(size: 20, weight: .semibold))
                            .foregroundStyle(.primary)

                        if !compound.reading.isEmpty {
                            Text(compound.reading)
                                .font(JapaneseFont.font(size: 15, weight: .medium))
                                .foregroundStyle(secondaryIconColor)
                        }
                    }

                    if !compound.meanings.isEmpty {
                        let meanings = compound.meanings.joined(separator: ", ")
                        Text(meanings)
                            .font(AppTypography.content(for: meanings, size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func readingRow(title: String, values: [String]) -> some View {
        let displayValue = values.isEmpty ? "None listed" : values.joined(separator: ", ")

        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AppTypography.ui(size: 13, weight: .semibold))
                .foregroundStyle(Color.brandSecondary)

            Text(displayValue)
                .font(JapaneseFont.font(
                    for: displayValue,
                    size: 17,
                    weight: .medium,
                    fallback: AppTypography.ui(size: 17, weight: .medium)
                ))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoBadge(_ title: String) -> some View {
        Text(title)
            .font(AppTypography.content(for: title, size: 13, weight: .semibold))
            .foregroundStyle(Color.brandSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.brandSecondary.opacity(0.12), in: Capsule())
    }

    private func metricBadge(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AppTypography.ui(size: 12, weight: .semibold))
                .foregroundStyle(Color.brandSecondary)

            Text(value)
                .font(AppTypography.content(for: value, size: 15, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppTheme.subtleAccentFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(chromeStroke, lineWidth: 0.9)
        }
    }

    private func writingStepCell(
        kanji: String,
        step: Int,
        totalSteps: Int
    ) -> some View {
        let opacity = Double(step) / Double(max(totalSteps, 1))

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(kanjiWritingPanelFill)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(kanjiWritingBorderColor, lineWidth: 0.9)

            gridLines
                .padding(6)

            Text(kanji)
                .font(JapaneseFont.font(size: 32, weight: .medium))
                .foregroundStyle(.primary.opacity(max(opacity, 0.18)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text("\(step)")
                .font(AppTypography.ui(size: 11, weight: .semibold))
                .foregroundStyle(Color.brandSecondary)
                .padding(7)
        }
        .frame(width: 58, height: 58)
    }

    private var gridLines: some View {
        GeometryReader { proxy in
            Path { path in
                let midX = proxy.size.width / 2
                let midY = proxy.size.height / 2

                path.move(to: CGPoint(x: midX, y: 0))
                path.addLine(to: CGPoint(x: midX, y: proxy.size.height))

                path.move(to: CGPoint(x: 0, y: midY))
                path.addLine(to: CGPoint(x: proxy.size.width, y: midY))
            }
            .stroke(style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
            .foregroundStyle(kanjiWritingGuideColor)
        }
        .allowsHitTesting(false)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(AppTypography.ui(size: 16, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 9)
            .padding(.horizontal, 10)
            .background(AppTheme.subtleAccentFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var sectionSeparator: some View {
        Rectangle()
            .fill(sectionSeparatorColor)
            .frame(height: 1)
    }

    @ViewBuilder
    private func circularControlButton(
        icon: String,
        iconSize: CGFloat,
        size: CGFloat
    ) -> some View {
        let shape = Circle()

        Image(systemName: icon)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(primaryIconColor)
            .frame(width: size, height: size)
            .iconSurface(colorScheme: colorScheme, shape: shape, tint: AppTheme.iconGlassTint(for: colorScheme), interactive: false)
            .overlay {
                shape.strokeBorder(chromeStroke, lineWidth: 0.75)
            }
            .shadow(color: surfaceShadow, radius: 8, y: 4)
            .minimumTapTarget()
    }

    @MainActor
    private func loadKanjiDetail() async {
        if initialDetail.isExpanded {
            detail = initialDetail
            return
        }

        let baseDetail = initialDetail

        let loadedDetail = await Task.detached(priority: .userInitiated) {
            DictionaryDatabase.shared.kanjiDetail(for: baseDetail.kanji)
        }.value

        detail = loadedDetail ?? baseDetail
    }
}

private struct KanjiVGBoardView: UIViewRepresentable {
    let svg: String
    let strokeCount: Int
    let colorScheme: ColorScheme

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let html = KanjiVGHTMLBuilder.html(
            svg: svg,
            fallbackStrokeCount: strokeCount,
            isDarkMode: colorScheme == .dark
        )

        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator {
        var lastHTML: String?
    }
}

private enum KanjiVGHTMLBuilder {
    static func html(svg: String, fallbackStrokeCount: Int, isDarkMode: Bool) -> String {
        guard let document = KanjiVGDocument(svg: svg) else {
            return """
            <html><body style="margin:0;background:transparent;"></body></html>
            """
        }

        let resolvedStrokeCount = max(document.strokeCount, max(fallbackStrokeCount, 1))
        let heroSVG = document.svg(showingStrokes: nil)
        let stepSVGs = (1...resolvedStrokeCount).map { step in
            """
            <div class="step">
              <div class="step-label">\(step)</div>
              <div class="step-canvas">\(document.svg(showingStrokes: step))</div>
            </div>
            """
        }.joined()

        let strokeColor = isDarkMode ? "#F4F1EA" : "#0C1520"
        let panelFill = isDarkMode ? "rgba(255,255,255,0.06)" : "rgba(122,170,206,0.12)"
        let guideColor = isDarkMode ? "rgba(255,255,255,0.12)" : "rgba(53,88,114,0.14)"
        let borderColor = isDarkMode ? "rgba(255,255,255,0.16)" : "rgba(53,88,114,0.16)"

        return """
        <!doctype html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
          <style>
            :root {
              --stroke: \(strokeColor);
              --panel: \(panelFill);
              --guide: \(guideColor);
              --border: \(borderColor);
            }
            html, body {
              margin: 0;
              padding: 0;
              background: transparent;
            }
            body {
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
              color: var(--stroke);
            }
            .board {
              box-sizing: border-box;
              width: 100%;
              height: 100%;
              padding: 18px;
              background: var(--panel);
              display: flex;
              flex-direction: column;
              gap: 16px;
            }
            .hero-wrap {
              display: flex;
              justify-content: center;
            }
            .hero {
              width: 148px;
              height: 148px;
              display: flex;
              align-items: center;
              justify-content: center;
              border-radius: 22px;
              border: 1px solid var(--border);
              background:
                linear-gradient(var(--guide), var(--guide)) center / 1px calc(100% - 18px) no-repeat,
                linear-gradient(90deg, var(--guide), var(--guide)) center / calc(100% - 18px) 1px no-repeat,
                var(--panel);
              padding: 12px;
              box-sizing: border-box;
              overflow: hidden;
            }
            .steps {
              display: grid;
              grid-template-columns: repeat(4, minmax(0, 1fr));
              gap: 12px;
              align-content: start;
            }
            .step {
              position: relative;
              min-height: 72px;
              aspect-ratio: 1;
              border-radius: 14px;
              border: 1px solid var(--border);
              background:
                linear-gradient(var(--guide), var(--guide)) center / 1px calc(100% - 12px) no-repeat,
                linear-gradient(90deg, var(--guide), var(--guide)) center / calc(100% - 12px) 1px no-repeat,
                var(--panel);
              box-sizing: border-box;
              overflow: hidden;
            }
            .step-label {
              position: absolute;
              top: 5px;
              left: 7px;
              z-index: 1;
              font-size: 11px;
              font-weight: 700;
              line-height: 1;
              opacity: 0.8;
            }
            .step-canvas {
              position: absolute;
              inset: 5px 6px 6px;
              display: flex;
              align-items: center;
              justify-content: center;
              overflow: hidden;
              transform: translateY(-1px);
            }
            .hero svg,
            .step-canvas svg {
              width: 100%;
              height: 100%;
              display: block;
              overflow: hidden;
            }
            path {
              fill: none !important;
              stroke: var(--stroke) !important;
              stroke-width: 4 !important;
              stroke-linecap: round !important;
              stroke-linejoin: round !important;
            }
            text {
              display: none !important;
            }
          </style>
        </head>
        <body>
          <div class="board">
            <div class="hero-wrap">
              <div class="hero">\(heroSVG)</div>
            </div>
            <div class="steps">\(stepSVGs)</div>
          </div>
        </body>
        </html>
        """
    }
}

private struct KanjiVGDocument {
    private static let strokePathRegex = try! NSRegularExpression(
        pattern: #"<path\b[^>]*?>"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let strokeNumbersGroupRegex = try! NSRegularExpression(
        pattern: #"<g\b[^>]*id="kvg:StrokeNumbers_[^"]*"[^>]*>.*?</g>"#,
        options: [.dotMatchesLineSeparators]
    )

    let svg: String
    let strokeCount: Int

    init?(svg: String) {
        guard let startRange = svg.range(of: "<svg"),
              let endRange = svg.range(of: "</svg>", options: .backwards) else {
            return nil
        }

        let trimmed = String(svg[startRange.lowerBound..<endRange.upperBound])
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let pathMatches = Self.strokePathRegex.matches(in: trimmed, options: [], range: nsRange)

        guard !pathMatches.isEmpty else { return nil }
        self.svg = trimmed
        self.strokeCount = pathMatches.count
    }

    func svg(showingStrokes limit: Int?) -> String {
        var output = Self.strokeNumbersGroupRegex.stringByReplacingMatches(
            in: svg,
            options: [],
            range: NSRange(svg.startIndex..<svg.endIndex, in: svg),
            withTemplate: ""
        )

        guard let limit else { return output }
        let nsRange = NSRange(output.startIndex..<output.endIndex, in: output)
        let pathMatches = Self.strokePathRegex.matches(in: output, options: [], range: nsRange)

        guard limit < pathMatches.count else { return output }

        for match in pathMatches.dropFirst(limit).reversed() {
            guard let range = Range(match.range, in: output) else { continue }
            output.removeSubrange(range)
        }

        return output
    }
}
