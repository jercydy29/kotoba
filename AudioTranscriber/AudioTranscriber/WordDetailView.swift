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
    @State private var pageSlideDistance: CGFloat = 0
    @Environment(\.kotobaTopEdgeInset) private var topEdgeInset
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                        .padding(.top, proxy.safeAreaInsets.top + topEdgeInset)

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
                    .animation(KotobaMotion.move(reduceMotion), value: dictionaryMatchPresentationOffset)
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
                    .animation(KotobaMotion.move(reduceMotion), value: kanjiDetailPresentationOffset)
                    .zIndex(1)
                }
            }
            .simultaneousGesture(edgeSwipeBackGesture(containerWidth: proxy.size.width))
            .simultaneousGesture(scrollLockGesture)
        }
        .onPageSlideDistanceChange { pageSlideDistance = $0 }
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
        .kotobaFont(.body)
    }

    private var backgroundColor: Color {
        KotobaTheme.canvas
    }

    private var activeGeneratedPhraseContext: VocabularyDetailContext? {
        guard let vocabularyContext,
              vocabularyContext.word == currentSearchWord.trimmingCharacters(in: .whitespacesAndNewlines),
              vocabularyContext.shouldUseGeneratedDetail(resolvedWord: jishoWord) else {
            return nil
        }

        return vocabularyContext
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            KotobaBackButton(action: dismissDetail)
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 4)
        .background(backgroundColor)
    }

    private func dismissDetail() {
        dismissDetail(to: pageSlideDistance)
    }

    private func dismissDetail(to containerWidth: CGFloat) {
        guard !reduceMotion else {
            isPresented = false
            horizontalDragOffset = 0
            isEdgeSwipeActive = false
            return
        }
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

        withKotobaAnimation(reduceMotion ? nil : HorizontalNavigationGestureProfile.settleAnimation) {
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

        dictionaryMatchPresentationOffset = reduceMotion ? 0 : pageSlideDistance
        presentedDictionaryMatch = word

        DispatchQueue.main.async {
            withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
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
        kanjiDetailPresentationOffset = reduceMotion ? 0 : pageSlideDistance
        selectedKanjiDetail = kanjiDetail

        DispatchQueue.main.async {
            withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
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
        VStack(alignment: .leading) {
            KotobaLoadingLine(text: "Looking up \(currentSearchWord)…")
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kotobaPageInsets()
        .padding(.top, 16)
    }

    private var notFoundView: some View {
        ScrollView {
            KotobaEmptyState(
                icon: .wordBook,
                title: "No dictionary entry",
                message: "“\(currentSearchWord)” isn’t in the offline dictionary. Try its dictionary form, or search for part of the phrase."
            ) {
                Button("Back") {
                    dismissDetail()
                }
                .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.top, 16)
        }
    }

    // MARK: - Detail Content

    private var isDetailScrollBlocked: Bool {
        isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0
    }

    private func detailContent(_ word: JishoWord) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isDetailScrollBlocked)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 32) {
                headerSection(word)
                detailBodyContent(word)
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.bottom, 40)
            .padding(.top, 8)
        }
        .scrollDisabled(isDetailScrollBlocked)
    }

    @ViewBuilder
    private func detailBodyContent(_ word: JishoWord) -> some View {
        definitionsSection(word)

        if !kanjiDetails.isEmpty {
            kanjiSection
        }

        if !word.otherForms.isEmpty {
            otherFormsSection(word)
        }

        if let table = conjugationTable {
            conjugationSection(table)
        }

        if !word.relatedWords.isEmpty {
            relatedWordsSection(word)
        }

        if !exampleSentences.isEmpty {
            examplesSection
        } else if isLoadingExampleSentences {
            VStack(alignment: .leading, spacing: 8) {
                KotobaSectionHeading("Examples")
                KotobaLoadingLine(text: "Loading examples…")
            }
        }
    }

    private func generatedPhraseContent(
        _ context: VocabularyDetailContext,
        dictionaryMatch: JishoWord?
    ) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isDetailScrollBlocked)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 32) {
                generatedPhraseHeader(context)
                generatedPhraseMeaningSection(context)

                if let dictionaryMatch {
                    generatedPhraseDictionaryMatchSection(dictionaryMatch)
                }

                if !kanjiDetails.isEmpty {
                    kanjiSection
                }
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.bottom, 40)
            .padding(.top, 8)
        }
        .scrollDisabled(isDetailScrollBlocked)
    }

    private func generatedPhraseHeader(_ context: VocabularyDetailContext) -> some View {
        let isSaved = favorites.isWordSaved(word: context.word, reading: context.reading)
        let isSpeaking = speechPlayback.isSpeaking && speechPlayback.activeText == context.word

        return VStack(alignment: .leading, spacing: 12) {
            let heading = headword(written: context.word, reading: context.reading, usuallyKana: false)
            titleBlock(primary: heading.title, secondary: heading.subtitle)

            FlowLayout(spacing: 6, lineSpacing: 4) {
                KotobaTag(text: "Phrase")
                KotobaTag(text: "From your translation")
            }

            detailActionRow(
                isSpeaking: isSpeaking,
                isSaved: isSaved,
                listenLabel: isSpeaking ? "Stop reading phrase" : "Read phrase aloud",
                onListen: { speechPlayback.toggleJapaneseSpeech(for: context.word) },
                onSave: {
                    guard featureGate.proFeatureDecision() == .allowed else {
                        showPaywall = true
                        return
                    }
                    favorites.toggleWord(word: context.word, reading: context.reading, meaning: context.meaning)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            )
        }
    }

    private func generatedPhraseMeaningSection(_ context: VocabularyDetailContext) -> some View {
        let meaning = context.meaning.isEmpty ? "No generated meaning available." : context.meaning

        return VStack(alignment: .leading, spacing: 10) {
            KotobaSectionHeading("Meaning")

            Text(meaning)
                .kotobaFont(.body)
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            KotobaCallout(icon: .info) {
                Text("This meaning comes from your translation’s key vocabulary. The offline dictionary has no exact entry for the full phrase.")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func generatedPhraseDictionaryMatchSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            KotobaSectionHeading("Dictionary match")

            Button {
                presentDictionaryMatch(word)
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    let heading = headword(written: word.word, reading: word.reading, usuallyKana: isUsuallyKana(word))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(heading.title)
                            .kotobaFont(.listTitle, weight: .semibold)
                            .foregroundStyle(KotobaTheme.textPrimary)

                        if let subtitle = heading.subtitle {
                            Text("【\(subtitle)】")
                                .kotobaFont(.property)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }

                        if let definition = word.senses.first?.definitions.first, !definition.isEmpty {
                            Text(definition)
                                .kotobaFont(.listPreview)
                                .foregroundStyle(KotobaTheme.textPrimary)
                                .lineLimit(3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    KotobaSymbol(.chevronRight, size: 16)
                        .foregroundStyle(KotobaTheme.textSecondary)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(KotobaPressStyle())
            .allowsHitTesting(!isDetailRowSelectionBlocked)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens the dictionary entry")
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
        let displayWord = headerDisplayWord(for: word)
        let isSpeaking = speechPlayback.isSpeaking && speechPlayback.activeText == word.word
        let heading = headword(written: displayWord, reading: word.reading, usuallyKana: isUsuallyKana(word))

        return VStack(alignment: .leading, spacing: 12) {
            titleBlock(primary: heading.title, secondary: heading.subtitle)

            if word.jlptLevel != nil || word.senses.first?.displayPartsOfSpeech.first != nil || word.isCommon {
                FlowLayout(spacing: 6, lineSpacing: 4) {
                    if let jlpt = word.jlptLevel {
                        KotobaTag(text: jlpt)
                    }

                    if word.isCommon {
                        KotobaTag(text: "Common")
                    }

                    if let pos = word.senses.first?.displayPartsOfSpeech.first {
                        KotobaTag(text: pos)
                    }
                }
            }

            detailActionRow(
                isSpeaking: isSpeaking,
                isSaved: isSaved,
                listenLabel: isSpeaking ? "Stop reading word" : "Read word aloud",
                onListen: { speechPlayback.toggleJapaneseSpeech(for: word.word) },
                onSave: {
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
                }
            )
        }
    }

    /// The document heading: the headword as the title and its other spelling below it.
    private func titleBlock(primary: String, secondary: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(primary)
                .kotobaFont(KotobaTextStyle.detailTitle.size(30))
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)

            if let secondary {
                Text("【\(secondary)】")
                    .kotobaFont(.learning, weight: .regular)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    /// The written form leads, as in the dictionary results, with the reading below it. Words
    /// usually written in kana lead with the kana instead, so とても never shows as 迚も.
    private func headword(written: String, reading: String, usuallyKana: Bool) -> (title: String, subtitle: String?) {
        guard !written.isEmpty else { return (reading, nil) }
        guard !reading.isEmpty, reading != written else { return (written, nil) }
        return usuallyKana ? (reading, written) : (written, reading)
    }

    private func isUsuallyKana(_ word: JishoWord) -> Bool {
        word.senses.first?.info.contains { $0.localizedCaseInsensitiveContains("usually written using kana") } ?? false
    }

    private func detailActionRow(
        isSpeaking: Bool,
        isSaved: Bool,
        listenLabel: String,
        onListen: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) -> some View {
        FlowLayout(spacing: 4, lineSpacing: 4) {
            KotobaInlineAction(
                title: isSpeaking ? "Stop" : "Listen",
                icon: isSpeaking ? .stop : .speaker,
                isSelected: isSpeaking,
                accessibilityLabel: listenLabel,
                action: onListen
            )

            KotobaInlineAction(
                title: isSaved ? "Saved" : "Save",
                icon: isSaved ? .heartFill : .heart,
                isSelected: isSaved,
                accessibilityLabel: isSaved ? "Saved. Remove from saved words" : "Save word",
                action: onSave
            )
            .accessibilityHint(isSubscribed ? "" : "Included with Kotoba Pro")
        }
        .padding(.leading, -10)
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

    private func headerDisplayWord(for word: JishoWord) -> String {
        let tappedWord = initialWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tappedWord.isEmpty else { return word.word }
        guard currentSearchWord.trimmingCharacters(in: .whitespacesAndNewlines) == tappedWord else { return word.word }
        guard tappedWord == word.word || word.otherForms.contains(where: { $0.word == tappedWord }) else { return word.word }
        return tappedWord
    }

    // MARK: - Definitions

    private func definitionsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            KotobaSectionHeading("Definitions")

            ForEach(Array(word.senses.enumerated()), id: \.offset) { index, sense in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1).")
                        .kotobaFont(.body, weight: .medium)
                        .monospacedDigit()
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .frame(minWidth: 22, alignment: .leading)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        if !sense.displayPartsOfSpeech.isEmpty {
                            Text(sense.displayPartsOfSpeech.joined(separator: ", "))
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(sense.definitions.joined(separator: "; "))
                            .kotobaFont(.body)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)

                        if !sense.info.isEmpty {
                            Text(sense.info.joined(separator: ". "))
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Sense \(index + 1)")
            }
        }
    }

    // MARK: - Other Forms

    private func otherFormsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KotobaSectionHeading("Other forms")

            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(Array(word.otherForms.enumerated()), id: \.offset) { _, form in
                    let heading = headword(written: form.word, reading: form.reading, usuallyKana: isUsuallyKana(word))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(heading.title)
                            .kotobaFont(.property, weight: .medium)
                            .foregroundStyle(KotobaTheme.textPrimary)
                        if let subtitle = heading.subtitle {
                            Text("【\(subtitle)】")
                                .kotobaFont(.property)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KotobaTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: KotobaTheme.tagRadius, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: - Related Words

    private func relatedWordsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KotobaSectionHeading("Related words")

            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(word.relatedWords, id: \.self) { related in
                    Button(related) {
                        guard !isDetailRowSelectionBlocked else { return }
                        currentSearchWord = related
                        fetchWord(related)
                    }
                    .buttonStyle(KotobaChoiceStyle(isSelected: false))
                    .allowsHitTesting(!isDetailRowSelectionBlocked)
                    .accessibilityHint("Opens this word")
                }
            }
        }
    }

    // MARK: - Kanji Breakdown

    private var kanjiSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            KotobaSectionHeading("Kanji")

            ForEach(Array(kanjiDetails.enumerated()), id: \.element.kanji) { index, kanji in
                if index > 0 {
                    KotobaSeparator()
                }
                Button {
                    presentKanjiDetail(kanji)
                } label: {
                    HStack(alignment: .top, spacing: 16) {
                        Text(kanji.kanji)
                            .kotobaFont(KotobaTextStyle.studyCharacter.size(36))
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .frame(minWidth: 48)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(kanji.meanings.isEmpty ? "Meaning not listed" : kanji.meanings.joined(separator: ", "))
                                .kotobaFont(.listTitle, weight: .semibold)
                                .foregroundStyle(kanji.meanings.isEmpty ? KotobaTheme.textSecondary : KotobaTheme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)

                            if !kanji.kunReadings.isEmpty {
                                kanjiReadingLine(label: "Kun", value: kanji.kunReadings.joined(separator: ", "))
                            }

                            if !kanji.onReadings.isEmpty {
                                kanjiReadingLine(label: "On", value: kanji.onReadings.joined(separator: ", "))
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
                .allowsHitTesting(!isDetailRowSelectionBlocked)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens kanji details for \(kanji.kanji)")
            }
        }
    }

    private func kanjiReadingLine(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .kotobaFont(.listPreview, weight: .medium)
                .foregroundStyle(KotobaTheme.textSecondary)
            Text(value)
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Conjugation

    private func conjugationSection(_ table: ConjugationTable) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(Array(table.sections.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 10) {
                    KotobaSectionHeading(section.title)
                    ConjugationFormList(forms: section.forms)
                }
            }
        }
    }

    // MARK: - Example Sentences

    private var examplesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            KotobaSectionHeading("Examples")

            ForEach(Array(exampleSentences.enumerated()), id: \.offset) { index, sentence in
                if index > 0 {
                    KotobaSeparator()
                }
                VStack(alignment: .leading, spacing: 6) {
                    FuriganaSentenceText(
                        text: sentence.japanese,
                        tokens: sentence.furiganaTokens,
                        baseStyle: KotobaTextStyle.body.weight(.medium),
                        rubyStyle: .ruby
                    )
                    Text(sentence.english)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
            }
        }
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

/// A compact conjugation list: right-aligned labels beside their forms, stacked at accessibility text sizes.
private struct ConjugationFormList: View {
    let forms: [ConjugationForm]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(forms.enumerated()), id: \.offset) { _, form in
                    VStack(alignment: .leading, spacing: 2) {
                        label(form)
                        value(form)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } else {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(Array(forms.enumerated()), id: \.offset) { _, form in
                    GridRow {
                        label(form)
                            .gridColumnAlignment(.trailing)
                        value(form)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func label(_ form: ConjugationForm) -> some View {
        Text(form.label)
            .kotobaFont(.property)
            .foregroundStyle(KotobaTheme.textSecondary)
            .fixedSize()
    }

    private func value(_ form: ConjugationForm) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(form.value)
                .kotobaFont(.property, weight: .medium)
                .foregroundStyle(KotobaTheme.textPrimary)
                .textSelection(.enabled)

            if let alternateValue = form.alternateValue {
                Text("(\(alternateValue))")
                    .kotobaFont(.listPreview)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }
}

/// A plain back control for the slide-over detail pages, with a 44 pt target.
struct KotobaBackButton: View {
    var title = "Back"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                KotobaSymbol(.chevronLeft, size: 20)
                Text(title)
                    .kotobaFont(.control)
                    .fixedSize()
            }
            .foregroundStyle(KotobaTheme.textPrimary)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle(radius: KotobaTheme.controlRadius))
        .accessibilityLabel(title)
    }
}

struct KanjiCharacterDetailScreen: View {
    let initialDetail: KanjiDetail
    @Binding var isPresented: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var detail: KanjiDetail?
    @State private var horizontalDragOffset: CGFloat = 0
    @State private var isEdgeSwipeActive = false
    @State private var isScrollLocked = false
    @State private var pageSlideDistance: CGFloat = 0
    @Environment(\.kotobaTopEdgeInset) private var topEdgeInset

    init(initialDetail: KanjiDetail, isPresented: Binding<Bool>) {
        self.initialDetail = initialDetail
        _isPresented = isPresented
        _detail = State(initialValue: initialDetail.isExpanded ? initialDetail : nil)
    }

    private var displayedDetail: KanjiDetail {
        detail ?? initialDetail
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                KotobaTheme.canvas.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                        .padding(.top, proxy.safeAreaInsets.top + topEdgeInset)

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
        .onPageSlideDistanceChange { pageSlideDistance = $0 }
        .task(id: initialDetail.id) {
            await loadKanjiDetail()
        }
        .kotobaFont(.body)
    }

    private var topBar: some View {
        HStack {
            KotobaBackButton(action: dismissDetail)
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(KotobaTheme.canvas)
    }

    private func detailContent(_ detail: KanjiDetail) -> some View {
        ScrollView {
            ScrollViewGestureBlocker(isBlocking: isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
                .frame(width: 0, height: 0)
            VStack(alignment: .leading, spacing: 32) {
                heading(detail)
                writingSection(detail)
                readingsSection(detail)
                infoSection(detail)

                if !detail.compounds.isEmpty {
                    compoundsSection(detail)
                }
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.bottom, 40)
            .padding(.top, 8)
        }
        .scrollDisabled(isScrollLocked || isEdgeSwipeActive || horizontalDragOffset > 0)
    }

    private func dismissDetail() {
        dismissDetail(to: pageSlideDistance)
    }

    private func dismissDetail(to containerWidth: CGFloat) {
        guard !reduceMotion else {
            isPresented = false
            horizontalDragOffset = 0
            isEdgeSwipeActive = false
            return
        }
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

        withKotobaAnimation(reduceMotion ? nil : HorizontalNavigationGestureProfile.settleAnimation) {
            horizontalDragOffset = 0
        }
    }

    // MARK: - Sections

    private func heading(_ detail: KanjiDetail) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Text(detail.kanji)
                .kotobaFont(.studyCharacter)
                .foregroundStyle(KotobaTheme.textPrimary)
                .frame(minWidth: 72, minHeight: 72)
                .background(KotobaTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
                .accessibilityLabel("Kanji \(detail.kanji)")

            Text(detail.meanings.isEmpty ? "Meaning not listed" : detail.meanings.joined(separator: ", "))
                .kotobaFont(.detailTitle)
                .foregroundStyle(detail.meanings.isEmpty ? KotobaTheme.textSecondary : KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func writingSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KotobaSectionHeading("Stroke order")

            if let kanjiVGSVG = detail.kanjiVGSVG {
                KanjiVGBoardView(
                    svg: kanjiVGSVG,
                    strokeCount: max(detail.strokeCount ?? 1, 1),
                    colorScheme: colorScheme
                )
                .frame(height: kanjiVGBoardHeight(for: detail))
                .background(KotobaTheme.surfaceSubtle)
                .clipShape(RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous)
                        .strokeBorder(KotobaTheme.separator)
                }
                .accessibilityElement()
                .accessibilityLabel("Stroke order for \(detail.kanji), \(max(detail.strokeCount ?? 1, 1)) strokes, shown one step at a time")
            } else {
                KotobaCallout(icon: .info) {
                    Text(detail.strokeCount.map { "A stroke-order diagram isn’t available for this character. It has \($0) strokes." }
                        ?? "A stroke-order diagram isn’t available for this character.")
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func kanjiVGBoardHeight(for detail: KanjiDetail) -> CGFloat {
        let columns = 4
        let rows = CGFloat((max(detail.strokeCount ?? 1, 1) - 1) / columns + 1)
        return 188 + (rows * 84)
    }

    private func readingsSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            KotobaSectionHeading("Readings")

            KotobaPropertyList(rows: readingRows(detail))
        }
    }

    private func readingRows(_ detail: KanjiDetail) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = [
            ("On", detail.onReadings.isEmpty ? "None listed" : detail.onReadings.joined(separator: ", ")),
            ("Kun", detail.kunReadings.isEmpty ? "None listed" : detail.kunReadings.joined(separator: ", "))
        ]
        if !detail.nanoriReadings.isEmpty {
            rows.append(("Nanori", detail.nanoriReadings.joined(separator: ", ")))
        }
        return rows
    }

    @ViewBuilder
    private func infoSection(_ detail: KanjiDetail) -> some View {
        let rows: [(String, String)] = [
            detail.strokeCount.map { ("Strokes", "\($0)") },
            detail.grade.map { ("Grade", "\($0)") },
            detail.jlptLevel.map { ("JLPT", $0) },
            detail.frequency.map { ("Frequency", "\($0)") },
            detail.radicalDisplay.map { ("Radical", $0) }
        ].compactMap { $0 }

        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                KotobaSectionHeading("Details")

                KotobaPropertyList(rows: rows.map { (label: $0.0, value: $0.1) })
            }
        }
    }

    private func compoundsSection(_ detail: KanjiDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            KotobaSectionHeading("Compounds")

            ForEach(Array(detail.compounds.enumerated()), id: \.element.id) { index, compound in
                if index > 0 {
                    KotobaSeparator()
                }

                VStack(alignment: .leading, spacing: 2) {
                    FlowLayout(spacing: 8, lineSpacing: 2) {
                        Text(compound.word)
                            .kotobaFont(.listTitle, weight: .semibold)
                            .foregroundStyle(KotobaTheme.textPrimary)

                        if !compound.reading.isEmpty {
                            Text(compound.reading)
                                .kotobaFont(.property)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }
                    }

                    if !compound.meanings.isEmpty {
                        Text(compound.meanings.joined(separator: ", "))
                            .kotobaFont(.listPreview)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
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

        // Kotoba roles: textPrimary strokes on surfaceSubtle, with separator-weight guides.
        let strokeColor = isDarkMode ? "#E8E7E4" : "#37352F"
        let panelFill = isDarkMode ? "#222222" : "#F7F7F5"
        let guideColor = isDarkMode ? "#383835" : "#E8E7E3"
        let borderColor = isDarkMode ? "#4A4A46" : "#D3D2CD"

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
              font-family: -apple-system, BlinkMacSystemFont, sans-serif;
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
              border-radius: 8px;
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
              border-radius: 6px;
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
              font-weight: 600;
              line-height: 1;
              opacity: 0.75;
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
