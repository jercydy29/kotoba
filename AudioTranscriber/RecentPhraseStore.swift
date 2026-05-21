import Foundation

struct TranslationIdentity: Hashable {
    let sourceText: String
    let sourceLanguage: String
    let contextTag: String
    let customContext: String

    init(
        sourceText: String,
        sourceLanguage: String? = nil,
        contextTag: String? = nil,
        customContext: String? = nil
    ) {
        self.sourceText = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceLanguage = Self.normalizedSourceLanguage(sourceLanguage)
        self.contextTag = Self.normalizedOptional(contextTag)
        self.customContext = Self.normalizedOptional(customContext)
    }

    static func normalizedSourceLanguage(_ sourceLanguage: String?) -> String {
        let trimmed = sourceLanguage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? SupportedLanguage.english.rawValue : trimmed
    }

    private static func normalizedOptional(_ value: String?) -> String {
        value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

struct RecentPhrase: Codable, Identifiable, Equatable {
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

@MainActor
class RecentPhraseStore: ObservableObject {
    static let shared = RecentPhraseStore()

    @Published var phrases: [RecentPhrase] = []

    private let defaults: UserDefaults
    private let key: String
    private let maxCount: Int

    init(
        defaults: UserDefaults = .standard,
        key: String = "recentPhrases",
        maxCount: Int = 100
    ) {
        self.defaults = defaults
        self.key = key
        self.maxCount = maxCount
        load()
    }

    func add(
        _ text: String,
        translatedText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil
    ) {
        let identity = TranslationIdentity(
            sourceText: text,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext
        )
        guard !identity.sourceText.isEmpty else { return }

        phrases.removeAll { $0.identity == identity }

        phrases.insert(
            RecentPhrase(
                sourceText: identity.sourceText,
                translatedText: translatedText,
                sourceLanguage: identity.sourceLanguage,
                contextTag: identity.contextTag,
                customContext: identity.customContext
            ),
            at: 0
        )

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
            defaults.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([RecentPhrase].self, from: data) else { return }
        phrases = decoded
    }
}
