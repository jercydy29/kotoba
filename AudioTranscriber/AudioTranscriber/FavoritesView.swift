import SwiftUI
import UniformTypeIdentifiers

struct FavoritesView: View {
    var onSelectTranslation: ((SavedTranslation) -> Void)? = nil
    /// Set when Favorites fills the translator's column on a wide window instead of a sheet.
    var onClose: (() -> Void)? = nil
    /// Set when the dictionary column is beside Favorites: a saved word opens there and the list stays in view.
    var onOpenWord: ((DictionaryWordRequest) -> Void)? = nil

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
    @State private var pageSlideDistance: CGFloat = 0
    @AppStorage("favoritesFlashcardCurrentIndex") private var currentFlashcardIndex = 0
    @AppStorage("favoritesFlashcardGrades") private var flashcardGradesStorage = ""
    @State private var flashcardGrades: [UUID: Bool] = [:]
    @State private var isFlashcardAnswerVisible = false
    @State private var showDictionarySheet = false
    @Environment(\.kotobaTopEdgeInset) private var topEdgeInset
    @Environment(\.kotobaIgnoredKeyboardRegions) private var ignoredKeyboardRegions

    var body: some View {
        NavigationView {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 12) {
                        KotobaPageHeader("Favorites") {
                            Button("Done") { close() }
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
                    .padding(.top, 16 + topEdgeInset)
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
            .ignoresSafeArea(ignoredKeyboardRegions, edges: .bottom)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onPageSlideDistanceChange { pageSlideDistance = $0 }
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
                                    close()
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

    private func close() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    private func presentWordDetail(for savedWord: SavedWord) {
        let context = VocabularyDetailContext(
            word: savedWord.word,
            reading: savedWord.reading,
            meaning: savedWord.meaning
        )
        let wordData = DictionaryDatabase.shared.resolve(savedWord.word) ?? DictionaryDatabase.shared.resolve(savedWord.reading)

        if let onOpenWord {
            onOpenWord(DictionaryWordRequest(
                word: savedWord.word,
                reading: savedWord.reading,
                prefetchedWord: wordData,
                vocabularyContext: context
            ))
            return
        }

        selectedWord = savedWord.word
        selectedReading = savedWord.reading
        selectedWordDetailContext = context
        selectedWordData = wordData
        wordDetailPresentationOffset = reduceMotion ? 0 : pageSlideDistance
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
                    close()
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
    /// The sheet opens from the loaded table itself, so it can never open without one. A
    /// separate flag could open it empty, which showed a blank white sheet.
    @State private var importItem: ImportItem?
    @State private var isReadingImport = false
    @State private var importError: String?
    @State private var importTask: Task<Void, Never>?
    @State private var importSummary: String?
    @State private var deckPendingDeletion: FlashcardDeck?
    @State private var deckNamePrompt: DeckNamePrompt?
    @State private var deckNameDraft = ""
    @State private var cardEditorTarget: FlashcardEditorTarget?

    /// One name alert serves both creating and renaming a deck.
    private enum DeckNamePrompt: Equatable {
        case create
        case rename(FlashcardDeck)
    }

    private var selectedDeck: FlashcardDeck? {
        guard let selectedDeckID else { return nil }
        return store.flashcardDecks.first { $0.id == selectedDeckID }
    }

    var body: some View {
        Group {
            if let deck = selectedDeck {
                let isEditable = store.isEditableDeck(deck.id)
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            decksBackButton.fixedSize()
                            deckTitle(deck.name)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            if isEditable { addCardButton(for: deck) }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                decksBackButton
                                Spacer(minLength: 8)
                                if isEditable { addCardButton(for: deck) }
                            }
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
                        grades: $grades,
                        onAddCard: isEditable ? { cardEditorTarget = .add(deckID: deck.id) } : nil,
                        onEditCard: isEditable ? { card in cardEditorTarget = .edit(deckID: deck.id, card: card) } : nil
                    )
                    .id(deck.id)
                }
            } else {
                deckList
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: Self.importableTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        .onDisappear {
            importTask?.cancel()
            isReadingImport = false
        }
        .sheet(item: $importItem) { item in
            FlashcardImportSheet(
                table: item.table,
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
        .alert(deckNamePrompt == .create ? "New Deck" : "Rename Deck", isPresented: Binding(
            get: { deckNamePrompt != nil },
            set: { if !$0 { deckNamePrompt = nil } }
        )) {
            TextField("Deck name", text: $deckNameDraft)
            Button(deckNamePrompt == .create ? "Create" : "Rename") {
                commitDeckName()
            }
            .disabled(deckNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) { deckNamePrompt = nil }
        } message: {
            Text(deckNamePrompt == .create ? "You can add cards by hand or import a file." : "")
        }
        .sheet(item: $cardEditorTarget) { target in
            FlashcardEditorSheet(store: store, target: target)
        }
    }

    private func addCardButton(for deck: FlashcardDeck) -> some View {
        KotobaIconButton(icon: .plus, label: "Add card") {
            cardEditorTarget = .add(deckID: deck.id)
        }
    }

    private func presentDeckNamePrompt(_ prompt: DeckNamePrompt) {
        if case .rename(let deck) = prompt {
            deckNameDraft = deck.name
        } else {
            deckNameDraft = ""
        }
        deckNamePrompt = prompt
    }

    private func commitDeckName() {
        switch deckNamePrompt {
        case .create:
            if let deck = store.createDeck(named: deckNameDraft) {
                isAnswerVisible = false
                selectedDeckID = deck.id
            }
        case .rename(let deck):
            store.renameDeck(deck, to: deckNameDraft)
        case nil:
            break
        }
        deckNamePrompt = nil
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
            // The subtitle sits on its own line. Beside the buttons, its wrapping and the
            // buttons' ViewThatFits sized each other, and returning from a deck could leave
            // that layout re-measuring forever, freezing the app.
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 12) {
                    Text("Decks")
                        .kotobaFont(.sectionHeading)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize()
                    Spacer(minLength: 8)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { deckListActions }
                        VStack(alignment: .trailing, spacing: 8) { deckListActions }
                    }
                }
                Text("Choose a deck to practice")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .kotobaPageInsets()
            .padding(.top, 8)

            if store.flashcardDecks.isEmpty {
                ScrollView {
                    KotobaEmptyState(
                        icon: .cards,
                        title: "No decks yet",
                        message: "Save words to build the Saved Words deck, create a deck and add cards, or import from Anki, Quizlet, or a spreadsheet."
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
                                Button { presentDeckNamePrompt(.rename(deck)) } label: {
                                    Label("Rename", menuIcon: .pencil)
                                }
                                .tint(KotobaTheme.textSecondary)
                                .accessibilityLabel("Rename deck")
                            }
                        }
                        .contextMenu {
                            if !isSavedWordsDeck {
                                Button { presentDeckNamePrompt(.rename(deck)) } label: {
                                    Label("Rename Deck", menuIcon: .pencil)
                                }
                                Button(role: .destructive) { deckPendingDeletion = deck } label: {
                                    Label("Delete Deck", menuIcon: .trash)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    @ViewBuilder
    private var deckListActions: some View {
        Button {
            presentDeckNamePrompt(.create)
        } label: {
            Label("New deck", icon: .plus)
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
        .accessibilityHint("Creates an empty deck you can add cards to")

        if isReadingImport {
            // Anki decks can take a moment to unpack; show that the file is being read.
            KotobaLoadingLine(text: "Reading file…")
                .frame(minHeight: 44)
        } else {
            importMenu
        }
    }

    private var importMenu: some View {
        Menu {
            Button {
                showFileImporter = true
            } label: {
                Label("Choose File", menuIcon: .importFile)
            }
            // Quizlet's export is text to copy rather than a file.
            Button {
                importFromClipboard()
            } label: {
                Label("Paste from Clipboard", menuIcon: .copy)
            }
        } label: {
            Label("Import", icon: .importFile)
        }
        .buttonStyle(.kotoba(.secondary, fullWidth: false, minHeight: 44))
        .accessibilityLabel("Import flashcards")
        .accessibilityHint("Import an Anki deck, a Quizlet export, or a spreadsheet. You can review the cards before anything is added.")
    }

    private static let importableTypes: [UTType] = [
        UTType(filenameExtension: "apkg", conformingTo: .data),
        UTType(filenameExtension: "colpkg", conformingTo: .data),
        .commaSeparatedText,
        .tabSeparatedText,
        .plainText,
        .text,
    ].compactMap { $0 }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            loadImportTable {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try FlashcardImportReader.table(fromFileAt: url)
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importFromClipboard() {
        guard let text = UIPasteboard.general.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            importError = ImportFileError.emptyClipboard.localizedDescription
            return
        }
        loadImportTable {
            try FlashcardImportReader.table(fromText: text, suggestedDeckName: nil)
        }
    }

    /// Parses off the main thread; Anki decks can take a moment to unpack.
    private func loadImportTable(_ read: @escaping @Sendable () throws -> FlashcardImportTable) {
        importTask?.cancel()
        isReadingImport = true
        importTask = Task { @MainActor in
            do {
                let table = try await Task.detached(priority: .userInitiated) { try read() }.value
                guard !Task.isCancelled else { return }
                isReadingImport = false
                guard !table.records.isEmpty else { throw ImportFileError.noValidRows }
                importItem = ImportItem(table: table)
            } catch {
                guard !Task.isCancelled else { return }
                isReadingImport = false
                importError = error.localizedDescription
            }
        }
    }

    private struct ImportItem: Identifiable {
        let id = UUID()
        let table: FlashcardImportTable
    }

    private enum ImportFileError: LocalizedError {
        case noValidRows
        case emptyClipboard

        var errorDescription: String? {
            switch self {
            case .noValidRows: return "No cards were found in this file."
            case .emptyClipboard: return "Copy your Quizlet export or other card list first, then choose Paste from Clipboard."
            }
        }
    }
}

private struct FlashcardImportSheet: View {
    let table: FlashcardImportTable
    @ObservedObject var store: FavoritesStore
    let preferredDeckID: UUID?
    let onImport: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mapping: FlashcardImportMapping
    @State private var selectedDeckID: UUID
    @State private var newDeckName: String
    @State private var updateDuplicates = false
    @FocusState private var isNewDeckNameFocused: Bool

    init(
        table: FlashcardImportTable,
        store: FavoritesStore,
        preferredDeckID: UUID?,
        onImport: @escaping (String) -> Void
    ) {
        self.table = table
        self.store = store
        self.preferredDeckID = preferredDeckID
        self.onImport = onImport
        _mapping = State(initialValue: table.suggestedMapping)
        let initialID = preferredDeckID ?? store.flashcardDecks.first?.id ?? FavoritesStore.savedWordsDeckID
        _selectedDeckID = State(initialValue: initialID)
        // A deck from elsewhere usually becomes its own deck, named after the file.
        _newDeckName = State(initialValue: preferredDeckID == nil ? (table.suggestedDeckName ?? "") : "")
    }

    private var result: FlashcardImportParseResult {
        table.result(for: mapping)
    }

    private var destinationName: String {
        let trimmed = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return "New deck “\(trimmed)”" }
        return store.flashcardDecks.first { $0.id == selectedDeckID }?.name ?? "Selected deck"
    }

    var body: some View {
        let result = result
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            KotobaTag(text: table.source.label)
                            Text("\(table.records.count) row\(table.records.count == 1 ? "" : "s") found")
                                .kotobaFont(.meta)
                                .monospacedDigit()
                                .foregroundStyle(KotobaTheme.textSecondary)
                        }
                        KotobaSectionHeading("\(result.rows.count) card\(result.rows.count == 1 ? "" : "s") ready to import")
                        if result.excludedCardCount > 0 {
                            Text("\(result.excludedCardCount) card\(result.excludedCardCount == 1 ? " has" : "s have") an example over the length limit and will be skipped. Set Example to None to keep \(result.excludedCardCount == 1 ? "it" : "them").")
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.warningText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        preview(result.rows)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        KotobaSectionHeading("Fields")
                        Text("Check which column fills each part of the card.")
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .padding(.bottom, 4)
                        fieldPicker("Word", selection: $mapping.word, optional: false)
                        fieldPicker("Meaning", selection: $mapping.meaning, optional: false)
                        fieldPicker("Reading", selection: $mapping.reading, optional: true)
                        fieldPicker("Example", selection: $mapping.example, optional: true)
                        fieldPicker("Example translation", selection: $mapping.exampleTranslation, optional: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        KotobaSectionHeading("Destination")

                        ImportMenuRow {
                            Text("Existing deck")
                                .kotobaFont(.property)
                                .foregroundStyle(KotobaTheme.textSecondary)
                        } value: {
                            ImportMenuValue(
                                value: store.flashcardDecks.first { $0.id == selectedDeckID }?.name ?? "Choose…",
                                label: "Existing deck"
                            ) {
                                Picker("Existing deck", selection: $selectedDeckID) {
                                    ForEach(store.flashcardDecks) { deck in
                                        Text(deck.name).tag(deck.id)
                                    }
                                }
                            }
                            .disabled(!newDeckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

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
                             ? "Cards that already exist will take this file’s meanings and examples. Fields the file leaves empty stay as they are."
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
                    Button("Import") { performImport(result) }
                        .fontWeight(.semibold)
                        .disabled(result.rows.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private func preview(_ rows: [FlashcardImportRow]) -> some View {
        if rows.isEmpty {
            Text("No cards match these fields yet. Choose the columns that hold the word and its meaning.")
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { index, row in
                    if index > 0 { KotobaSeparator() }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(row.word)
                                .kotobaFont(.listTitle, weight: .semibold)
                                .foregroundStyle(KotobaTheme.textPrimary)
                            if !row.reading.isEmpty, row.reading != row.word {
                                Text(row.reading)
                                    .kotobaFont(.listPreview)
                                    .foregroundStyle(KotobaTheme.textSecondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Text(row.meaning)
                            .kotobaFont(.listPreview)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .lineLimit(3)
                        if let example = row.example {
                            Text(example)
                                .kotobaFont(.meta)
                                .foregroundStyle(KotobaTheme.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                }
            }
            if rows.count > 5 {
                Text("And \(rows.count - 5) more")
                    .kotobaFont(.meta)
                    .monospacedDigit()
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
        }
    }

    private func fieldPicker(_ title: String, selection: Binding<Int?>, optional: Bool) -> some View {
        ImportMenuRow {
            Text(title)
                .kotobaFont(.property)
                .foregroundStyle(KotobaTheme.textPrimary)
        } value: {
            ImportMenuValue(
                value: selection.wrappedValue.map(columnLabel) ?? (optional ? "None" : "Choose…"),
                label: title
            ) {
                Picker(title, selection: selection) {
                    if optional || selection.wrappedValue == nil {
                        Text(optional ? "None" : "Choose…").tag(Int?.none)
                    }
                    ForEach(table.columns.indices, id: \.self) { index in
                        Text(columnLabel(index)).tag(Int?.some(index))
                    }
                }
            }
        }
    }

    /// The column name plus a sample, so unnamed columns like “Column 2” are recognizable.
    private func columnLabel(_ index: Int) -> String {
        let name = table.columns[index]
        guard let sample = table.sampleValue(forColumn: index), sample != name else { return name }
        let flattened = sample.replacingOccurrences(of: "\n", with: " ")
        let short = flattened.count > 24 ? String(flattened.prefix(24)) + "…" : flattened
        return "\(name) · \(short)"
    }

    private func performImport(_ result: FlashcardImportParseResult) {
        var destinationID = selectedDeckID
        if !newDeckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let deck = store.createDeck(named: newDeckName) {
            destinationID = deck.id
        }
        let outcome = store.importCards(
            result.rows,
            into: destinationID,
            duplicatePolicy: updateDuplicates ? .update : .skip
        )
        var parts = ["Added \(outcome.added)"]
        if outcome.updated > 0 { parts.append("updated \(outcome.updated)") }
        if outcome.skipped > 0 { parts.append("skipped \(outcome.skipped)") }
        if result.excludedCardCount > 0 { parts.append("excluded \(result.excludedCardCount) over the length limit") }
        dismiss()
        onImport(parts.joined(separator: ", ") + ".")
    }
}

// MARK: - Card Editor

enum FlashcardEditorTarget: Identifiable {
    case add(deckID: UUID)
    case edit(deckID: UUID, card: Flashcard)

    var id: String {
        switch self {
        case .add(let deckID): return "add-\(deckID)"
        case .edit(_, let card): return "edit-\(card.id)"
        }
    }

    var deckID: UUID {
        switch self {
        case .add(let deckID), .edit(let deckID, _): return deckID
        }
    }
}

/// Adds or edits one hand-made card. Examples follow the same length limits as CSV import.
/// A title with its menu value beside it, or below it at accessibility text sizes so long
/// values wrap between words instead of inside them.
private struct ImportMenuRow<Title: View, Value: View>: View {
    @ViewBuilder let title: () -> Title
    @ViewBuilder let value: () -> Value
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                title()
                value()
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                title()
                Spacer(minLength: 8)
                value()
            }
            .frame(minHeight: 44)
        }
    }
}

/// A menu showing its current value as text that wraps onto more lines. A menu-style
/// `Picker` keeps one line's height when its label wraps, so the next row drew over it.
private struct ImportMenuValue<Content: View>: View {
    let value: String
    let label: String
    @ViewBuilder let content: () -> Content
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Menu(content: content) {
            HStack(alignment: .center, spacing: 4) {
                Text(value)
                    .kotobaFont(.property)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    .fixedSize(horizontal: false, vertical: true)
                KotobaSymbol(.chevronsUpDown, size: 14)
            }
            .foregroundStyle(isEnabled ? KotobaTheme.link : KotobaTheme.textSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

private struct FlashcardEditorSheet: View {
    @ObservedObject var store: FavoritesStore
    let target: FlashcardEditorTarget

    @Environment(\.dismiss) private var dismiss
    @State private var word: String
    @State private var reading: String
    @State private var meaning: String
    @State private var example: String
    @State private var exampleTranslation: String
    @State private var addedCount = 0
    @State private var showDeleteConfirmation = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case word, reading, meaning, example, exampleTranslation }

    init(store: FavoritesStore, target: FlashcardEditorTarget) {
        self.store = store
        self.target = target
        let card: Flashcard? = {
            if case .edit(_, let card) = target { return card }
            return nil
        }()
        _word = State(initialValue: card?.word ?? "")
        _reading = State(initialValue: card?.reading ?? "")
        _meaning = State(initialValue: card?.meaning ?? "")
        _example = State(initialValue: card?.example ?? "")
        _exampleTranslation = State(initialValue: card?.exampleTranslation ?? "")
    }

    private var editingCard: Flashcard? {
        if case .edit(_, let card) = target { return card }
        return nil
    }

    private var draft: Flashcard {
        Flashcard(
            id: editingCard?.id ?? UUID(),
            word: word,
            reading: reading,
            meaning: meaning,
            example: example,
            exampleTranslation: exampleTranslation
        )
    }

    private var isDuplicate: Bool {
        let card = draft
        guard !card.word.isEmpty else { return false }
        return store.deckContainsCard(
            word: card.word,
            reading: card.reading,
            in: target.deckID,
            excludingCardID: editingCard?.id
        )
    }

    private var isExampleTooLong: Bool {
        (draft.example?.count ?? 0) > FlashcardCSVParser.japaneseExampleCharacterLimit
    }

    private var isExampleTranslationTooLong: Bool {
        (draft.exampleTranslation?.count ?? 0) > FlashcardCSVParser.englishExampleCharacterLimit
    }

    private var canSave: Bool {
        let card = draft
        return !card.word.isEmpty && !card.meaning.isEmpty
            && !isDuplicate && !isExampleTooLong && !isExampleTranslationTooLong
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    field("Word", required: true, text: $word, prompt: "e.g. 猫", focus: .word, next: .reading)

                    if isDuplicate {
                        Text("This word is already in the deck.")
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.warningText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    field("Reading", required: false, text: $reading, prompt: "e.g. ねこ", focus: .reading, next: .meaning)
                    field("Meaning", required: true, text: $meaning, prompt: "e.g. cat", focus: .meaning, next: .example)

                    VStack(alignment: .leading, spacing: 20) {
                        KotobaSectionHeading("Example (optional)")
                        field(
                            "Japanese sentence",
                            required: false,
                            text: $example,
                            prompt: "e.g. 猫が好きです。",
                            focus: .example,
                            next: .exampleTranslation,
                            limit: FlashcardCSVParser.japaneseExampleCharacterLimit
                        )
                        field(
                            "Translation",
                            required: false,
                            text: $exampleTranslation,
                            prompt: "e.g. I like cats.",
                            focus: .exampleTranslation,
                            next: nil,
                            limit: FlashcardCSVParser.englishExampleCharacterLimit
                        )
                    }
                    .padding(.top, 8)

                    if editingCard == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Button("Save and add another") { saveAndContinue() }
                                .buttonStyle(.kotobaSecondary)
                                .disabled(!canSave)
                            if addedCount > 0 {
                                Text("\(addedCount) card\(addedCount == 1 ? "" : "s") added")
                                    .kotobaFont(.meta)
                                    .monospacedDigit()
                                    .foregroundStyle(KotobaTheme.successText)
                            }
                        }
                        .padding(.top, 8)
                    } else {
                        Button("Delete card", role: .destructive) { showDeleteConfirmation = true }
                            .buttonStyle(.kotobaDestructive)
                            // Anchored here so the confirmation points at the button that raised it.
                            .confirmationDialog("Delete this card?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                                Button("Delete Card", role: .destructive) {
                                    if let card = editingCard {
                                        store.removeCard(id: card.id, from: target.deckID)
                                    }
                                    dismiss()
                                }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("This removes the card from the deck. This action cannot be undone.")
                            }
                            .padding(.top, 8)
                    }
                }
                .kotobaReadingWidth()
                .kotobaPageInsets()
                .padding(.vertical, 16)
            }
            .background(KotobaTheme.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingCard == nil ? "Add Card" : "Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(addedCount > 0 ? "Done" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveAndClose() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .onAppear {
                if editingCard == nil { focusedField = .word }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func field(
        _ label: String,
        required: Bool,
        text: Binding<String>,
        prompt: String,
        focus: Field,
        next: Field?,
        limit: Int? = nil
    ) -> some View {
        let count = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).count
        let isOverLimit = limit.map { count > $0 } ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                KotobaFieldLabel(required ? label : "\(label) (optional)")
                Spacer(minLength: 8)
                if let limit {
                    Text("\(count)/\(limit)")
                        .kotobaFont(.meta)
                        .monospacedDigit()
                        .foregroundStyle(isOverLimit ? KotobaTheme.dangerText : KotobaTheme.textSecondary)
                }
            }
            TextField(label, text: text, prompt: kotobaPrompt(prompt), axis: limit == nil ? .horizontal : .vertical)
                .kotobaFont(.body)
                .lineLimit(limit == nil ? 1...1 : 1...4)
                .textInputAutocapitalization(.never)
                // Japanese fields skip autocorrect; English meaning and translation keep it.
                .autocorrectionDisabled([.word, .reading, .example].contains(focus))
                .focused($focusedField, equals: focus)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focusedField = next }
                // Example fields wrap over several lines, where Return inserts a line break instead of submitting.
                .kotobaReturnKey(text: text) { focusedField = next }
                .padding(.vertical, limit == nil ? 0 : 12)
                .kotobaField(focused: focusedField == focus, invalid: isOverLimit)
            if isOverLimit, let limit {
                Text("Keep this under \(limit) characters.")
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.dangerText)
            }
        }
    }

    private func saveAndClose() {
        guard save() else { return }
        dismiss()
    }

    private func saveAndContinue() {
        guard save() else { return }
        addedCount += 1
        word = ""
        reading = ""
        meaning = ""
        example = ""
        exampleTranslation = ""
        focusedField = .word
    }

    private func save() -> Bool {
        guard canSave else { return false }
        if editingCard != nil {
            return store.updateCard(draft, in: target.deckID)
        }
        return store.addCard(draft, to: target.deckID)
    }
}

private struct FlashcardsTab: View {
    let deckID: UUID
    let cards: [Flashcard]
    @Binding var currentIndex: Int
    @Binding var isAnswerVisible: Bool
    @Binding var grades: [UUID: Bool]
    /// Present only for decks that take hand-made cards.
    var onAddCard: (() -> Void)?
    var onEditCard: ((Flashcard) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.kotobaBottomHugsSafeArea) private var bottomHugsSafeArea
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
        grades: Binding<[UUID: Bool]>,
        onAddCard: (() -> Void)? = nil,
        onEditCard: ((Flashcard) -> Void)? = nil
    ) {
        self.deckID = deckID
        self.cards = cards
        _currentIndex = currentIndex
        _isAnswerVisible = isAnswerVisible
        _grades = grades
        self.onAddCard = onAddCard
        self.onEditCard = onEditCard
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

    private var remainingCount: Int { orderedCards.count - gradedCount }

    private var missedCount: Int {
        orderedCards.reduce(0) { $0 + ((grades[$1.id] == false) ? 1 : 0) }
    }

    var body: some View {
        // The container stays put while branches swap, so its change handlers still run
        // when a deck gets its first card and no branch is on screen yet.
        VStack(spacing: 0) {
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
                                .padding(.bottom, bottomHugsSafeArea ? 0 : 8)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: currentIndex) { newIndex in
            FlashcardProgressStorage.saveCurrentIndex(newIndex, for: deckID)
        }
        // Cards added or edited by hand land in the current round without restarting it.
        .onChange(of: cards) { newCards in
            loadedDetailWordID = nil
            // The closure can still see the previous `cards`, so pass the new ones in.
            syncDeckOrder(with: newCards)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        ScrollView {
            if let onAddCard {
                KotobaEmptyState(
                    icon: .cards,
                    title: "No cards in this deck",
                    message: "Add your first card by hand, or import from Anki, Quizlet, or a spreadsheet."
                ) {
                    Button {
                        onAddCard()
                    } label: {
                        Label("Add card", icon: .plus)
                    }
                    .buttonStyle(.kotoba(.primary, fullWidth: false, minHeight: 44))
                }
                .kotobaPageInsets()
                .padding(.top, 16)
            } else {
                KotobaEmptyState(
                    icon: .cards,
                    title: "No cards in this deck",
                    message: "Save words from translations or the dictionary, or import from Anki, Quizlet, or a spreadsheet."
                )
                .kotobaPageInsets()
                .padding(.top, 16)
            }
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

                if missedCount > 0 {
                    Button {
                        reviewMissed()
                    } label: {
                        Label("Review the \(missedCount) you missed", icon: .retry)
                    }
                    .buttonStyle(.kotobaPrimary)
                    .accessibilityHint("Asks only the cards you didn’t know. Cards you knew stay counted.")
                }

                Button {
                    studyAgain()
                } label: {
                    Label("Study again", icon: .restart)
                }
                .buttonStyle(missedCount > 0 ? .kotobaSecondary : .kotobaPrimary)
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
                // Counts finished cards, so the bar and the label always agree and only move
                // forward (going back a card un-answers it).
                Text("\(gradedCount) of \(orderedCards.count) done")
                    .kotobaFont(.control)
                    .monospacedDigit()
                    .foregroundStyle(KotobaTheme.textPrimary)

                StudyProgressBar(fraction: orderedCards.isEmpty ? 0 : Double(gradedCount) / Double(orderedCards.count))
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)

            if let onEditCard, let card = currentCard {
                KotobaIconButton(icon: .pencil, label: "Edit card") {
                    onEditCard(card)
                }
            }

            KotobaIconButton(icon: .shuffle, label: "Shuffle remaining cards") {
                shuffleCard()
            }
            .accessibilityHint("Mixes the cards you haven’t answered. Answered cards stay done.")
            .disabled(remainingCount < 2)
            .opacity(remainingCount < 2 ? 0.5 : 1)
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

    /// Mixes only the cards still to answer; answered cards keep their places and stay done.
    private func shuffleCard() {
        guard remainingCount > 1 else { return }
        let answeredCount = gradedCount
        let order = FlashcardGradeStorage.orderKeepingAnswered(
            orderedCards.map(\.id),
            grades: grades,
            avoidingFirst: currentCard?.id
        )
        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
            saveDeckOrderIDs(order)
            isAnswerVisible = false
            currentIndex = answeredCount
        }
    }

    /// Asks again only the cards marked "Didn't know"; the ones known stay counted.
    private func reviewMissed() {
        let ids = orderedCards.map(\.id)
        let missed = Set(ids.filter { grades[$0] == false })
        guard !missed.isEmpty else { return }
        let kept = FlashcardGradeStorage.removingGrades(for: missed, from: grades)
        let order = FlashcardGradeStorage.orderKeepingAnswered(ids, grades: kept, avoidingFirst: nil)
        withKotobaAnimation(KotobaMotion.reveal(reduceMotion)) {
            saveDeckOrderIDs(order)
            grades = kept
            isAnswerVisible = false
            currentIndex = ids.count - missed.count
        }
    }

    private func syncDeckOrder(with sourceCards: [Flashcard]? = nil) {
        let cards = sourceCards ?? cards
        let storedIDs = UserDefaults.standard.string(forKey: deckOrderStorageKey)?
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) } ?? []
        let validIDs = Set(cards.map(\.id))
        let preservedIDs = storedIDs.filter { validIDs.contains($0) }
        let preservedIDSet = Set(preservedIDs)
        let addedIDs = cards.map(\.id).filter { !preservedIDSet.contains($0) }
        let orderIDs = preservedIDs + addedIDs

        applyDeckOrder(orderIDs, from: cards)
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

    private func applyDeckOrder(_ ids: [UUID], from sourceCards: [Flashcard]? = nil) {
        let cardsByID = Dictionary(uniqueKeysWithValues: (sourceCards ?? cards).map { ($0.id, $0) })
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

    /// The order for carrying on with a round: answered cards keep their places and stay
    /// done, and the cards still to answer follow in random order, not starting with
    /// `currentID` when another card can go first.
    static func orderKeepingAnswered<Generator: RandomNumberGenerator>(
        _ ids: [UUID],
        grades: [UUID: Bool],
        avoidingFirst currentID: UUID?,
        using generator: inout Generator
    ) -> [UUID] {
        let answered = ids.filter { grades[$0] != nil }
        var remaining = ids.filter { grades[$0] == nil }.shuffled(using: &generator)
        if remaining.count > 1, remaining.first == currentID {
            remaining.append(remaining.removeFirst())
        }
        return answered + remaining
    }

    static func orderKeepingAnswered(_ ids: [UUID], grades: [UUID: Bool], avoidingFirst currentID: UUID?) -> [UUID] {
        var generator = SystemRandomNumberGenerator()
        return orderKeepingAnswered(ids, grades: grades, avoidingFirst: currentID, using: &generator)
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
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = false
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
