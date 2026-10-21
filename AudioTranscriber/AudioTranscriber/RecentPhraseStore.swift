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
        // A tag saved with a retired scenario ("Casual · Venting") is the same entry as its tone.
        self.contextTag = TranslationContextTag.tone(from: contextTag)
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

struct RecentTranslationVariant: Codable, Equatable {
    var contextTag: String
    var customContext: String
    var translatedText: String
    var timestamp: Date

    init(
        contextTag: String = "",
        customContext: String = "",
        translatedText: String,
        timestamp: Date = Date()
    ) {
        self.contextTag = contextTag.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customContext = customContext.trimmingCharacters(in: .whitespacesAndNewlines)
        self.translatedText = translatedText
        self.timestamp = timestamp
    }

    func matches(contextTag: String, customContext: String) -> Bool {
        self.contextTag == contextTag && self.customContext == customContext
    }
}

struct RecentPhrase: Codable, Identifiable, Equatable {
    let id: UUID
    let sourceText: String
    let sourceLanguage: String
    var variants: [RecentTranslationVariant]
    var currentContextTag: String
    var currentCustomContext: String
    var timestamp: Date

    init(
        id: UUID = UUID(),
        sourceText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        variants: [RecentTranslationVariant],
        currentContextTag: String = "",
        currentCustomContext: String = "",
        timestamp: Date = Date()
    ) {
        let trimmedText = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLanguage = TranslationIdentity.normalizedSourceLanguage(sourceLanguage)
        let normalizedTag = currentContextTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCustom = currentCustomContext.trimmingCharacters(in: .whitespacesAndNewlines)

        self.id = id
        self.sourceText = trimmedText
        self.sourceLanguage = normalizedLanguage
        self.variants = variants.isEmpty
            ? [RecentTranslationVariant(translatedText: "", timestamp: timestamp)]
            : variants
        self.currentContextTag = normalizedTag
        self.currentCustomContext = normalizedCustom
        self.timestamp = timestamp
    }

    var currentVariant: RecentTranslationVariant? {
        variants.first { $0.matches(contextTag: currentContextTag, customContext: currentCustomContext) }
    }

    var translatedText: String {
        currentVariant?.translatedText ?? variants.first?.translatedText ?? ""
    }

    var contextTag: String? {
        let tag = currentContextTag
        return tag.isEmpty ? nil : tag
    }

    var customContext: String? {
        let custom = currentCustomContext
        return custom.isEmpty ? nil : custom
    }

    func containsTranslation(
        matching identity: TranslationIdentity,
        translatedText: String
    ) -> Bool {
        guard sourceText == identity.sourceText,
              sourceLanguage == identity.sourceLanguage else {
            return false
        }

        let normalizedTranslation = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedTranslation.isEmpty else { return false }

        // Tones only, as in TranslationIdentity, so a variant saved with a retired scenario still matches.
        return variants.contains {
            TranslationContextTag.tone(from: $0.contextTag) == identity.contextTag
                && $0.customContext == identity.customContext
                && $0.translatedText.trimmingCharacters(in: .whitespacesAndNewlines) == normalizedTranslation
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case sourceText
        case sourceLanguage
        case variants
        case currentContextTag
        case currentCustomContext
        case timestamp
        case translatedText
        case contextTag
        case customContext
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        let sourceText = try container.decode(String.self, forKey: .sourceText)
        let sourceLanguage = try container.decodeIfPresent(String.self, forKey: .sourceLanguage)
            ?? SupportedLanguage.english.rawValue
        let timestamp = try container.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()

        if let decodedVariants = try container.decodeIfPresent([RecentTranslationVariant].self, forKey: .variants),
           !decodedVariants.isEmpty {
            let currentTag = try container.decodeIfPresent(String.self, forKey: .currentContextTag)
                ?? decodedVariants.first?.contextTag
                ?? ""
            let currentCustom = try container.decodeIfPresent(String.self, forKey: .currentCustomContext)
                ?? decodedVariants.first?.customContext
                ?? ""
            self.init(
                id: id,
                sourceText: sourceText,
                sourceLanguage: sourceLanguage,
                variants: decodedVariants,
                currentContextTag: currentTag,
                currentCustomContext: currentCustom,
                timestamp: timestamp
            )
        } else {
            let translatedText = try container.decode(String.self, forKey: .translatedText)
            let legacyTag = try container.decodeIfPresent(String.self, forKey: .contextTag) ?? ""
            let legacyCustom = try container.decodeIfPresent(String.self, forKey: .customContext) ?? ""
            let normalizedTag = legacyTag.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedCustom = legacyCustom.trimmingCharacters(in: .whitespacesAndNewlines)
            let variant = RecentTranslationVariant(
                contextTag: normalizedTag,
                customContext: normalizedCustom,
                translatedText: translatedText,
                timestamp: timestamp
            )
            self.init(
                id: id,
                sourceText: sourceText,
                sourceLanguage: sourceLanguage,
                variants: [variant],
                currentContextTag: normalizedTag,
                currentCustomContext: normalizedCustom,
                timestamp: timestamp
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(sourceText, forKey: .sourceText)
        try container.encode(sourceLanguage, forKey: .sourceLanguage)
        try container.encode(variants, forKey: .variants)
        try container.encode(currentContextTag, forKey: .currentContextTag)
        try container.encode(currentCustomContext, forKey: .currentCustomContext)
        try container.encode(timestamp, forKey: .timestamp)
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
        applyTranslation(
            text: text,
            translatedText: translatedText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext,
            createIfMissing: true
        )
    }

    func updateVariantIfExists(
        _ text: String,
        translatedText: String,
        sourceLanguage: String = SupportedLanguage.english.rawValue,
        contextTag: String? = nil,
        customContext: String? = nil
    ) {
        applyTranslation(
            text: text,
            translatedText: translatedText,
            sourceLanguage: sourceLanguage,
            contextTag: contextTag,
            customContext: customContext,
            createIfMissing: false
        )
    }

    private func applyTranslation(
        text: String,
        translatedText: String,
        sourceLanguage: String,
        contextTag: String?,
        customContext: String?,
        createIfMissing: Bool
    ) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        let normalizedLanguage = TranslationIdentity.normalizedSourceLanguage(sourceLanguage)
        let normalizedTag = (contextTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCustom = (customContext ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()

        if let existingIndex = phrases.firstIndex(where: {
            $0.sourceText == trimmedText && $0.sourceLanguage == normalizedLanguage
        }) {
            var phrase = phrases[existingIndex]
            if let variantIndex = phrase.variants.firstIndex(where: {
                $0.matches(contextTag: normalizedTag, customContext: normalizedCustom)
            }) {
                phrase.variants[variantIndex].translatedText = translatedText
                phrase.variants[variantIndex].timestamp = now
            } else {
                phrase.variants.append(
                    RecentTranslationVariant(
                        contextTag: normalizedTag,
                        customContext: normalizedCustom,
                        translatedText: translatedText,
                        timestamp: now
                    )
                )
            }
            phrase.currentContextTag = normalizedTag
            phrase.currentCustomContext = normalizedCustom

            if createIfMissing {
                phrase.timestamp = now
                phrases.remove(at: existingIndex)
                phrases.insert(phrase, at: 0)
            } else {
                phrases[existingIndex] = phrase
            }
        } else {
            guard createIfMissing else { return }
            let variant = RecentTranslationVariant(
                contextTag: normalizedTag,
                customContext: normalizedCustom,
                translatedText: translatedText,
                timestamp: now
            )
            let phrase = RecentPhrase(
                sourceText: trimmedText,
                sourceLanguage: normalizedLanguage,
                variants: [variant],
                currentContextTag: normalizedTag,
                currentCustomContext: normalizedCustom,
                timestamp: now
            )
            phrases.insert(phrase, at: 0)
        }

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
