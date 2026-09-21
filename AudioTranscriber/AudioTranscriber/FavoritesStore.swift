import Foundation

struct SavedTranslation: Codable, Identifiable, Equatable {
    let id: UUID
    let sourceText: String
    let translatedText: String
    let sourceLanguage: String
    let contextTag: String?
    let customContext: String?
    let timestamp: Date

    var identity: TranslationIdentity {
        TranslationIdentity(
            sourceText: sourceText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )
    }

    init(
        id: UUID = UUID(),
        sourceText: String,
        translatedText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil,
        timestamp: Date = Date()
    ) {
        let identity = TranslationIdentity(
            sourceText: sourceText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )

        self.id = id
        self.sourceText = identity.sourceText
        self.translatedText = translatedText
        self.sourceLanguage = identity.sourceLanguage
        self.contextTag = identity.contextTag.isEmpty ? nil : identity.contextTag
        self.customContext = identity.customContext.isEmpty ? nil : identity.customContext
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sourceText
        case translatedText
        case sourceLanguage
        case contextTag
        case customContext
        case timestamp
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            sourceText: try container.decode(String.self, forKey: .sourceText),
            translatedText: try container.decode(String.self, forKey: .translatedText),
            sourceLanguage: try container.decodeIfPresent(String.self, forKey: .sourceLanguage) ?? SupportedLanguage.english.rawValue,
            contextTag: try container.decodeIfPresent(String.self, forKey: .contextTag),
            customContext: try container.decodeIfPresent(String.self, forKey: .customContext),
            timestamp: try container.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        )
    }
}

struct SavedWord: Codable, Identifiable, Equatable {
    let id: UUID
    let word: String
    let reading: String
    let meaning: String
    let timestamp: Date

    init(id: UUID = UUID(), word: String, reading: String, meaning: String, timestamp: Date = Date()) {
        self.id = id
        self.word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        self.meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        self.timestamp = timestamp
    }
}

struct Flashcard: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var word: String
    var reading: String
    var meaning: String
    var example: String?
    var exampleTranslation: String?

    init(
        id: UUID = UUID(),
        word: String,
        reading: String = "",
        meaning: String,
        example: String? = nil,
        exampleTranslation: String? = nil
    ) {
        self.id = id
        self.word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        self.meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        self.example = example?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.exampleTranslation = exampleTranslation?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    init(savedWord: SavedWord) {
        self.init(
            id: savedWord.id,
            word: savedWord.word,
            reading: savedWord.reading,
            meaning: savedWord.meaning
        )
    }

    var savedWord: SavedWord {
        SavedWord(id: id, word: word, reading: reading, meaning: meaning)
    }
}

struct FlashcardDeck: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var cards: [Flashcard]
    let createdAt: Date

    init(id: UUID = UUID(), name: String, cards: [Flashcard] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cards = cards
        self.createdAt = createdAt
    }
}

enum FlashcardDuplicatePolicy {
    case skip
    case update
}

struct FlashcardImportRow: Equatable, Sendable {
    let word: String
    let reading: String
    let meaning: String
    let example: String?
    let exampleTranslation: String?

    var card: Flashcard {
        Flashcard(
            word: word,
            reading: reading,
            meaning: meaning,
            example: example,
            exampleTranslation: exampleTranslation
        )
    }
}

struct FlashcardImportResult: Equatable {
    let added: Int
    let updated: Int
    let skipped: Int
}

struct FlashcardImportParseResult: Equatable, Sendable {
    let rows: [FlashcardImportRow]
    let excludedCardCount: Int
}

@MainActor
class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()
    static let savedWordsDeckID = UUID(uuidString: "B307A707-2A58-42CC-A688-62E59365197D")!

    @Published var translations: [SavedTranslation] = []
    @Published var words: [SavedWord] = []
    @Published var flashcardDecks: [FlashcardDeck] = []
    @Published private(set) var storageError: String?

    private var blockedStorageKeys = Set<String>()

    private let defaults: UserDefaults
    private let translationsKey: String
    private let wordsKey: String
    private let decksKey: String

    init(
        defaults: UserDefaults = .standard,
        translationsKey: String = "savedTranslations",
        wordsKey: String = "savedWords",
        decksKey: String = "flashcardDecks"
    ) {
        self.defaults = defaults
        self.translationsKey = translationsKey
        self.wordsKey = wordsKey
        self.decksKey = decksKey
        load()
    }

    // MARK: - Translations

    func saveTranslation(
        sourceText: String,
        translatedText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil
    ) {
        let identity = TranslationIdentity(
            sourceText: sourceText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )
        guard !identity.sourceText.isEmpty else { return }
        guard !translations.contains(where: { $0.identity == identity }) else { return }
        translations.insert(
            SavedTranslation(
                sourceText: identity.sourceText,
                translatedText: translatedText,
                sourceLanguage: identity.sourceLanguage,
                contextTag: identity.contextTag,
                customContext: identity.customContext
            ),
            at: 0
        )
        saveTranslations()
    }

    func removeTranslation(_ translation: SavedTranslation) {
        translations.removeAll { $0.id == translation.id }
        saveTranslations()
    }

    func isTranslationSaved(
        sourceText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil
    ) -> Bool {
        let identity = TranslationIdentity(
            sourceText: sourceText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )
        return translations.contains { $0.identity == identity }
    }

    func toggleTranslation(
        sourceText: String,
        translatedText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil
    ) {
        let identity = TranslationIdentity(
            sourceText: sourceText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )
        if let existing = translations.first(where: { $0.identity == identity }) {
            removeTranslation(existing)
        } else {
            saveTranslation(
                sourceText: identity.sourceText,
                translatedText: translatedText,
                sourceLanguage: identity.sourceLanguage,
                contextTag: identity.contextTag,
                customContext: identity.customContext
            )
        }
    }

    // MARK: - Words

    func saveWord(word: String, reading: String, meaning: String) {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedWord.isEmpty else { return }
        guard !words.contains(where: { $0.word == trimmedWord && $0.reading == trimmedReading }) else { return }
        words.insert(SavedWord(word: trimmedWord, reading: trimmedReading, meaning: meaning), at: 0)
        saveWords()
        syncSavedWordsDeck()
    }

    func removeWord(_ savedWord: SavedWord) {
        words.removeAll { $0.id == savedWord.id }
        saveWords()
        if let index = flashcardDecks.firstIndex(where: { $0.id == Self.savedWordsDeckID }) {
            flashcardDecks[index].cards.removeAll { $0.id == savedWord.id }
            saveDecks()
        }
    }

    func isWordSaved(word: String, reading: String) -> Bool {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.contains { $0.word == trimmedWord && $0.reading == trimmedReading }
    }

    func isWordSaved(
        word: String,
        reading: String,
        alternateWord: String,
        alternateReading: String
    ) -> Bool {
        matchingWord(
            word: word,
            reading: reading,
            alternateWord: alternateWord,
            alternateReading: alternateReading
        ) != nil
    }

    func toggleWord(word: String, reading: String, meaning: String) {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = words.first(where: { $0.word == trimmedWord && $0.reading == trimmedReading }) {
            removeWord(existing)
        } else {
            saveWord(word: trimmedWord, reading: trimmedReading, meaning: meaning)
        }
    }

    func toggleWord(
        word: String,
        reading: String,
        meaning: String,
        alternateWord: String,
        alternateReading: String
    ) {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)

        if let existing = matchingWord(
            word: trimmedWord,
            reading: trimmedReading,
            alternateWord: alternateWord,
            alternateReading: alternateReading
        ) {
            removeWord(existing)
        } else {
            saveWord(word: trimmedWord, reading: trimmedReading, meaning: meaning)
        }
    }

    private func matchingWord(
        word: String,
        reading: String,
        alternateWord: String,
        alternateReading: String
    ) -> SavedWord? {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlternateWord = alternateWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlternateReading = alternateReading.trimmingCharacters(in: .whitespacesAndNewlines)

        if let exact = words.first(where: { $0.word == trimmedWord && $0.reading == trimmedReading }) {
            return exact
        }

        guard trimmedAlternateWord != trimmedWord || trimmedAlternateReading != trimmedReading else {
            return nil
        }

        return words.first {
            $0.word == trimmedAlternateWord && $0.reading == trimmedAlternateReading
        }
    }

    // MARK: - Flashcard Decks

    @discardableResult
    func createDeck(named name: String) -> FlashcardDeck? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let deck = FlashcardDeck(name: trimmedName)
        flashcardDecks.append(deck)
        saveDecks()
        return deck
    }

    func deleteDeck(_ deck: FlashcardDeck) {
        guard deck.id != Self.savedWordsDeckID else { return }
        flashcardDecks.removeAll { $0.id == deck.id }
        saveDecks()
    }

    func renameDeck(_ deck: FlashcardDeck, to name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = flashcardDecks.firstIndex(where: { $0.id == deck.id }) else { return }
        flashcardDecks[index].name = trimmedName
        saveDecks()
    }

    @discardableResult
    func importCards(
        _ rows: [FlashcardImportRow],
        into deckID: UUID,
        duplicatePolicy: FlashcardDuplicatePolicy
    ) -> FlashcardImportResult {
        guard let deckIndex = flashcardDecks.firstIndex(where: { $0.id == deckID }) else {
            return FlashcardImportResult(added: 0, updated: 0, skipped: rows.count)
        }

        var added = 0
        var updated = 0
        var skipped = 0

        for row in rows where !row.word.isEmpty {
            let card = row.card
            if let cardIndex = flashcardDecks[deckIndex].cards.firstIndex(where: {
                $0.word == card.word && $0.reading == card.reading
            }) {
                switch duplicatePolicy {
                case .skip:
                    skipped += 1
                case .update:
                    let existingID = flashcardDecks[deckIndex].cards[cardIndex].id
                    flashcardDecks[deckIndex].cards[cardIndex] = Flashcard(
                        id: existingID,
                        word: card.word,
                        reading: card.reading,
                        meaning: card.meaning,
                        example: card.example,
                        exampleTranslation: card.exampleTranslation
                    )
                    updated += 1
                }
            } else {
                flashcardDecks[deckIndex].cards.append(card)
                added += 1
            }
        }
        saveDecks()
        return FlashcardImportResult(added: added, updated: updated, skipped: skipped)
    }

    // MARK: - Persistence

    private func saveTranslations() {
        save(translations, forKey: translationsKey)
    }

    private func saveWords() {
        save(words, forKey: wordsKey)
    }

    private func saveDecks() {
        save(flashcardDecks, forKey: decksKey)
    }

    private func save<Value: Encodable>(_ value: Value, forKey key: String) {
        guard !blockedStorageKeys.contains(key) else { return }
        do {
            defaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            storageError = "Your learning data could not be saved. Existing saved data has been preserved."
        }
    }

    private func load<Value: Decodable>(_ type: Value.Type, forKey key: String) -> Value? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            // Never overwrite data from a damaged or newer-format collection.
            blockedStorageKeys.insert(key)
            storageError = "Some learning data could not be opened. The original data is preserved; changes to that collection cannot be saved."
            return nil
        }
    }

    private func load() {
        if let decoded = load([SavedTranslation].self, forKey: translationsKey) {
            translations = decoded
        }
        if let decoded = load([SavedWord].self, forKey: wordsKey) {
            words = decoded
        }
        if let decoded = load([FlashcardDeck].self, forKey: decksKey) {
            flashcardDecks = decoded
        }
        syncSavedWordsDeck()
    }

    private func syncSavedWordsDeck() {
        if !flashcardDecks.contains(where: { $0.id == Self.savedWordsDeckID }) {
            flashcardDecks.insert(
                FlashcardDeck(id: Self.savedWordsDeckID, name: "Saved Words"),
                at: 0
            )
        }

        guard let deckIndex = flashcardDecks.firstIndex(where: { $0.id == Self.savedWordsDeckID }) else { return }
        let existingIDs = Set(flashcardDecks[deckIndex].cards.map(\.id))
        let missingCards = words
            .filter { !existingIDs.contains($0.id) }
            .map(Flashcard.init(savedWord:))
        flashcardDecks[deckIndex].cards.insert(contentsOf: missingCards, at: 0)
        saveDecks()
    }
}

enum FlashcardCSVParser {
    static let maximumFileBytes = 2 * 1024 * 1024
    static let maximumRows = 10_000
    static let japaneseExampleCharacterLimit = 80
    static let englishExampleCharacterLimit = 160

    enum ParseError: LocalizedError {
        case emptyFile
        case missingRequiredColumns
        case fileTooLarge
        case tooManyRows

        var errorDescription: String? {
            switch self {
            case .emptyFile:
                return "The selected file is empty."
            case .missingRequiredColumns:
                return "The file needs word and meaning columns."
            case .fileTooLarge:
                return "Choose a file smaller than 2 MB."
            case .tooManyRows:
                return "Import no more than 10,000 cards at a time."
            }
        }
    }

    static func parse(_ text: String) throws -> [FlashcardImportRow] {
        try parseResult(text).rows
    }

    static func parseResult(_ text: String) throws -> FlashcardImportParseResult {
        guard text.utf8.count <= maximumFileBytes else { throw ParseError.fileTooLarge }
        let delimiter: Character = text.contains("\t") && !text.contains(",") ? "\t" : ","
        let table = rows(in: text, delimiter: delimiter)
            .filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        guard !table.isEmpty else { throw ParseError.emptyFile }

        let normalizedHeader = table[0].map(normalizeHeader)
        let hasHeader = normalizedHeader.contains(where: { ["word", "japanese", "front"].contains($0) })
        let header = hasHeader ? normalizedHeader : ["word", "reading", "meaning", "example", "exampletranslation"]
        let dataRows = hasHeader ? Array(table.dropFirst()) : table
        guard dataRows.count <= maximumRows else { throw ParseError.tooManyRows }

        guard let wordIndex = index(of: ["word", "japanese", "front"], in: header),
              let meaningIndex = index(of: ["meaning", "english", "definition", "back"], in: header) else {
            throw ParseError.missingRequiredColumns
        }
        let readingIndex = index(of: ["reading", "kana", "pronunciation"], in: header)
        let exampleIndex = index(of: ["example", "examplesentence"], in: header)
        let translationIndex = index(of: ["exampletranslation", "exampleenglish", "translation"], in: header)

        var parsedRows: [FlashcardImportRow] = []
        var excludedCardCount = 0

        for row in dataRows {
            let word = value(at: wordIndex, in: row)
            let meaning = value(at: meaningIndex, in: row)
            guard !word.isEmpty, !meaning.isEmpty else { continue }

            let example = exampleIndex
                .map { value(at: $0, in: row) }
                .flatMap(\.nilIfEmpty)
            let exampleTranslation = translationIndex
                .map { value(at: $0, in: row) }
                .flatMap(\.nilIfEmpty)

            if (example?.count ?? 0) > japaneseExampleCharacterLimit
                || (exampleTranslation?.count ?? 0) > englishExampleCharacterLimit {
                excludedCardCount += 1
                continue
            }

            parsedRows.append(FlashcardImportRow(
                word: word,
                reading: readingIndex.map { value(at: $0, in: row) } ?? "",
                meaning: meaning,
                example: example,
                exampleTranslation: exampleTranslation
            ))
        }

        return FlashcardImportParseResult(
            rows: parsedRows,
            excludedCardCount: excludedCardCount
        )
    }

    private static func normalizeHeader(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func index(of aliases: [String], in header: [String]) -> Int? {
        header.firstIndex { aliases.contains($0) }
    }

    private static func value(at index: Int, in row: [String]) -> String {
        guard row.indices.contains(index) else { return "" }
        return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func rows(in text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var insideQuotes = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            if character == "\"" {
                let next = text.index(after: index)
                if insideQuotes, next < text.endIndex, text[next] == "\"" {
                    field.append("\"")
                    index = next
                } else {
                    insideQuotes.toggle()
                }
            } else if character == delimiter, !insideQuotes {
                row.append(field)
                field = ""
            } else if (character == "\n" || character == "\r"), !insideQuotes {
                if character == "\r" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\n" { index = next }
                }
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(character)
            }
            index = text.index(after: index)
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
