import SwiftUI
import UniformTypeIdentifiers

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
    @State private var flashcardGrades: [UUID: Bool] = [:]
    @State private var isFlashcardAnswerVisible = false
    @State private var showDictionarySheet = false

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

                    if let error = store.storageError {
                        Text(error)
                            .font(AppTypography.content(for: error, size: 13, relativeTo: .footnote))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 8)
                    }

                    if selectedTab == 0 {
                        sentencesTab
                    } else if selectedTab == 1 {
                        wordsTab
                    } else {
                        FlashcardDecksTab(
                            store: store,
                            currentIndex: $currentFlashcardIndex,
                            isAnswerVisible: $isFlashcardAnswerVisible,
                            grades: $flashcardGrades
                        )
                    }
                }
                .dictionaryAccess(isPresented: $showDictionarySheet)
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
        .onChange(of: store.words) { _ in
            reconcileFlashcardGrades()
        }
        .onChange(of: store.flashcardDecks) { _ in reconcileFlashcardGrades() }
        .onChange(of: flashcardGrades) { grades in
            persistFlashcardGrades(grades)
        }
        .onAppear {
            flashcardGrades = FlashcardGradeStorage.decode(flashcardGradesStorage)
            reconcileFlashcardGrades()
        }
        .onDisappear {
            persistFlashcardGrades(flashcardGrades)
        }
        .font(AppTypography.ui(size: 17, relativeTo: .body))
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        AppThemeBackground()
    }

    // MARK: - Header

    private var customHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Favorites")
                .font(.system(.largeTitle, design: .serif))
                .foregroundStyle(primaryIconColor)

            Spacer(minLength: 12)

            Button(action: { dismiss() }) {
                Text("Done")
                    .font(AppTypography.ui(size: 16, relativeTo: .body, weight: .semibold))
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
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
    }

    // MARK: - Sentences Tab

    private var sentencesTab: some View {
        Group {
            if store.translations.isEmpty {
                emptyState(
                    icon: "heart.text.square",
                    title: "No saved sentences yet",
                    message: "Save a translation with the heart button to find it here."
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
                    title: "No saved words yet",
                    message: "Save a word from Key Vocabulary to build your list."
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
                .font(JapaneseFont.font(
                    for: savedWord.word,
                    size: 16,
                    weight: .bold,
                    fallback: AppTypography.ui(size: 16, weight: .bold)
                ))
                .foregroundColor(.primary)

            if !savedWord.reading.isEmpty {
                Text("  \(savedWord.reading)")
                    .font(JapaneseFont.font(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if !savedWord.meaning.isEmpty {
                Text(savedWord.meaning)
                    .font(AppTypography.content(for: savedWord.meaning, size: 13, weight: .medium))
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
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(surfaceBorder, lineWidth: 1)
        }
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

    private func reconcileFlashcardGrades() {
        let validIDs = Set(store.flashcardDecks.flatMap(\.cards).map(\.id))
        let reconciledGrades = FlashcardGradeStorage.reconcile(
            flashcardGrades,
            validIDs: validIDs
        )
        if reconciledGrades != flashcardGrades {
            flashcardGrades = reconciledGrades
        }
    }

    private func persistFlashcardGrades(_ grades: [UUID: Bool]) {
        let encoded = FlashcardGradeStorage.encode(grades)
        if flashcardGradesStorage != encoded {
            flashcardGradesStorage = encoded
        }
    }

    // MARK: - Empty State

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(tertiaryIconColor)
            Text(title)
                .font(AppTypography.content(for: title, size: 17, relativeTo: .headline, weight: .semibold))
                .foregroundStyle(.primary)
            Text(message)
                .font(AppTypography.content(for: message, size: 17, relativeTo: .body))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Back to translation") {
                dismiss()
            }
            .font(AppTypography.ui(size: 17, relativeTo: .headline, weight: .semibold))
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Flashcards

private struct FlashcardDecksTab: View {
    @ObservedObject var store: FavoritesStore
    @Binding var currentIndex: Int
    @Binding var isAnswerVisible: Bool
    @Binding var grades: [UUID: Bool]

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedDeckID: UUID?
    @State private var showFileImporter = false
    @State private var importRows: [FlashcardImportRow] = []
    @State private var excludedImportCardCount = 0
    @State private var showImportLimitWarning = false
    @State private var showImportSheet = false
    @State private var importError: String?
    @State private var importTask: Task<Void, Never>?
    @State private var importSummary: String?
    @State private var deckPendingDeletion: FlashcardDeck?

    private var selectedDeck: FlashcardDeck? {
        guard let selectedDeckID else { return nil }
        return store.flashcardDecks.first { $0.id == selectedDeckID }
    }

    var body: some View {
        Group {
            if let deck = selectedDeck {
                VStack(spacing: 0) {
                    HStack {
                        Button {
                            selectedDeckID = nil
                            isAnswerVisible = false
                        } label: {
                            Label("Decks", systemImage: "chevron.left")
                                .font(AppTypography.ui(size: 14, weight: .semibold))
                        }
                        Spacer()
                        Text(deck.name)
                            .font(AppTypography.content(for: deck.name, size: 15, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                        Color.clear.frame(width: 62, height: 1)
                    }
                    .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)

                    FlashcardsTab(
                        deckID: deck.id,
                        cards: deck.cards,
                        currentIndex: $currentIndex,
                        isAnswerVisible: $isAnswerVisible,
                        grades: $grades
                    )
                    .id(deck.id)
                }
            } else {
                deckList
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        .onDisappear { importTask?.cancel() }
        .sheet(isPresented: $showImportSheet) {
            FlashcardImportSheet(
                rows: importRows,
                excludedCardCount: excludedImportCardCount,
                store: store,
                preferredDeckID: selectedDeckID
            ) { summary in
                importSummary = summary
            }
        }
        .alert("Couldn’t Import File", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            let message = importError ?? "Unknown error"
            Text(message)
                .font(AppTypography.content(for: message, size: 17, relativeTo: .body))
        }
        .alert("Import Complete", isPresented: Binding(
            get: { importSummary != nil },
            set: { if !$0 { importSummary = nil } }
        )) {
            Button("OK", role: .cancel) { importSummary = nil }
        } message: {
            let summary = importSummary ?? ""
            Text(summary)
                .font(AppTypography.content(for: summary, size: 17, relativeTo: .body))
        }
        .alert("Some Cards Will Be Excluded", isPresented: $showImportLimitWarning) {
            if !importRows.isEmpty {
                Button("Continue") {
                    showImportSheet = true
                }
            }
            Button(importRows.isEmpty ? "OK" : "Cancel", role: .cancel) {
                importRows = []
                excludedImportCardCount = 0
            }
        } message: {
            Text(importLimitWarningMessage)
                .font(AppTypography.content(for: importLimitWarningMessage, size: 17, relativeTo: .body))
        }
        .confirmationDialog(
            "Delete \(deckPendingDeletion?.name ?? "Deck")?",
            isPresented: Binding(
                get: { deckPendingDeletion != nil },
                set: { if !$0 { deckPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Deck", role: .destructive) {
                if let deck = deckPendingDeletion {
                    store.deleteDeck(deck)
                }
                deckPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                deckPendingDeletion = nil
            }
        } message: {
            Text("This will permanently delete the deck and all of its cards. This action cannot be undone.")
        }
    }

    private var deckList: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your decks".uppercased())
                        .font(AppTypography.ui(size: 11, relativeTo: .caption, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                    Text("Choose a deck to practice")
                        .font(AppTypography.ui(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showFileImporter = true
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                        .font(AppTypography.ui(size: 14, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(AppTheme.cardFill(for: colorScheme), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Import flashcards from a CSV file")
            }
            .padding(.horizontal, 20)

            if store.flashcardDecks.isEmpty {
                Spacer()
            } else {
                List {
                    ForEach(store.flashcardDecks) { deck in
                        Button {
                            isAnswerVisible = false
                            selectedDeckID = deck.id
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: deck.id == FavoritesStore.savedWordsDeckID ? "heart.fill" : "rectangle.stack.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                                    .frame(width: 38, height: 38)
                                    .background(AppTheme.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(deck.name)
                                        .font(JapaneseFont.font(
                                            for: deck.name,
                                            size: 16,
                                            weight: .semibold,
                                            fallback: AppTypography.ui(size: 16, weight: .semibold)
                                        ))
                                        .foregroundStyle(.primary)
                                    Text("\(deck.cards.count) card\(deck.cards.count == 1 ? "" : "s")")
                                        .font(AppTypography.ui(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary.opacity(0.5))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(AppTheme.cardFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(AppTheme.surfaceBorder(for: colorScheme), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if deck.id != FavoritesStore.savedWordsDeckID {
                                Button(role: .destructive) { deckPendingDeletion = deck } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("Delete deck")
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .padding(.top, 6)
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            importTask?.cancel()
            importTask = Task { @MainActor in
                do {
                    let parseResult = try await Task.detached(priority: .userInitiated) {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        let file = try FileHandle(forReadingFrom: url)
                        defer { try? file.close() }
                        let data = try file.read(upToCount: FlashcardCSVParser.maximumFileBytes + 1) ?? Data()
                        guard data.count <= FlashcardCSVParser.maximumFileBytes else {
                            throw FlashcardCSVParser.ParseError.fileTooLarge
                        }
                        guard let text = String(data: data, encoding: .utf8) else {
                            throw ImportFileError.unsupportedEncoding
                        }
                        return try FlashcardCSVParser.parseResult(text)
                    }.value
                    guard !Task.isCancelled else { return }
                    guard !parseResult.rows.isEmpty || parseResult.excludedCardCount > 0 else {
                        throw ImportFileError.noValidRows
                    }
                    importRows = parseResult.rows
                    excludedImportCardCount = parseResult.excludedCardCount
                    if parseResult.excludedCardCount > 0 {
                        showImportLimitWarning = true
                    } else {
                        showImportSheet = true
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    importError = error.localizedDescription
                }
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    private var importLimitWarningMessage: String {
        let excluded = excludedImportCardCount
        let noun = excluded == 1 ? "card exceeds" : "cards exceed"
        let limits = "the \(FlashcardCSVParser.japaneseExampleCharacterLimit)-character Japanese example or \(FlashcardCSVParser.englishExampleCharacterLimit)-character English translation limit"
        if importRows.isEmpty {
            return "\(excluded) \(noun) \(limits). No cards can be imported."
        }
        return "\(excluded) \(noun) \(limits). Those cards will be excluded; \(importRows.count) remaining card\(importRows.count == 1 ? "" : "s") can be imported."
    }

    private enum ImportFileError: LocalizedError {
        case unsupportedEncoding
        case noValidRows

        var errorDescription: String? {
            switch self {
            case .unsupportedEncoding: return "Please choose a UTF-8 CSV or TSV file."
            case .noValidRows: return "No valid cards were found in this file."
            }
        }
    }
}

private struct FlashcardImportSheet: View {
    let rows: [FlashcardImportRow]
    let excludedCardCount: Int
    @ObservedObject var store: FavoritesStore
    let preferredDeckID: UUID?
    let onImport: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDeckID: UUID
    @State private var newDeckName = ""
    @State private var updateDuplicates = false
    @State private var showDictionarySheet = false

    init(
        rows: [FlashcardImportRow],
        excludedCardCount: Int,
        store: FavoritesStore,
        preferredDeckID: UUID?,
        onImport: @escaping (String) -> Void
    ) {
        self.rows = rows
        self.excludedCardCount = excludedCardCount
        self.store = store
        self.preferredDeckID = preferredDeckID
        self.onImport = onImport
        let initialID = preferredDeckID ?? store.flashcardDecks.first?.id ?? FavoritesStore.savedWordsDeckID
        _selectedDeckID = State(initialValue: initialID)
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Import \(rows.count) cards") {
                    ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.word)
                                .font(JapaneseFont.font(
                                    for: row.word,
                                    size: 17,
                                    weight: .semibold,
                                    fallback: AppTypography.ui(size: 17, relativeTo: .headline, weight: .semibold)
                                ))
                            Text(row.meaning)
                                .font(AppTypography.content(for: row.meaning, size: 15, relativeTo: .subheadline))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if rows.count > 5 {
                        Text("And \(rows.count - 5) more…")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Destination") {
                    Picker("Existing deck", selection: $selectedDeckID) {
                        ForEach(store.flashcardDecks) { deck in
                            Text(deck.name)
                                .font(AppTypography.content(for: deck.name, size: 17, relativeTo: .body))
                                .tag(deck.id)
                        }
                    }
                    TextField("Or enter a new deck name", text: $newDeckName)
                        .font(JapaneseFont.font(
                            for: newDeckName,
                            size: 17,
                            weight: .regular,
                            fallback: AppTypography.ui(size: 17, relativeTo: .body)
                        ))
                }

                Section("Duplicates") {
                    Toggle("Update existing cards", isOn: $updateDuplicates)
                    Text(updateDuplicates ? "Existing meanings and examples will be replaced." : "Existing cards will be skipped.")
                        .font(AppTypography.ui(size: 13, relativeTo: .footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .dictionaryAccess(isPresented: $showDictionarySheet)
            .navigationTitle("Import Flashcards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { performImport() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func performImport() {
        var destinationID = selectedDeckID
        if !newDeckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let deck = store.createDeck(named: newDeckName) {
            destinationID = deck.id
        }
        let result = store.importCards(
            rows,
            into: destinationID,
            duplicatePolicy: updateDuplicates ? .update : .skip
        )
        var parts = ["Added \(result.added)"]
        if result.updated > 0 { parts.append("updated \(result.updated)") }
        if result.skipped > 0 { parts.append("skipped \(result.skipped)") }
        if excludedCardCount > 0 { parts.append("excluded \(excludedCardCount) over the length limit") }
        dismiss()
        onImport(parts.joined(separator: ", ") + ".")
    }
}

private struct FlashcardsTab: View {
    let deckID: UUID
    let cards: [Flashcard]
    @Binding var currentIndex: Int
    @Binding var isAnswerVisible: Bool
    @Binding var grades: [UUID: Bool]

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("flashcardReadingLocation") private var flashcardReadingLocationRaw = FlashcardReadingLocation.front.rawValue
    @AppStorage("flashcardShowPartOfSpeech") private var showPartOfSpeech = true
    @AppStorage("flashcardShowExample") private var showExample = true
    @AppStorage("flashcardShowExampleTranslation") private var showExampleTranslation = true
    @State private var loadedDetailWordID: UUID?
    @State private var resolvedWord: JishoWord?
    @State private var exampleSentence: ExampleSentence?
    @State private var orderedCards: [Flashcard] = []
    @State private var flashcardContentHeights: [FlashcardFlipSide: CGFloat] = [:]

    private let minimumCardHeight: CGFloat = 340
    private let flashcardChromeHeight: CGFloat = 120
    private let reviewChromeHeight: CGFloat = 172
    private let cardAnimation = Animation.spring(response: 0.38, dampingFraction: 0.9)

    init(
        deckID: UUID,
        cards: [Flashcard],
        currentIndex: Binding<Int>,
        isAnswerVisible: Binding<Bool>,
        grades: Binding<[UUID: Bool]>
    ) {
        self.deckID = deckID
        self.cards = cards
        _currentIndex = currentIndex
        _isAnswerVisible = isAnswerVisible
        _grades = grades
        _orderedCards = State(initialValue: cards)
    }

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

    private var currentPosition: Int {
        guard !orderedCards.isEmpty else { return 0 }
        return min(max(currentIndex, 0), orderedCards.count - 1)
    }

    private var currentCard: Flashcard? {
        guard orderedCards.indices.contains(currentPosition) else { return nil }
        return orderedCards[currentPosition]
    }

    private var isDeckFinished: Bool {
        !orderedCards.isEmpty && orderedCards.allSatisfy { grades[$0.id] != nil }
    }

    private var knewCount: Int {
        orderedCards.reduce(0) { $0 + ((grades[$1.id] == true) ? 1 : 0) }
    }

    private var progressDotRange: Range<Int> {
        let totalCount = orderedCards.count
        let visibleCount = min(totalCount, 8)
        guard visibleCount > 0 else { return 0..<0 }

        let centeredStart = currentPosition - (visibleCount / 2)
        let maxStart = max(totalCount - visibleCount, 0)
        let start = min(max(centeredStart, 0), maxStart)
        return start..<(start + visibleCount)
    }

    var body: some View {
        Group {
            if cards.isEmpty {
                emptyState
            } else if isDeckFinished {
                finishScreen
            } else if let card = currentCard {
                GeometryReader { proxy in
                    VStack(spacing: 18) {
                        progressRow

                        flashcard(
                            for: card,
                            maximumHeight: maximumCardHeight(in: proxy.size.height)
                        )
                        .onTapGesture {
                            toggleAnswer()
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(isAnswerVisible ? "Hide flashcard answer" : "Show flashcard answer")
                        .accessibilityAction {
                            toggleAnswer()
                        }

                        actionRow
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .task(id: isAnswerVisible ? card : nil) {
                    guard isAnswerVisible, loadedDetailWordID != card.id else { return }
                    await loadDetails(for: card)
                }
            }
        }
        .onAppear {
            currentIndex = FlashcardProgressStorage.currentIndex(for: deckID)
            syncDeckOrder()
            isAnswerVisible = false
        }
        .onChange(of: currentIndex) { newIndex in
            FlashcardProgressStorage.saveCurrentIndex(newIndex, for: deckID)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
            Text("Save words to make flashcards")
                .font(AppTypography.ui(size: 15, weight: .medium))
                .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var finishScreen: some View {
        let total = orderedCards.count
        let percent = total > 0 ? Int((Double(knewCount) / Double(total) * 100).rounded()) : 0

        return VStack(spacing: 22) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(AppTheme.heroFill(for: colorScheme))

            Text("Deck done!")
                .font(AppTypography.brand(size: 24, weight: .bold))
                .foregroundStyle(.primary)

            VStack(spacing: 12) {
                Text("You knew \(knewCount) / \(total)")
                    .font(AppTypography.ui(size: 17, weight: .semibold))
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
                    .font(AppTypography.ui(size: 13, weight: .semibold))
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
    }

    private var progressRow: some View {
        HStack(spacing: 10) {
            Label("\(currentPosition + 1) of \(orderedCards.count)", systemImage: "rectangle.stack.fill")
                .font(AppTypography.ui(size: 13, weight: .semibold))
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

            Button {
                shuffleCard()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(FlashcardIconButtonStyle(colorScheme: colorScheme))
            .disabled(cards.count < 2)
            .accessibilityLabel("Shuffle flashcards")
        }
        .padding(.horizontal, 4)
    }

    private func flashcard(for card: Flashcard, maximumHeight: CGFloat) -> some View {
        let height = cardHeight(maximumHeight: maximumHeight)

        return ZStack {
            flashcardFace(
                side: .front,
                title: "WORD",
                instruction: "Tap to reveal",
                height: height
            ) {
                promptContent(for: card)
            }
            .modifier(FlashcardFlipFaceModifier(rotation: isAnswerVisible ? 180 : 0, side: .front))

            flashcardFace(
                side: .back,
                title: "ANSWER",
                instruction: "Tap to hide",
                height: height
            ) {
                answerContent(for: card)
            }
            .modifier(FlashcardFlipFaceModifier(rotation: isAnswerVisible ? 0 : -180, side: .back))
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .animation(cardAnimation, value: height)
        .onPreferenceChange(FlashcardContentHeightPreferenceKey.self) { heights in
            updateFlashcardContentHeights(heights)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func flashcardFace<Content: View>(
        side: FlashcardFlipSide,
        title: String,
        instruction: String,
        height: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 18) {
            Text(title)
                .font(AppTypography.ui(size: 11, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(.secondary)

            ScrollView(.vertical) {
                content()
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: FlashcardContentHeightPreferenceKey.self,
                                value: [side: proxy.size.height]
                            )
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: max(height - flashcardChromeHeight, 190),
                        alignment: .center
                    )
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(!contentRequiresScrolling(side: side, cardHeight: height))

            Text(instruction)
                .font(AppTypography.ui(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryIconColor(for: colorScheme))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(cardMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(surfaceBorder, lineWidth: 1)
        }
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 18, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func maximumCardHeight(in availableHeight: CGFloat) -> CGFloat {
        max(minimumCardHeight, availableHeight - reviewChromeHeight)
    }

    private func cardHeight(maximumHeight: CGFloat) -> CGFloat {
        let side: FlashcardFlipSide = isAnswerVisible ? .back : .front
        let contentHeight = flashcardContentHeights[side] ?? 190
        let idealHeight = max(minimumCardHeight, contentHeight + flashcardChromeHeight)
        return min(idealHeight, maximumHeight)
    }

    private func contentRequiresScrolling(side: FlashcardFlipSide, cardHeight: CGFloat) -> Bool {
        let contentHeight = flashcardContentHeights[side] ?? 190
        return contentHeight + flashcardChromeHeight > cardHeight + 1
    }

    private func updateFlashcardContentHeights(_ heights: [FlashcardFlipSide: CGFloat]) {
        var updatedHeights = flashcardContentHeights

        for (side, height) in heights where height > 0 {
            if abs((updatedHeights[side] ?? 0) - height) > 0.5 {
                updatedHeights[side] = height
            }
        }

        if updatedHeights != flashcardContentHeights {
            flashcardContentHeights = updatedHeights
        }
    }

    private func toggleAnswer() {
        withAnimation(cardAnimation) {
            isAnswerVisible.toggle()
        }
    }

    private func promptContent(for card: Flashcard) -> some View {
        VStack(spacing: 10) {
            Text(card.word)
                .font(JapaneseFont.font(
                    for: card.word,
                    size: 38,
                    weight: .bold,
                    fallback: AppTypography.ui(size: 38, weight: .bold)
                ))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(3)

            if !card.reading.isEmpty {
                if showReadingOnFront {
                    readingText(card.reading)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 190)
    }

    private func answerContent(for card: Flashcard) -> some View {
        let meaning = primaryMeaning(for: card)

        return VStack(spacing: 16) {
            Text(meaning)
                .font(AppTypography.content(for: meaning, size: 24, weight: .semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !card.reading.isEmpty, showReadingOnBack {
                readingText(card.reading)
            }

            if showPartOfSpeech, let partOfSpeech = primaryPartOfSpeech(for: card) {
                Text(partOfSpeech)
                    .font(AppTypography.content(for: partOfSpeech, size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                    .multilineTextAlignment(.center)
            }

            if showExample, let exampleSentence = exampleSentence(for: card) {
                VStack(spacing: 8) {
                    FuriganaSentenceText(
                        text: exampleSentence.japanese,
                        tokens: exampleSentence.furiganaTokens,
                        baseFont: JapaneseFont.font(size: 16, weight: .semibold),
                        readingFont: JapaneseFont.font(size: 9, weight: .semibold),
                        readingColor: colorScheme == .dark
                            ? Color.brandHighlight.opacity(0.90)
                            : Color.brandPrimary.opacity(0.68),
                        alignment: .center
                    )

                    if showExampleTranslation {
                        Text(exampleSentence.english)
                            .font(AppTypography.ui(size: 13, weight: .medium))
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
            .font(JapaneseFont.font(size: 18, weight: .semibold))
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
            .disabled(orderedCards.count < 2)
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

    private func resolvedWord(for card: Flashcard) -> JishoWord? {
        loadedDetailWordID == card.id ? resolvedWord : nil
    }

    private func exampleSentence(for card: Flashcard) -> ExampleSentence? {
        loadedDetailWordID == card.id ? exampleSentence : nil
    }

    private func primaryPartOfSpeech(for card: Flashcard) -> String? {
        if shouldUseGeneratedDetail(for: card, resolved: resolvedWord(for: card)) {
            return nil
        }

        return resolvedWord(for: card)?.senses.first?.partsOfSpeech.first
    }

    private func primaryMeaning(for card: Flashcard) -> String {
        if shouldUseGeneratedDetail(for: card, resolved: resolvedWord(for: card)) {
            return card.meaning.isEmpty ? "No meaning saved" : card.meaning
        }

        if let definition = resolvedWord(for: card)?.senses.first?.definitions.first, !definition.isEmpty {
            return definition
        }
        return card.meaning.isEmpty ? "No meaning saved" : card.meaning
    }

    private func shouldUseGeneratedDetail(for card: Flashcard, resolved: JishoWord?) -> Bool {
        VocabularyDetailContext(
            word: card.word,
            reading: card.reading,
            meaning: card.meaning
        )
        .shouldUseGeneratedDetail(resolvedWord: resolved)
    }

    private func moveBackward() {
        guard !orderedCards.isEmpty else { return }
        let nextIndex = (currentPosition - 1 + orderedCards.count) % orderedCards.count

        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            isAnswerVisible = false
            grades[orderedCards[nextIndex].id] = nil
            currentIndex = nextIndex
        }
    }

    private func gradeCurrent(knew: Bool) {
        guard orderedCards.indices.contains(currentPosition) else { return }
        grades[orderedCards[currentPosition].id] = knew

        guard !isDeckFinished else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                isAnswerVisible = false
            }
            return
        }
        advanceToNextUngraded()
    }

    private func advanceToNextUngraded() {
        guard !orderedCards.isEmpty else { return }

        for offset in 1...orderedCards.count {
            let idx = (currentPosition + offset) % orderedCards.count
            if grades[orderedCards[idx].id] == nil {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
                    isAnswerVisible = false
                    currentIndex = idx
                }
                return
            }
        }
    }

    private func studyAgain() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            resetForNextRound()
        }
    }

    /// Reshuffles this deck, clears only this deck's grades, and returns to the first card.
    private func resetForNextRound() {
        let shuffledIDs = cards.map(\.id).shuffled()
        saveDeckOrderIDs(shuffledIDs)
        grades = FlashcardGradeStorage.removingGrades(
            for: Set(cards.map(\.id)),
            from: grades
        )
        currentIndex = 0
        isAnswerVisible = false
    }

    private func shuffleCard() {
        guard cards.count > 1 else { return }

        let currentID = currentCard?.id
        var shuffledIDs = cards.map(\.id).shuffled()
        if shuffledIDs.first == currentID, let first = shuffledIDs.first {
            shuffledIDs.removeFirst()
            shuffledIDs.append(first)
        }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) {
            saveDeckOrderIDs(shuffledIDs)
            isAnswerVisible = false
            currentIndex = 0
        }
    }

    private func syncDeckOrder() {
        let storedIDs = UserDefaults.standard.string(forKey: deckOrderStorageKey)?
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) } ?? []
        let validIDs = Set(cards.map(\.id))
        let preservedIDs = storedIDs.filter { validIDs.contains($0) }
        let preservedIDSet = Set(preservedIDs)
        let addedIDs = cards.map(\.id).filter { !preservedIDSet.contains($0) }
        let orderIDs = preservedIDs + addedIDs

        applyDeckOrder(orderIDs)
        persistDeckOrderIDs(orderIDs)

        guard !orderIDs.isEmpty else {
            currentIndex = 0
            isAnswerVisible = false
            return
        }

        if currentIndex >= orderIDs.count {
            currentIndex = orderIDs.count - 1
            isAnswerVisible = false
        }
    }

    private func saveDeckOrderIDs(_ ids: [UUID]) {
        applyDeckOrder(ids)
        persistDeckOrderIDs(ids)
    }

    private func applyDeckOrder(_ ids: [UUID]) {
        let cardsByID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        let reordered = ids.compactMap { cardsByID[$0] }
        if orderedCards != reordered {
            orderedCards = reordered
        }
    }

    private func persistDeckOrderIDs(_ ids: [UUID]) {
        let newValue = ids.map(\.uuidString).joined(separator: ",")
        if UserDefaults.standard.string(forKey: deckOrderStorageKey) != newValue {
            UserDefaults.standard.set(newValue, forKey: deckOrderStorageKey)
        }
    }

    private var deckOrderStorageKey: String {
        "favoritesFlashcardDeckOrderIDs.\(deckID.uuidString)"
    }

    private struct LoadedDetails: Sendable {
        let resolvedWord: JishoWord?
        let exampleSentence: ExampleSentence?
    }

    private func loadDetails(for card: Flashcard) async {
        loadedDetailWordID = nil
        resolvedWord = nil
        exampleSentence = nil

        let details = await Task.detached(priority: .userInitiated) {
            let database = DictionaryDatabase.shared
            let resolved = database.resolve(card.word) ?? database.resolve(card.reading)
            let usesGeneratedDetail = VocabularyDetailContext(
                word: card.word,
                reading: card.reading,
                meaning: card.meaning
            )
            .shouldUseGeneratedDetail(resolvedWord: resolved)
            let displayWord = usesGeneratedDetail ? nil : resolved

            let sentence: ExampleSentence?
            if let importedExample = card.example {
                sentence = ExampleSentence(
                    japanese: importedExample,
                    english: card.exampleTranslation ?? "",
                    generatingFuriganaWith: database.furiganaReading
                )
            } else if let displayWord {
                sentence = database.exampleSentences(for: displayWord, limit: 1).first
            } else {
                sentence = database.exampleSentences(for: card.word, limit: 1).first
            }
            return LoadedDetails(resolvedWord: displayWord, exampleSentence: sentence)
        }.value

        guard !Task.isCancelled, currentCard?.id == card.id else { return }
        loadedDetailWordID = card.id
        resolvedWord = details.resolvedWord
        exampleSentence = details.exampleSentence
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

    static func removingGrades(for cardIDs: Set<UUID>, from grades: [UUID: Bool]) -> [UUID: Bool] {
        grades.filter { !cardIDs.contains($0.key) }
    }

    static func isDeckFinished(wordIDs: [UUID], grades: [UUID: Bool]) -> Bool {
        !wordIDs.isEmpty && wordIDs.allSatisfy { grades[$0] != nil }
    }
}

enum FlashcardProgressStorage {
    static func currentIndex(for deckID: UUID, defaults: UserDefaults = .standard) -> Int {
        max(defaults.integer(forKey: storageKey(for: deckID)), 0)
    }

    static func saveCurrentIndex(
        _ index: Int,
        for deckID: UUID,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(max(index, 0), forKey: storageKey(for: deckID))
    }

    private static func storageKey(for deckID: UUID) -> String {
        "favoritesFlashcardCurrentIndex.\(deckID.uuidString)"
    }
}

private enum FlashcardFlipSide: Hashable {
    case front
    case back
}

private struct FlashcardContentHeightPreferenceKey: PreferenceKey {
    static var defaultValue: [FlashcardFlipSide: CGFloat] = [:]

    static func reduce(
        value: inout [FlashcardFlipSide: CGFloat],
        nextValue: () -> [FlashcardFlipSide: CGFloat]
    ) {
        for (side, height) in nextValue() {
            value[side] = max(value[side] ?? 0, height)
        }
    }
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
            .allowsHitTesting(isVisible)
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
            .font(AppTypography.ui(size: 15, weight: .semibold))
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
            .font(AppTypography.ui(size: 15, weight: .semibold))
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
                    .font(JapaneseFont.font(
                        for: translation.sourceText,
                        size: 14,
                    weight: .regular,
                        fallback: AppTypography.ui(size: 14, weight: .regular)
                    ))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(metadataLabel)
                    .font(AppTypography.ui(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                    .lineLimit(1)

                if !isExpanded {
                    Text(japanesePreview)
                        .font(JapaneseFont.font(size: 13, weight: .regular))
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
                                .font(AppTypography.ui(size: 14, weight: .semibold))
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
        .shadow(color: AppTheme.surfaceShadow(for: colorScheme).opacity(0.55), radius: 12, y: 5)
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
                    .font(AppTypography.ui(size: 11, weight: .semibold))
                    .tracking(1.3)
                    .foregroundColor(.secondary)

                Text(section.kind.displayTitle)
                    .font(AppTypography.ui(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
            }

            if section.kind == .vocabulary {
                vocabularyList(from: section.content)
            } else if section.kind == .japanese {
                FuriganaSentenceText(
                    text: section.content,
                    baseFont: section.kind.bodyFont,
                    readingFont: JapaneseFont.font(size: 10, weight: .semibold),
                    readingColor: colorScheme == .dark
                        ? Color.brandHighlight.opacity(0.90)
                        : Color.brandPrimary.opacity(0.68)
                )
            } else {
                Text(section.content)
                    .font(AppTypography.content(for: section.content, size: 17, relativeTo: .body))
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
                    .font(JapaneseFont.font(
                        for: parsed.word,
                        size: 16,
                    weight: .bold,
                        fallback: AppTypography.ui(size: 16, weight: .bold)
                    ))
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                if !parsed.reading.isEmpty {
                    Text(parsed.reading)
                        .font(JapaneseFont.font(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            if !parsed.meaning.isEmpty {
                Text(parsed.meaning)
                    .font(AppTypography.content(for: parsed.meaning, size: 13, weight: .medium))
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

#if DEBUG
#Preview {
    FavoritesView()
        .preferredColorScheme(.dark)
}
#endif
