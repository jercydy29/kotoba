import SwiftUI

struct FavoritesView: View {
    var onSelectTranslation: ((SavedTranslation) -> Void)? = nil

    @StateObject private var store = FavoritesStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("favoritesSelectedTab") private var selectedTab = 0
    @State private var expandedSentenceId: UUID?
    @State private var showWordDetail = false
    @State private var selectedWord = ""
    @State private var selectedReading = ""
    @State private var selectedWordData: JishoWord?
    @State private var selectedWordDetailContext: VocabularyDetailContext?
    @State private var wordDetailPresentationOffset: CGFloat = 0
    @AppStorage("favoritesFlashcardCurrentIndex") private var currentFlashcardIndex = 0
    @AppStorage("favoritesFlashcardGrades") private var flashcardGradesStorage = ""
    @State private var isFlashcardAnswerVisible = false

    private var flashcardGrades: Binding<[UUID: Bool]> {
        Binding(
            get: { FlashcardGradeStorage.decode(flashcardGradesStorage) },
            set: { flashcardGradesStorage = FlashcardGradeStorage.encode($0) }
        )
    }

    private var cardMaterial: AnyShapeStyle {
        AppTheme.cardFill(for: colorScheme)
    }

    private var surfaceBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var tertiaryIconColor: Color {
        AppTheme.tertiaryIconColor(for: colorScheme)
    }

    private var secondaryIconColor: Color {
        AppTheme.secondaryIconColor(for: colorScheme)
    }

    private var primaryIconColor: Color {
        AppTheme.primaryIconColor(for: colorScheme)
    }

    private var chromeStroke: Color {
        AppTheme.chromeStroke(for: colorScheme)
    }

    private var surfaceShadow: Color {
        AppTheme.surfaceShadow(for: colorScheme)
    }

    var body: some View {
        NavigationView {
            ZStack {
                backgroundGradient

                VStack(spacing: 0) {
                    customHeader
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    Picker("Tab", selection: $selectedTab) {
                        Text("Sentences").tag(0)
                        Text("Words").tag(1)
                        Text("Flashcards").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)

                    if selectedTab == 0 {
                        sentencesTab
                    } else if selectedTab == 1 {
                        wordsTab
                    } else {
                        FlashcardsTab(
                            words: store.words,
                            currentIndex: $currentFlashcardIndex,
                            isAnswerVisible: $isFlashcardAnswerVisible,
                            grades: flashcardGrades
                        )
                    }
                }
            }
            .navigationBarHidden(true)
        }
        .overlay {
            if showWordDetail {
                WordDetailView(
                    initialWord: selectedWord,
                    initialReading: selectedReading,
                    initialWordData: selectedWordData,
                    vocabularyContext: selectedWordDetailContext,
                    isPresented: $showWordDetail
                )
                .offset(x: wordDetailPresentationOffset)
                .animation(.spring(response: 0.32, dampingFraction: 0.88), value: wordDetailPresentationOffset)
                .zIndex(1)
            }
        }
        .onChange(of: showWordDetail) { isPresented in
            if !isPresented {
                wordDetailPresentationOffset = 0
                selectedWordData = nil
                selectedWordDetailContext = nil
            }
        }
        .onChange(of: selectedTab) { _ in
            isFlashcardAnswerVisible = false
        }
        .onChange(of: store.words) { words in
            clampFlashcardIndex(for: words)
            reconcileFlashcardGrades(for: words)
        }
        .onAppear {
            reconcileFlashcardGrades(for: store.words)
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        AppThemeBackground()
    }

    // MARK: - Header

    private var customHeader: some View {
        ZStack {
            Text("Favorites")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(primaryIconColor)

            HStack {
                Spacer()
                Button(action: { dismiss() }) {
                    Text("Done")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(primaryIconColor)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .iconSurface(
                            colorScheme: colorScheme,
                            shape: Capsule(),
                            tint: AppTheme.iconGlassTint(for: colorScheme),
                            interactive: false
                        )
                        .overlay {
                            Capsule().strokeBorder(chromeStroke, lineWidth: 0.75)
                        }
                        .shadow(color: surfaceShadow, radius: 8, y: 4)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 44)
    }

    // MARK: - Sentences Tab

    private var sentencesTab: some View {
        Group {
            if store.translations.isEmpty {
                emptyState(
                    icon: "heart.text.square",
                    message: "No saved sentences yet"
                )
            } else {
                List {
                    ForEach(store.translations) { translation in
                        SentenceCardRow(
                            translation: translation,
                            expandedId: $expandedSentenceId,
                            onOpenInTranslator: onSelectTranslation.map { openAction in
                                {
                                    openAction(translation)
                                    dismiss()
                                }
                            }
                        )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeTranslation(translation)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - Words Tab

    private var wordsTab: some View {
        Group {
            if store.words.isEmpty {
                emptyState(
                    icon: "character.book.closed",
                    message: "No saved words yet"
                )
            } else {
                List {
                    ForEach(store.words) { savedWord in
                        Button {
                            guard !isWordSelectionBlocked else { return }
                            presentWordDetail(for: savedWord)
                        } label: {
                            wordRow(savedWord)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.removeWord(savedWord)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func wordRow(_ savedWord: SavedWord) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(savedWord.word)
                .font(.custom("FiraCode-Bold", size: 16))
                .foregroundColor(.primary)

            if !savedWord.reading.isEmpty {
                Text("  \(savedWord.reading)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if !savedWord.meaning.isEmpty {
                Text(savedWord.meaning)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.vocabularyMeaningColor(for: colorScheme))
                    .multilineTextAlignment(.trailing)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.45))
                .padding(.leading, 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func presentWordDetail(for savedWord: SavedWord) {
        selectedWord = savedWord.word
        selectedReading = savedWord.reading
        selectedWordDetailContext = VocabularyDetailContext(
            word: savedWord.word,
            reading: savedWord.reading,
            meaning: savedWord.meaning
        )
        selectedWordData = DictionaryDatabase.shared.resolve(savedWord.word) ?? DictionaryDatabase.shared.resolve(savedWord.reading)
        wordDetailPresentationOffset = UIScreen.main.bounds.width
        showWordDetail = true
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            wordDetailPresentationOffset = 0
        }
    }

    private var isWordSelectionBlocked: Bool {
        showWordDetail
    }

    private func clampFlashcardIndex(for words: [SavedWord]) {
        guard !words.isEmpty else {
            currentFlashcardIndex = 0
            isFlashcardAnswerVisible = false
            return
        }

        if currentFlashcardIndex >= words.count {
            currentFlashcardIndex = max(words.count - 1, 0)
            isFlashcardAnswerVisible = false
        }
    }

    private func reconcileFlashcardGrades(for words: [SavedWord]) {
        let reconciledGrades = FlashcardGradeStorage.reconcile(
            flashcardGrades.wrappedValue,
            validIDs: Set(words.map(\.id))
        )
        if reconciledGrades != flashcardGrades.wrappedValue {
            flashcardGrades.wrappedValue = reconciledGrades
        }
    }

    // MARK: - Empty State

    private func emptyState(icon: String, message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(tertiaryIconColor)
            Text(message)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(secondaryIconColor)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Flashcards

private struct FlashcardsTab: View {
    let words: [SavedWord]
    @Binding var currentIndex: Int
    @Binding var isAnswerVisible: Bool
    @Binding var grades: [UUID: Bool]

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("favoritesFlashcardDeckOrderIDs") private var deckOrderStorage = ""
    @AppStorage("flashcardReadingLocation") private var flashcardReadingLocationRaw = FlashcardReadingLocation.front.rawValue
    @AppStorage("flashcardShowPartOfSpeech") private var showPartOfSpeech = true
    @AppStorage("flashcardShowExample") private var showExample = true
    @AppStorage("flashcardShowExampleTranslation") private var showExampleTranslation = true
    @State private var loadedDetailWordID: UUID?
    @State private var resolvedWord: JishoWord?
    @State private var exampleSentence: ExampleSentence?

    private var cardMaterial: AnyShapeStyle {
        AppTheme.cardFill(for: colorScheme)
    }

    private var surfaceBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var readingLocation: FlashcardReadingLocation {
        FlashcardReadingLocation(rawValue: flashcardReadingLocationRaw) ?? .front
    }

    private var showReadingOnFront: Bool {
        readingLocation == .front || readingLocation == .both
    }

    private var showReadingOnBack: Bool {
        readingLocation == .back || readingLocation == .both
    }

    private var deckOrderIDs: [UUID] {
        deckOrderStorage
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) }
    }

    private var orderedWords: [SavedWord] {
        guard !deckOrderIDs.isEmpty else { return words }

        let wordsByID = Dictionary(uniqueKeysWithValues: words.map { ($0.id, $0) })
        let ordered = deckOrderIDs.compactMap { wordsByID[$0] }
        let orderedIDs = Set(deckOrderIDs)
        let newWords = words.filter { !orderedIDs.contains($0.id) }
        return ordered + newWords
    }

    private var currentPosition: Int {
        guard !orderedWords.isEmpty else { return 0 }
        return min(max(currentIndex, 0), orderedWords.count - 1)
    }

    private var currentWord: SavedWord? {
        let deckWords = orderedWords
        guard deckWords.indices.contains(currentPosition) else { return nil }
        return deckWords[currentPosition]
    }

    private var isDeckFinished: Bool {
        FlashcardGradeStorage.isDeckFinished(
            wordIDs: orderedWords.map(\.id),
            grades: grades
        )
    }

    private var knewCount: Int {
        orderedWords.reduce(0) { $0 + ((grades[$1.id] == true) ? 1 : 0) }
    }

    private var progressDotRange: Range<Int> {
        let totalCount = orderedWords.count
        let visibleCount = min(totalCount, 8)
        guard visibleCount > 0 else { return 0..<0 }

        let centeredStart = currentPosition - (visibleCount / 2)
        let maxStart = max(totalCount - visibleCount, 0)
        let start = min(max(centeredStart, 0), maxStart)
        return start..<(start + visibleCount)
    }

    var body: some View {
        Group {
            if words.isEmpty {
                emptyState
            } else if isDeckFinished {
                finishScreen
            } else if let word = currentWord {
                VStack(spacing: 18) {
                    progressRow

                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                            isAnswerVisible.toggle()
                        }
                    } label: {
                        flashcard(for: word)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isAnswerVisible ? "Hide flashcard answer" : "Show flashcard answer")

                    actionRow
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .onAppear {
                    syncDeckOrder()
                    isAnswerVisible = false
                    loadDetails(for: word)
                }
                .onChange(of: words) { _ in
                    syncDeckOrder()
                    loadDetailsForCurrentWord()
                }
                .task(id: word.id) {
                    loadDetails(for: word)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
            Text("Save words to make flashcards")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var finishScreen: some View {
        let total = orderedWords.count
        let percent = total > 0 ? Int((Double(knewCount) / Double(total) * 100).rounded()) : 0

        return VStack(spacing: 22) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(AppTheme.heroFill(for: colorScheme))

            Text("Deck done!")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            VStack(spacing: 12) {
                Text("You knew \(knewCount) / \(total)")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.secondary.opacity(0.22))
                        .frame(height: 10)
                    GeometryReader { proxy in
                        Capsule()
                            .fill(AppTheme.heroFill(for: colorScheme))
                            .frame(width: proxy.size.width * CGFloat(total > 0 ? Double(knewCount) / Double(total) : 0), height: 10)
                    }
                    .frame(height: 10)
                }
                .frame(height: 10)

                Text("\(percent)%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
            }
            .padding(.horizontal, 30)

            Spacer()

            Button {
                studyAgain()
            } label: {
                Label("Study again", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FlashcardActionButtonStyle(colorScheme: colorScheme, isPrimary: true))
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear {
            // Leaving the finish screen (swipe-down, Done, tab switch) resets
            // the deck so the next visit starts a fresh shuffled round.
            // Guarded so tapping Study again (which clears grades first) won't double-reset.
            if isDeckFinished {
                resetForNextRound()
            }
        }
    }

    private var progressRow: some View {
        HStack(spacing: 10) {
            Label("\(currentPosition + 1) of \(orderedWords.count)", systemImage: "rectangle.stack.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))

            Spacer()

            HStack(spacing: 4) {
                ForEach(progressDotRange, id: \.self) { index in
                    Capsule()
                        .fill(index == currentPosition ? AppTheme.secondary : AppTheme.secondary.opacity(0.22))
                        .frame(width: index == currentPosition ? 18 : 6, height: 6)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: currentPosition)
            .animation(.easeInOut(duration: 0.2), value: deckOrderIDs)

            Button {
                shuffleCard()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(FlashcardIconButtonStyle(colorScheme: colorScheme))
            .disabled(words.count < 2)
            .accessibilityLabel("Shuffle flashcards")
        }
        .padding(.horizontal, 4)
    }

    private func flashcard(for savedWord: SavedWord) -> some View {
        ZStack {
            flashcardFace(title: "WORD", instruction: "Tap to reveal") {
                promptContent(for: savedWord)
            }
            .modifier(FlashcardFlipFaceModifier(rotation: isAnswerVisible ? 180 : 0, side: .front))

            flashcardFace(title: "ANSWER", instruction: "Tap to hide") {
                answerContent(for: savedWord)
            }
            .modifier(FlashcardFlipFaceModifier(rotation: isAnswerVisible ? 0 : -180, side: .back))
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 340)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func flashcardFace<Content: View>(
        title: String,
        instruction: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 18) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(.secondary)

            content()

            Text(instruction)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 340)
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(surfaceBorder, lineWidth: 1)
        }
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 18, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func promptContent(for savedWord: SavedWord) -> some View {
        VStack(spacing: 10) {
            Text(savedWord.word)
                .font(.custom("FiraCode-Bold", size: 38))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(3)

            if !savedWord.reading.isEmpty {
                if showReadingOnFront {
                    readingText(savedWord.reading)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 190)
    }

    private func answerContent(for savedWord: SavedWord) -> some View {
        VStack(spacing: 16) {
            Text(primaryMeaning(for: savedWord))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !savedWord.reading.isEmpty, showReadingOnBack {
                readingText(savedWord.reading)
            }

            if showPartOfSpeech, let partOfSpeech = primaryPartOfSpeech(for: savedWord) {
                Text(partOfSpeech)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                    .multilineTextAlignment(.center)
            }

            if showExample, let exampleSentence = exampleSentence(for: savedWord) {
                VStack(spacing: 8) {
                    FuriganaSentenceText(
                        text: exampleSentence.japanese,
                        tokens: exampleSentence.furiganaTokens,
                        baseFont: .system(size: 16, weight: .semibold),
                        readingFont: .system(size: 9, weight: .semibold),
                        readingColor: colorScheme == .dark
                            ? Color.brandHighlight.opacity(0.90)
                            : Color.brandPrimary.opacity(0.68),
                        alignment: .center
                    )

                    if showExampleTranslation {
                        Text(exampleSentence.english)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 190)
    }

    private func readingText(_ reading: String) -> some View {
        Text(reading)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(AppTheme.vocabularyMeaningColor(for: colorScheme))
            .multilineTextAlignment(.center)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                moveBackward()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 50)
            }
            .buttonStyle(FlashcardActionButtonStyle(colorScheme: colorScheme, isPrimary: false))
            .disabled(orderedWords.count < 2)
            .accessibilityLabel("Back")

            Button {
                gradeCurrent(knew: false)
            } label: {
                Label("Didn't know", systemImage: "xmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FlashcardGradeButtonStyle(colorScheme: colorScheme, isPrimary: false))
            .accessibilityLabel("Didn't know")

            Button {
                gradeCurrent(knew: true)
            } label: {
                Label("Knew it", systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(FlashcardGradeButtonStyle(colorScheme: colorScheme, isPrimary: true))
            .accessibilityLabel("Knew it")
        }
    }

    private func resolvedWord(for savedWord: SavedWord) -> JishoWord? {
        loadedDetailWordID == savedWord.id ? resolvedWord : nil
    }

    private func exampleSentence(for savedWord: SavedWord) -> ExampleSentence? {
        loadedDetailWordID == savedWord.id ? exampleSentence : nil
    }

    private func primaryPartOfSpeech(for savedWord: SavedWord) -> String? {
        if shouldUseGeneratedDetail(for: savedWord, resolved: resolvedWord(for: savedWord)) {
            return nil
        }

        return resolvedWord(for: savedWord)?.senses.first?.partsOfSpeech.first
    }

    private func primaryMeaning(for savedWord: SavedWord) -> String {
        if shouldUseGeneratedDetail(for: savedWord, resolved: resolvedWord(for: savedWord)) {
            return savedWord.meaning.isEmpty ? "No meaning saved" : savedWord.meaning
        }

        if let definition = resolvedWord(for: savedWord)?.senses.first?.definitions.first, !definition.isEmpty {
            return definition
        }
        return savedWord.meaning.isEmpty ? "No meaning saved" : savedWord.meaning
    }

    private func shouldUseGeneratedDetail(for savedWord: SavedWord, resolved: JishoWord?) -> Bool {
        VocabularyDetailContext(
            word: savedWord.word,
            reading: savedWord.reading,
            meaning: savedWord.meaning
        )
        .shouldUseGeneratedDetail(resolvedWord: resolved)
    }

    private func moveBackward() {
        let deckWords = orderedWords
        guard !deckWords.isEmpty else { return }
        let nextIndex = (currentPosition - 1 + deckWords.count) % deckWords.count

        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            isAnswerVisible = false
            grades[deckWords[nextIndex].id] = nil
            currentIndex = nextIndex
        }
        loadDetails(for: deckWords[nextIndex])
    }

    private func gradeCurrent(knew: Bool) {
        let deckWords = orderedWords
        guard deckWords.indices.contains(currentPosition) else { return }
        grades[deckWords[currentPosition].id] = knew

        guard !isDeckFinished else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                isAnswerVisible = false
            }
            return
        }
        advanceToNextUngraded()
    }

    private func advanceToNextUngraded() {
        let deckWords = orderedWords
        guard !deckWords.isEmpty else { return }

        for offset in 1...deckWords.count {
            let idx = (currentPosition + offset) % deckWords.count
            if grades[deckWords[idx].id] == nil {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    isAnswerVisible = false
                    currentIndex = idx
                }
                loadDetails(for: deckWords[idx])
                return
            }
        }
    }

    private func studyAgain() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            resetForNextRound()
        }
        if let first = orderedWords.first {
            loadDetails(for: first)
        }
    }

    /// Reshuffles the deck, clears grades, and returns to the first card.
    /// Used by Study again and when leaving a finished deck (see finishScreen.onDisappear).
    private func resetForNextRound() {
        let shuffledIDs = words.map(\.id).shuffled()
        saveDeckOrderIDs(shuffledIDs)
        grades = [:]
        currentIndex = 0
        isAnswerVisible = false
    }

    private func shuffleCard() {
        guard words.count > 1 else { return }

        let currentID = currentWord?.id
        var shuffledIDs = words.map(\.id).shuffled()
        if shuffledIDs.first == currentID, let first = shuffledIDs.first {
            shuffledIDs.removeFirst()
            shuffledIDs.append(first)
        }
        let shuffledWord = shuffledIDs.first.flatMap { id in
            words.first { $0.id == id }
        }

        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            saveDeckOrderIDs(shuffledIDs)
            isAnswerVisible = false
            currentIndex = 0
        }
        if let shuffledWord {
            loadDetails(for: shuffledWord)
        }
    }

    private func syncDeckOrder() {
        let validIDs = Set(words.map(\.id))
        let preservedIDs = deckOrderIDs.filter { validIDs.contains($0) }
        let preservedIDSet = Set(preservedIDs)
        let addedIDs = words.map(\.id).filter { !preservedIDSet.contains($0) }

        saveDeckOrderIDs(preservedIDs + addedIDs)

        guard !deckOrderIDs.isEmpty else {
            currentIndex = 0
            isAnswerVisible = false
            return
        }

        if currentIndex >= deckOrderIDs.count {
            currentIndex = deckOrderIDs.count - 1
            isAnswerVisible = false
        }
    }

    private func saveDeckOrderIDs(_ ids: [UUID]) {
        let newValue = ids.map(\.uuidString).joined(separator: ",")
        if deckOrderStorage != newValue {
            deckOrderStorage = newValue
        }
    }

    private func loadDetailsForCurrentWord() {
        guard let currentWord else { return }
        loadDetails(for: currentWord)
    }

    private func loadDetails(for savedWord: SavedWord) {
        loadedDetailWordID = nil
        resolvedWord = nil
        exampleSentence = nil

        let resolved = DictionaryDatabase.shared.resolve(savedWord.word) ?? DictionaryDatabase.shared.resolve(savedWord.reading)
        loadedDetailWordID = savedWord.id
        let usesGeneratedDetail = shouldUseGeneratedDetail(for: savedWord, resolved: resolved)
        resolvedWord = usesGeneratedDetail ? nil : resolved

        if let resolved, !usesGeneratedDetail {
            exampleSentence = DictionaryDatabase.shared.exampleSentences(for: resolved, limit: 1).first
        } else {
            exampleSentence = DictionaryDatabase.shared.exampleSentences(for: savedWord.word, limit: 1).first
        }
    }
}

enum FlashcardGradeStorage {
    private struct GradeRecord: Codable {
        let id: UUID
        let knew: Bool
    }

    static func decode(_ storage: String) -> [UUID: Bool] {
        guard !storage.isEmpty, let data = storage.data(using: .utf8),
              let records = try? JSONDecoder().decode([GradeRecord].self, from: data) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.knew) })
    }

    static func encode(_ grades: [UUID: Bool]) -> String {
        guard !grades.isEmpty else { return "" }

        let records = grades
            .map { GradeRecord(id: $0.key, knew: $0.value) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        guard let data = try? JSONEncoder().encode(records) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func reconcile(_ grades: [UUID: Bool], validIDs: Set<UUID>) -> [UUID: Bool] {
        grades.filter { validIDs.contains($0.key) }
    }

    static func isDeckFinished(wordIDs: [UUID], grades: [UUID: Bool]) -> Bool {
        !wordIDs.isEmpty && wordIDs.allSatisfy { grades[$0] != nil }
    }
}

private enum FlashcardFlipSide {
    case front
    case back
}

private struct FlashcardFlipFaceModifier: AnimatableModifier {
    var rotation: Double
    let side: FlashcardFlipSide

    var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    private var isVisible: Bool {
        switch side {
        case .front:
            return abs(rotation) <= 90
        case .back:
            return abs(rotation) < 90
        }
    }

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .rotation3DEffect(
                .degrees(rotation),
                axis: (x: 1, y: 0, z: 0),
                perspective: 0.65
            )
    }
}

private struct FlashcardIconButtonStyle: ButtonStyle {
    let colorScheme: ColorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
            .background(AppTheme.cardFill(for: colorScheme), in: Circle())
            .overlay {
                Circle().strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
            }
            .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct FlashcardActionButtonStyle: ButtonStyle {
    let colorScheme: ColorScheme
    let isPrimary: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isPrimary ? Color.white : AppTheme.primaryIconColor(for: colorScheme))
            .padding(.vertical, 14)
            .background(background, in: Capsule())
            .overlay {
                Capsule().strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
            }
            .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
    }

    private var background: AnyShapeStyle {
        if isPrimary {
            return AppTheme.selectedFill(for: colorScheme)
        }
        return AppTheme.cardFill(for: colorScheme)
    }
}

private struct FlashcardGradeButtonStyle: ButtonStyle {
    let colorScheme: ColorScheme
    let isPrimary: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(isPrimary ? Color.white : AppTheme.primaryIconColor(for: colorScheme))
            .padding(.vertical, 14)
            .background(background, in: Capsule())
            .overlay {
                Capsule().strokeBorder(strokeColor, lineWidth: 0.75)
            }
            .shadow(color: shadowColor, radius: 8, y: 4)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
    }

    private var background: AnyShapeStyle {
        isPrimary
            ? AppTheme.selectedFill(for: colorScheme)
            : AppTheme.cardFill(for: colorScheme)
    }

    private var strokeColor: Color {
        isPrimary
            ? AppTheme.chromeStroke(for: colorScheme)
            : AppTheme.surfaceBorder(for: colorScheme)
    }

    private var shadowColor: Color {
        isPrimary
            ? AppTheme.primary.opacity(colorScheme == .dark ? 0.36 : 0.18)
            : AppTheme.surfaceShadow(for: colorScheme)
    }
}

// MARK: - Sentence Card Row

private struct SentenceCardRow: View {
    let translation: SavedTranslation
    @Binding var expandedId: UUID?
    let onOpenInTranslator: (() -> Void)?

    private var isExpanded: Bool { expandedId == translation.id }
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.colorScheme) private var colorScheme

    private var cardMaterial: AnyShapeStyle {
        AppTheme.cardFill(for: colorScheme)
    }

    private var surfaceBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header — always visible
            VStack(alignment: .leading, spacing: 4) {
                Text(translation.sourceText)
                    .font(.custom("FiraCode-Regular", size: 14))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(metadataLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                    .lineLimit(1)

                if !isExpanded {
                    Text(japanesePreview)
                        .font(.custom("FiraCode-Regular", size: 13))
                        .foregroundColor(AppTheme.vocabularyMeaningColor(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)

            // Expanded content
            if isExpanded {
                VStack(spacing: 0) {
                    if let onOpenInTranslator {
                        Divider()
                            .padding(.horizontal, 18)
                            .opacity(0.18)

                        Button(action: onOpenInTranslator) {
                            Label("Open in translator", systemImage: "arrow.uturn.left")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(Array(filteredSections.enumerated()), id: \.element.id) { index, section in
                        Divider()
                            .padding(.horizontal, 18)
                            .opacity(0.18)

                        sectionCard(for: section)
                    }
                }
                .clipped()
                .transition(expandedContentTransition)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(expandAnimation) {
                expandedId = isExpanded ? nil : translation.id
            }
        }
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(surfaceBorder, lineWidth: 1)
        )
    }

    private var expandAnimation: Animation {
        .spring(response: 0.32, dampingFraction: 0.88)
    }

    private var expandedContentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6)),
            removal: .opacity.combined(with: .offset(y: -3))
        )
    }

    private func sectionCard(for section: TranslationSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.kind.eyebrow)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.3)
                    .foregroundColor(.secondary)

                Text(section.kind.displayTitle)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
            }

            if section.kind == .vocabulary {
                vocabularyList(from: section.content)
            } else if section.kind == .japanese {
                FuriganaSentenceText(
                    text: section.content,
                    baseFont: section.kind.bodyFont,
                    readingFont: .system(size: 10, weight: .semibold),
                    readingColor: colorScheme == .dark
                        ? Color.brandHighlight.opacity(0.90)
                        : Color.brandPrimary.opacity(0.68)
                )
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
                vocabularyRow(entry)
            }
        }
    }

    private func vocabularyRow(_ entry: String) -> some View {
        let parsed = parseVocabEntry(entry)

        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(parsed.word)
                    .font(.custom("FiraCode-Bold", size: 16))
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !parsed.reading.isEmpty {
                    Text(parsed.reading)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            if !parsed.meaning.isEmpty {
                Text(parsed.meaning)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(AppTheme.vocabularyMeaningColor(for: colorScheme))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func parseVocabEntry(_ entry: String) -> (word: String, reading: String, meaning: String) {
        let dashParts = entry.components(separatedBy: " — ")
        let wordPart = dashParts[0].trimmingCharacters(in: .whitespaces)
        let meaning = dashParts.count > 1 ? dashParts.dropFirst().joined(separator: " — ").trimmingCharacters(in: .whitespaces) : ""

        let readingPattern = /^(.+?)\s*[\(（](.+?)[\)）]$/
        if let match = try? readingPattern.wholeMatch(in: wordPart) {
            return (String(match.1), String(match.2), meaning)
        }
        return (wordPart, "", meaning)
    }

    // MARK: - Helpers

    private var metadataLabel: String {
        var parts = [SupportedLanguage(rawValue: translation.sourceLanguage)?.displayName ?? translation.sourceLanguage]
        let customContext = translation.customContext?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !customContext.isEmpty {
            parts.append("Custom context")
            return parts.joined(separator: " · ")
        }

        let tag = translation.contextTag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !tag.isEmpty {
            parts.append(tag)
        }

        return parts.joined(separator: " · ")
    }

    private var japanesePreview: String {
        TranslationResponseParser.preview(from: translation.translatedText)
    }

    private var parsedSections: [TranslationSection] {
        TranslationResponseParser.parseSections(from: translation.translatedText, enrichContent: false)
    }

    private var filteredSections: [TranslationSection] {
        parsedSections.filter { section in
            switch section.kind {
            case .correctedEnglish:
                return showCorrectedEnglish
            case .furigana, .reading:
                return false
            case .vocabulary:
                return isSubscribed
            default:
                return true
            }
        }
    }
}

#Preview {
    FavoritesView()
        .preferredColorScheme(.dark)
}
