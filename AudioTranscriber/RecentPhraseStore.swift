import Foundation

struct RecentPhrase: Codable, Identifiable, Equatable {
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

@MainActor
class RecentPhraseStore: ObservableObject {
    static let shared = RecentPhraseStore()

    @Published var phrases: [RecentPhrase] = []

    private let key = "recentPhrases"
    private let maxCount = 5

    init() {
        load()
    }

    func add(_ text: String, translatedText: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Remove duplicate if exists
        phrases.removeAll { $0.sourceText == trimmed }

        // Insert at front
        phrases.insert(RecentPhrase(sourceText: trimmed, translatedText: translatedText), at: 0)

        // Cap size
        if phrases.count > maxCount {
            phrases = Array(phrases.prefix(maxCount))
        }

        save()
    }

    func remove(_ phrase: RecentPhrase) {
        phrases.removeAll { $0.id == phrase.id }
        save()
    }

    func clear() {
        phrases.removeAll()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(phrases) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([RecentPhrase].self, from: data) else { return }
        phrases = decoded
    }
}
