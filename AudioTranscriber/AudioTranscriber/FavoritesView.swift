import SwiftUI
import UniformTypeIdentifiers

struct FavoritesView: View {
    var onSelectTranslation: ((SavedTranslation) -> Void)? = nil

    @StateObject private var store = FavoritesStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    var body: some View {
        NavigationView {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        KotobaPageHeader("Favorites") {
                            Button("Done") { dismiss() }
                                .buttonStyle(.kotobaTertiary)
                        }

                        KotobaSegmentedChoice(
                            options: [(0, "Sentences"), (1, "Words"), (2, "Flashcards")],
                            selection: $selectedTab
                        )
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Saved content")

                        if let error = store.storageError {
                            KotobaCallout(icon: .alert, tone: .danger) {
                                Text(error)
                                    .kotobaFont(.listPreview)
                                    .foregroundStyle(KotobaTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .kotobaPageInsets()
                    .padding(.top, 16)
                    .padding(.bottom, 8)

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
                .frame(maxHeight: .infinity, alignment: .top)
                // Flashcard study keeps its grading controls at the bottom without a lookup bar.
                .dictionaryAccess(isPresented: $showDictionarySheet, showsButton: selectedTab != 2)
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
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
                .animation(KotobaMotion.move(reduceMotion), value: wordDetailPresentationOffset)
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
        .kotobaFont(.body)
    }

    // MARK: - Sentences Tab

    private var sentencesTab: some View {
        Group {
            if store.translations.isEmpty {
                emptyState(
                    icon: .heart,
                    title: "No saved sentences yet",
                    message: "After you translate a phrase, choose Save below the Japanese to keep it here."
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
                        .listRowBackground(KotobaTheme.canvas)
                        .listRowSeparatorTint(KotobaTheme.separator)
                        .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                store.removeTranslation(translation)
                            } label: {
                                Label("Remove", menuIcon: .trash)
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
                    icon: .wordBook,
                    title: "No saved words yet",
                    message: "Save a word from Key vocabulary or from a dictionary entry to build your list."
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
                        .buttonStyle(KotobaPressStyle())
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Opens word details")
                        .listRowBackground(KotobaTheme.canvas)
                        .listRowSeparatorTint(KotobaTheme.separator)
                        .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                store.removeWord(savedWord)
                            } label: {
                                Label("Remove", menuIcon: .trash)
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
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(savedWord.word)
                    .kotobaFont(.listTitle, weight: .semibold)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if !savedWord.reading.isEmpty && savedWord.reading != savedWord.word {
                    Text(savedWord.reading)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !savedWord.meaning.isEmpty {
                    Text(savedWord.meaning)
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

    private func presentWordDetail(for savedWord: SavedWord) {
        selectedWord = savedWord.word
        selectedReading = savedWord.reading
        selectedWordDetailContext = VocabularyDetailContext(
            word: savedWord.word,
            reading: savedWord.reading,
            meaning: savedWord.meaning
        )
        selectedWordData = DictionaryDatabase.shared.resolve(savedWord.word) ?? DictionaryDatabase.shared.resolve(savedWord.reading)
        wordDetailPresentationOffset = reduceMotion ? 0 : UIScreen.main.bounds.width
        showWordDetail = true
        withKotobaAnimation(KotobaMotion.move(reduceMotion)) {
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

    private func emptyState(icon: KotobaIcon, title: String, message: String) -> some View {
        ScrollView {
            KotobaEmptyState(icon: icon, title: title, message: message, mascot: .sleep) {
                Button("Back to translation") {
                    dismiss()
                }
                .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.top, 16)
        }
    }
}

// MARK: - Flashcards

private struct FlashcardDecksTab: View {
    @ObservedObject var store: FavoritesStore
    @Binding var currentIndex: Int
    @Binding var isAnswerVisible: Bool
    @Binding var grades: [UUID: Bool]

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
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            decksBackButton.fixedSize()
                            deckTitle(deck.name)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            decksBackButton
                            deckTitle(deck.name)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .kotobaPageInsets()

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
        }
        .alert("Import Complete", isPresented: Binding(
            get: { importSummary != nil },
            set: { if !$0 { importSummary = nil } }
        )) {
            Button("OK", role: .cancel) { importSummary = nil }
        } message: {
            let summary = importSummary ?? ""
            Text(summary)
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

    private var decksBackButton: some View {
        KotobaBackButton(title: "Decks") {
            selectedDeckID = nil
            isAnswerVisible = false
        }
        .padding(.leading, -8)
    }

    private func deckTitle(_ name: String) -> some View {
        Text(name)
            .kotobaFont(.listTitle, weight: .semibold)
            .foregroundStyle(KotobaTheme.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private var deckList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Decks")
                        .kotobaFont(.sectionHeading)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Choose a deck to practice")
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                }
                Spacer(minLength: 8)
                Button {
                    showFileImporter = true
                } label: {
                    Label("Import", icon: .importFile)
                }
                .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
                .accessibilityLabel("Import flashcards")
                .accessibilityHint("Choose a UTF-8 CSV or TSV file. You can review the cards before anything is added.")
            }
            .kotobaPageInsets()
            .padding(.top, 8)

            if store.flashcardDecks.isEmpty {
                ScrollView {
                    KotobaEmptyState(
                        icon: .cards,
                        title: "No decks yet",
                        message: "Save words to build the Saved Words deck, or import a CSV or TSV file."
                    )
                    .kotobaPageInsets()
                    .padding(.top, 16)
                }
            } else {
                List {
                    ForEach(store.flashcardDecks) { deck in
                        let isSavedWordsDeck = deck.id == FavoritesStore.savedWordsDeckID
                        Button {
                            isAnswerVisible = false
                            selectedDeckID = deck.id
                        } label: {
                            HStack(alignment: .center, spacing: 14) {
                                KotobaSymbol(isSavedWordsDeck ? .heart : .cards, size: 18)
                                    .foregroundStyle(KotobaTheme.textSecondary)
                                    .frame(minWidth: 24)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(deck.name)
                                        .kotobaFont(.listTitle, weight: .semibold)
                                        .foregroundStyle(KotobaTheme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 8) {
                                        Text("\(deck.cards.count) card\(deck.cards.count == 1 ? "" : "s")")
                                            .kotobaFont(.meta)
                                            .monospacedDigit()
                                            .foregroundStyle(KotobaTheme.textSecondary)
                                        if isSavedWordsDeck {
                                            KotobaTag(text: "Built-in")
                                        }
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
                        .accessibilityElement(children: .combine)
                        .accessibilityHint(isSavedWordsDeck ? "Built-in deck of your saved words. Opens practice." : "Opens practice")
                        .listRowBackground(KotobaTheme.canvas)
                        .listRowSeparatorTint(KotobaTheme.separator)
                        .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !isSavedWordsDeck {
                                Button(role: .destructive) { deckPendingDeletion = deck } label: {
                                    Label("Delete Deck", menuIcon: .trash)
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
    @FocusState private var isNewDeckNameFocused: Bool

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

    private var destinationName: String {
        let trimmed = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return "New deck “\(trimmed)”" }
        return store.flashcardDecks.first { $0.id == selectedDeckID }?.name ?? "Selected deck"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        KotobaSectionHeading("\(rows.count) card\(rows.count == 1 ? "" : "s") ready to import")
                        if excludedCardCount > 0 {
                            Text("\(excludedCardCount) card\(excludedCardCount == 1 ? " is" : "s are") excluded because an example is over the length limit.")
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.warningText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { index, row in
                                if index > 0 { KotobaSeparator() }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.word)
                                        .kotobaFont(.listTitle, weight: .semibold)
                                        .foregroundStyle(KotobaTheme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(row.meaning)
                                        .kotobaFont(.listPreview)
                                        .foregroundStyle(KotobaTheme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, 10)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        if rows.count > 5 {
                            Text("And \(rows.count - 5) more")
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        KotobaSectionHeading("Destination")

                        HStack(alignment: .center, spacing: 12) {
                            Text("Existing deck")
                                .kotobaFont(.property)
                                .foregroundStyle(KotobaTheme.textSecondary)
                            Spacer(minLength: 8)
                            Picker("Existing deck", selection: $selectedDeckID) {
                                ForEach(store.flashcardDecks) { deck in
                                    Text(deck.name).tag(deck.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .disabled(!newDeckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .frame(minHeight: 44)

                        VStack(alignment: .leading, spacing: 6) {
                            KotobaFieldLabel("Or create a new deck")
                            TextField("New deck name", text: $newDeckName, prompt: kotobaPrompt("New deck name"))
                                .kotobaFont(.body)
                                .focused($isNewDeckNameFocused)
                                .submitLabel(.done)
                                .kotobaField(focused: isNewDeckNameFocused)
                        }

                        Text("Cards will go to: \(destinationName)")
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        KotobaSectionHeading("Duplicates")
                        Toggle(isOn: $updateDuplicates) {
                            Text("Update existing cards")
                                .kotobaFont(.body)
                                .foregroundStyle(KotobaTheme.textPrimary)
                        }
                        .frame(minHeight: 44)
                        Text(updateDuplicates
                             ? "Cards that already exist will have their meanings and examples replaced."
                             : "Cards that already exist will be skipped and stay unchanged.")
                            .kotobaFont(.meta)
                            .foregroundStyle(updateDuplicates ? KotobaTheme.warningText : KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("Nothing is added until you tap Import.")
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                }
                .kotobaReadingWidth()
                .kotobaPageInsets()
                .padding(.vertical, 16)
            }
            .background(KotobaTheme.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Import Flashcards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { performImport() }
                        .fontWeight(.semibold)
                        .disabled(rows.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("flashcardReadingLocation") private var flashcardReadingLocationRaw = FlashcardReadingLocation.front.rawValue
    @AppStorage("flashcardShowPartOfSpeech") private var showPartOfSpeech = true
    @AppStorage("flashcardShowExample") private var showExample = true
    @AppStorage("flashcardShowExampleTranslation") private var showExampleTranslation = true
    @State private var loadedDetailWordID: UUID?
    @State private var resolvedWord: JishoWord?
    @State private var exampleSentence: ExampleSentence?
    @State private var orderedCards: [Flashcard] = []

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

    private var gradedCount: Int {
        orderedCards.reduce(0) { $0 + (grades[$1.id] != nil ? 1 : 0) }
    }

    var body: some View {
        Group {
            if cards.isEmpty {
                emptyState
            } else if isDeckFinished {
                finishScreen
            } else if let card = currentCard, dynamicTypeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 16) {
                        progressRow
                        flashcard(for: card)
                        actionRow
                    }
                    .kotobaReadingWidth()
                    .kotobaPageInsets()
                    .padding(.vertical, 8)
                }
                .task(id: isAnswerVisible ? card : nil) {
                    guard isAnswerVisible, loadedDetailWordID != card.id else { return }
                    await loadDetails(for: card)
                }
            } else if let card = currentCard {
                VStack(spacing: 12) {
                    progressRow
                        .kotobaPageInsets()

                    ScrollView {
                        flashcard(for: card)
                            .kotobaReadingWidth()
                            .kotobaPageInsets()
                            .padding(.vertical, 4)
                    }

                    VStack(spacing: 0) {
                        KotobaSeparator()
                        actionRow
                            .kotobaReadingWidth()
                            .kotobaPageInsets()
                            .padding(.top, 12)
                            .padding(.bottom, 8)
                    }
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
        ScrollView {
            KotobaEmptyState(
                icon: .cards,
                title: "No cards in this deck",
                message: "Save words from translations or the dictionary, or import a CSV or TSV file into this deck."
            )
            .kotobaPageInsets()
            .padding(.top, 16)
        }
    }

    private var finishScreen: some View {
        let total = orderedCards.count
        let fraction = total > 0 ? Double(knewCount) / Double(total) : 0
        let percent = Int((fraction * 100).rounded())

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if total > 0, knewCount == total {
                    KotobaMascot(
                        pose: .perfect,
                        size: 120,
                        accessibilityLabel: "Kotoba’s octopus holds up a hanamaru, the perfect-score mark"
                    )
                    .kotobaMascotEntrance()
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        KotobaSymbol(.checkCircle, size: 20)
                            .foregroundStyle(KotobaTheme.successText)
                        Text("Deck complete")
                            .kotobaFont(.detailTitle)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                    }

                    Text("You knew \(knewCount) of \(total) cards (\(percent)%).")
                        .kotobaFont(.body)
                        .monospacedDigit()
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                StudyProgressBar(fraction: fraction)
                    .accessibilityHidden(true)

                Button {
                    studyAgain()
                } label: {
                    Label("Study again", icon: .restart)
                }
                .buttonStyle(.kotobaPrimary)
                .accessibilityHint("Shuffles this deck and clears this round’s answers")
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.top, 24)
        }
    }

    private var progressRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Card \(currentPosition + 1) of \(orderedCards.count)")
                    .kotobaFont(.control)
                    .monospacedDigit()
                    .foregroundStyle(KotobaTheme.textPrimary)

                StudyProgressBar(fraction: orderedCards.isEmpty ? 0 : Double(gradedCount) / Double(orderedCards.count))
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue("\(gradedCount) answered")

            KotobaIconButton(icon: .shuffle, label: "Shuffle flashcards") {
                shuffleCard()
            }
            .disabled(cards.count < 2)
            .opacity(cards.count < 2 ? 0.5 : 1)
        }
    }

    private func flashcard(for card: Flashcard) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(isAnswerVisible ? "Answer" : "Word")
                    .kotobaFont(.tag)
                    .foregroundStyle(KotobaTheme.textSecondary)
                Spacer()
                Text(isAnswerVisible ? "Tap to hide" : "Tap to reveal")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
            .accessibilityHidden(true)

            Group {
                if isAnswerVisible {
                    answerContent(for: card)
                        .transition(.opacity)
                } else {
                    promptContent(for: card)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(KotobaTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous)
                .strokeBorder(KotobaTheme.separator)
        }
        .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
        .onTapGesture {
            toggleAnswer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isAnswerVisible ? "Answer shown" : "Answer hidden")
        .accessibilityHint(isAnswerVisible ? "Double tap to hide the answer" : "Double tap to reveal the answer")
        .accessibilityAction(named: isAnswerVisible ? "Hide answer" : "Reveal answer") {
            toggleAnswer()
        }
    }

    private func toggleAnswer() {
        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
            isAnswerVisible.toggle()
        }
    }

    private func promptContent(for card: Flashcard) -> some View {
        VStack(spacing: 10) {
            Text(card.word)
                .kotobaFont(KotobaTextStyle.studyCharacter.size(40), weight: .semibold)
                .foregroundStyle(KotobaTheme.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !card.reading.isEmpty, showReadingOnFront {
                readingText(card.reading)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func answerContent(for card: Flashcard) -> some View {
        let meaning = primaryMeaning(for: card)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 6) {
                Text(card.word)
                    .kotobaFont(.learning)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .multilineTextAlignment(.center)

                if !card.reading.isEmpty, showReadingOnBack {
                    readingText(card.reading)
                }

                Text(meaning)
                    .kotobaFont(.detailTitle)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if showPartOfSpeech, let partOfSpeech = primaryPartOfSpeech(for: card) {
                    Text(partOfSpeech)
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)

            if showExample, let exampleSentence = exampleSentence(for: card) {
                VStack(alignment: .leading, spacing: 6) {
                    KotobaSeparator()
                        .padding(.bottom, 6)

                    Text("Example")
                        .kotobaFont(.tag)
                        .foregroundStyle(KotobaTheme.textSecondary)

                    FuriganaSentenceText(
                        text: exampleSentence.japanese,
                        tokens: exampleSentence.furiganaTokens,
                        baseStyle: KotobaTextStyle.body.weight(.medium),
                        rubyStyle: .ruby
                    )

                    if showExampleTranslation {
                        Text(exampleSentence.english)
                            .kotobaFont(.listPreview)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func readingText(_ reading: String) -> some View {
        Text(reading)
            .kotobaFont(.learning, weight: .regular)
            .foregroundStyle(KotobaTheme.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var actionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                backButton
                gradeButton(knew: false)
                gradeButton(knew: true)
            }

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    gradeButton(knew: false)
                    gradeButton(knew: true)
                }
                backButton
            }

            VStack(spacing: 8) {
                gradeButton(knew: false)
                gradeButton(knew: true)
                backButton
            }
        }
    }

    private var backButton: some View {
        Button {
            moveBackward()
        } label: {
            KotobaSymbol(.chevronLeft, size: 18)
                .frame(minWidth: 20)
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 48))
        .disabled(orderedCards.count < 2)
        .accessibilityLabel("Previous card")
    }

    private func gradeButton(knew: Bool) -> some View {
        Button {
            gradeCurrent(knew: knew)
        } label: {
            HStack(spacing: 6) {
                KotobaSymbol(knew ? .check : .close, size: 16)
                    .foregroundStyle(knew ? KotobaTheme.successText : KotobaTheme.dangerText)
                Text(knew ? "Knew it" : "Didn’t know")
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: true, minHeight: 48))
        .accessibilityLabel(knew ? "Knew it" : "Didn’t know")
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

        return resolvedWord(for: card)?.senses.first?.displayPartsOfSpeech.first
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

        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
            isAnswerVisible = false
            grades[orderedCards[nextIndex].id] = nil
            currentIndex = nextIndex
        }
    }

    private func gradeCurrent(knew: Bool) {
        guard orderedCards.indices.contains(currentPosition) else { return }
        grades[orderedCards[currentPosition].id] = knew

        guard !isDeckFinished else {
            withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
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
                withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
                    isAnswerVisible = false
                    currentIndex = idx
                }
                return
            }
        }
    }

    private func studyAgain() {
        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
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
        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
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

/// A thin neutral progress track for study progress.
private struct StudyProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(KotobaTheme.surfaceSelected)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(KotobaTheme.textPrimary)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Sentence Row

private struct SentenceCardRow: View {
    let translation: SavedTranslation
    @Binding var expandedId: UUID?
    let onOpenInTranslator: (() -> Void)?

    private var isExpanded: Bool { expandedId == translation.id }
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withKotobaAnimation(KotobaMotion.expand(reduceMotion)) {
                    expandedId = isExpanded ? nil : translation.id
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(translation.sourceText)
                            .kotobaFont(.listTitle, script: KotobaScript.forSourceLanguage(translation.sourceLanguage))
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if !isExpanded {
                            Text(japanesePreview)
                                .kotobaFont(.listPreview)
                                .foregroundStyle(KotobaTheme.textSecondary)
                                .lineLimit(2)
                        }

                        Text(metadataLabel)
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    KotobaSymbol(isExpanded ? .chevronUp : .chevronDown, size: 16)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .padding(.top, 2)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(KotobaPressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides the saved translation" : "Shows the saved translation")

            if isExpanded {
                VStack(alignment: .leading, spacing: 20) {
                    if let onOpenInTranslator {
                        Button(action: onOpenInTranslator) {
                            KotobaLinkLabel(title: "Open in translator", icon: .restore)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Restores this phrase, language, and context on the home screen")
                    }

                    ForEach(filteredSections) { section in
                        sectionView(for: section)
                    }
                }
                .padding(.bottom, 16)
                .transition(.opacity)
            }
        }
    }

    private func sectionView(for section: TranslationSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(section.kind.displayTitle)
                .kotobaFont(.control, weight: .semibold)
                .foregroundStyle(KotobaTheme.textSecondary)
                .accessibilityAddTraits(.isHeader)

            if section.kind == .vocabulary {
                vocabularyList(from: section.content)
            } else if section.kind == .japanese {
                FuriganaSentenceText(
                    text: section.content,
                    baseStyle: KotobaTextStyle.learning.size(20),
                    rubyStyle: .ruby
                )
            } else {
                Text(section.content)
                    .kotobaFont(section.kind.bodyStyle)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private func vocabularyList(from content: String) -> some View {
        let entries = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if index > 0 {
                    KotobaSeparator()
                }
                vocabularyRow(entry)
            }
        }
    }

    private func vocabularyRow(_ entry: String) -> some View {
        let parsed = parseVocabEntry(entry)

        return VStack(alignment: .leading, spacing: 2) {
            Text(parsed.word)
                .kotobaFont(.listTitle, weight: .semibold)
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if !parsed.reading.isEmpty {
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
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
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
