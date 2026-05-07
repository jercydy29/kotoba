import Foundation

struct SavedTranslation: Codable, Identifiable, Equatable {
    let id: UUID
    let sourceText: String
    let translatedText: String
    let timestamp: Date

    init(sourceText: String, translatedText: String) {
        self.id = UUID()
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.timestamp = Date()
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

    private let translationsKey = "savedTranslations"
    private let wordsKey = "savedWords"

    init() {
        load()
    }

    // MARK: - Translations

    func saveTranslation(sourceText: String, translatedText: String) {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !translations.contains(where: { $0.sourceText == trimmed }) else { return }
        translations.insert(SavedTranslation(sourceText: trimmed, translatedText: translatedText), at: 0)
        saveTranslations()
    }

    func removeTranslation(_ translation: SavedTranslation) {
        translations.removeAll { $0.id == translation.id }
        saveTranslations()
    }

    func isTranslationSaved(sourceText: String) -> Bool {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        return translations.contains { $0.sourceText == trimmed }
    }

    func toggleTranslation(sourceText: String, translatedText: String) {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = translations.first(where: { $0.sourceText == trimmed }) {
            removeTranslation(existing)
        } else {
            saveTranslation(sourceText: trimmed, translatedText: translatedText)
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
            UserDefaults.standard.set(data, forKey: translationsKey)
        }
    }

    private func saveWords() {
        if let data = try? JSONEncoder().encode(words) {
            UserDefaults.standard.set(data, forKey: wordsKey)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: translationsKey),
           let decoded = try? JSONDecoder().decode([SavedTranslation].self, from: data) {
            translations = decoded
        }
        if let data = UserDefaults.standard.data(forKey: wordsKey),
           let decoded = try? JSONDecoder().decode([SavedWord].self, from: data) {
            words = decoded
        }
    }
}
