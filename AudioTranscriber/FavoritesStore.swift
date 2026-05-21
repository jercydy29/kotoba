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

    init(word: String, reading: String, meaning: String) {
        self.id = UUID()
        self.word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        self.meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        self.timestamp = Date()
    }
}

@MainActor
class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published var translations: [SavedTranslation] = []
    @Published var words: [SavedWord] = []

    private let defaults: UserDefaults
    private let translationsKey: String
    private let wordsKey: String

    init(
        defaults: UserDefaults = .standard,
        translationsKey: String = "savedTranslations",
        wordsKey: String = "savedWords"
    ) {
        self.defaults = defaults
        self.translationsKey = translationsKey
        self.wordsKey = wordsKey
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
    }

    func removeWord(_ savedWord: SavedWord) {
        words.removeAll { $0.id == savedWord.id }
        saveWords()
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

    // MARK: - Persistence

    private func saveTranslations() {
        if let data = try? JSONEncoder().encode(translations) {
            defaults.set(data, forKey: translationsKey)
        }
    }

    private func saveWords() {
        if let data = try? JSONEncoder().encode(words) {
            defaults.set(data, forKey: wordsKey)
        }
    }

    private func load() {
        if let data = defaults.data(forKey: translationsKey),
           let decoded = try? JSONDecoder().decode([SavedTranslation].self, from: data) {
            translations = decoded
        }
        if let data = defaults.data(forKey: wordsKey),
           let decoded = try? JSONDecoder().decode([SavedWord].self, from: data) {
            words = decoded
        }
    }
}
