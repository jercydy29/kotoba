import Foundation

enum TranslationResponseParser {
    private struct RawSection {
        let kind: TranslationSectionKind
        let content: String
        let vocabularyItems: [TranslationVocabularyItem]
        /// Precomputed furigana tokens for this section (currently only the Japanese
        /// output), supplied by the translation server's morphological analyzer.
        var furiganaTokens: [ExampleSentence.FuriganaToken]? = nil
    }

    /// One server-provided furigana token: surface + hiragana reading (`r` is absent
    /// or empty for pure kana). Mirrors the offline analyzer's `{s, r}` shape.
    private struct ServerFuriganaToken: Decodable {
        let s: String
        let r: String?
    }

    private struct TranslationPayload: Decodable {
        let correctedEnglish: String
        let japanese: String
        let furigana: String
        let furiganaTokens: [ExampleSentence.FuriganaToken]
        let reading: String
        let vocabulary: [TranslationVocabularyItem]

        private enum CodingKeys: String, CodingKey {
            case correctedEnglish
            case corrected_english
            case japanese
            case furigana
            case furiganaTokens
            case furigana_tokens
            case reading
            case howToRead
            case how_to_read
            case vocabulary
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            correctedEnglish = Self.decodeString(
                from: container,
                keys: [.correctedEnglish, .corrected_english]
            )
            japanese = Self.decodeString(from: container, keys: [.japanese])
            furigana = Self.decodeString(from: container, keys: [.furigana])
            furiganaTokens = Self.decodeFuriganaTokens(
                from: container,
                keys: [.furiganaTokens, .furigana_tokens]
            )
            reading = Self.decodeString(from: container, keys: [.reading, .howToRead, .how_to_read])
            vocabulary = (try? container.decode([TranslationVocabularyItem].self, forKey: .vocabulary)) ?? []
        }

        private static func decodeFuriganaTokens(
            from container: KeyedDecodingContainer<CodingKeys>,
            keys: [CodingKeys]
        ) -> [ExampleSentence.FuriganaToken] {
            for key in keys {
                guard let raw = try? container.decode([ServerFuriganaToken].self, forKey: key) else {
                    continue
                }
                return raw.compactMap { token in
                    let surface = token.s.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !surface.isEmpty else { return nil }
                    let reading = token.r?.trimmingCharacters(in: .whitespacesAndNewlines)
                    return ExampleSentence.FuriganaToken(
                        surface: surface,
                        reading: (reading?.isEmpty ?? true) ? nil : reading
                    )
                }
            }
            return []
        }

        private static func decodeString(
            from container: KeyedDecodingContainer<CodingKeys>,
            keys: [CodingKeys]
        ) -> String {
            for key in keys {
                if let value = try? container.decode(String.self, forKey: key) {
                    return value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return ""
        }
    }

    struct TranslationVocabularyItem: Decodable, Sendable {
        let word: String
        let reading: String
        let meaning: String

        private enum CodingKeys: String, CodingKey {
            case word
            case reading
            case meaning
        }

        init(word: String, reading: String, meaning: String) {
            self.word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            self.reading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
            self.meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                word: (try? container.decode(String.self, forKey: .word)) ?? "",
                reading: (try? container.decode(String.self, forKey: .reading)) ?? "",
                meaning: (try? container.decode(String.self, forKey: .meaning)) ?? ""
            )
        }
    }

    static func parseSections(
        from text: String,
        enrichContent: Bool = true
    ) -> [TranslationSection] {
        let rawSections = rawSections(from: text)

        if rawSections.isEmpty && !text.isEmpty {
            return [makeTranslationSection(
                kind: .plain,
                content: text.trimmingCharacters(in: .whitespacesAndNewlines),
                includeFurigana: enrichContent
            )]
        }

        let vocabularySection = rawSections.first { $0.kind == .vocabulary }
        let japaneseContent = rawSections.first { $0.kind == .japanese }?.content ?? ""
        let vocabularyEntries = vocabularyEntries(
            from: vocabularySection,
            japaneseContent: japaneseContent,
            resolveFavorites: enrichContent
        )
        let preferredFuriganaReadings = enrichContent ? furiganaReadingMap(from: vocabularyEntries) : [:]

        return rawSections.map { section in
            makeTranslationSection(
                kind: section.kind,
                content: section.content,
                vocabularyEntries: section.kind == .vocabulary ? vocabularyEntries : [],
                preferredFuriganaReadings: preferredFuriganaReadings,
                precomputedFurigana: section.furiganaTokens,
                includeFurigana: enrichContent
            )
        }
    }

    static func content(_ kind: TranslationSectionKind, from text: String) -> String {
        rawSections(from: text)
            .first { $0.kind == kind }?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func preview(from text: String) -> String {
        let japanese = content(.japanese, from: text)
        if !japanese.isEmpty {
            return normalizePreview(japanese)
        }

        return normalizePreview(fallbackPreview(from: text))
    }

    private static func rawSections(from text: String) -> [RawSection] {
        if let payload = jsonPayload(from: text) {
            return rawSections(from: payload)
        }

        return markerSections(from: text)
    }

    private static func jsonPayload(from text: String) -> TranslationPayload? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "{",
              let data = trimmed.data(using: .utf8) else {
            return nil
        }

        return try? JSONDecoder().decode(TranslationPayload.self, from: data)
    }

    private static func rawSections(from payload: TranslationPayload) -> [RawSection] {
        [
            RawSection(kind: .correctedEnglish, content: payload.correctedEnglish, vocabularyItems: []),
            RawSection(
                kind: .japanese,
                content: payload.japanese,
                vocabularyItems: [],
                furiganaTokens: payload.furiganaTokens.isEmpty ? nil : payload.furiganaTokens
            ),
            RawSection(kind: .furigana, content: payload.furigana, vocabularyItems: []),
            RawSection(kind: .reading, content: payload.reading, vocabularyItems: []),
            RawSection(
                kind: .vocabulary,
                content: payload.vocabulary
                    .map { "\($0.word) (\($0.reading)) — \($0.meaning)" }
                    .joined(separator: "\n"),
                vocabularyItems: payload.vocabulary
            )
        ].filter { section in
            !section.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !section.vocabularyItems.isEmpty
        }
    }

    private static func markerSections(from text: String) -> [RawSection] {
        let kinds = TranslationSectionKind.ordered
        var rawSections: [RawSection] = []

        for (index, kind) in kinds.enumerated() {
            guard let startRange = text.range(of: kind.marker) else { continue }
            let contentStart = startRange.upperBound
            let laterMarkers = kinds.dropFirst(index + 1)
                .compactMap { nextKind in
                    text.range(of: nextKind.marker, range: contentStart..<text.endIndex)?.lowerBound
                }
            let contentEnd = laterMarkers.min() ?? text.endIndex
            let content = text[contentStart..<contentEnd]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !content.isEmpty {
                rawSections.append(RawSection(kind: kind, content: content, vocabularyItems: []))
            }
        }

        return rawSections
    }

    private static func makeTranslationSection(
        kind: TranslationSectionKind,
        content: String,
        vocabularyEntries: [VocabularyEntry] = [],
        preferredFuriganaReadings: [String: String] = [:],
        precomputedFurigana: [ExampleSentence.FuriganaToken]? = nil,
        includeFurigana: Bool = true
    ) -> TranslationSection {
        let furiganaTokens: [ExampleSentence.FuriganaToken]? = {
            guard kind == .japanese else { return nil }
            guard includeFurigana else { return [] }

            // Prefer the server's deterministic tokens; fall back to the on-device
            // tokenizer only when they're absent.
            if let precomputedFurigana,
               let split = SentenceFuriganaTokenizer.precomputedTokens(
                   from: precomputedFurigana,
                   preferredReadings: preferredFuriganaReadings
               ) {
                return split
            }

            return SentenceFuriganaTokenizer.tokens(
                in: content,
                preferredReadings: preferredFuriganaReadings,
                compoundReadingProvider: DictionaryDatabase.shared.furiganaReading
            )
        }()

        return TranslationSection(
            kind: kind,
            content: content,
            furiganaTokens: furiganaTokens,
            vocabularyEntries: vocabularyEntries
        )
    }

    private static func vocabularyEntries(
        from section: RawSection?,
        japaneseContent: String,
        resolveFavorites: Bool
    ) -> [VocabularyEntry] {
        guard let section else { return [] }

        if !section.vocabularyItems.isEmpty {
            let items = resolveFavorites
                ? contextualVocabularyItems(section.vocabularyItems, japaneseContent: japaneseContent)
                : section.vocabularyItems
            return items.enumerated().map { index, item in
                makeVocabularyEntry(
                    index: index,
                    word: item.word,
                    reading: item.reading,
                    meaning: item.meaning,
                    resolveFavorites: resolveFavorites
                )
            }
        }

        return parseVocabularyEntries(from: section.content, resolveFavorites: resolveFavorites)
    }

    /// Models occasionally split a useful expression into a noun and an ambiguous
    /// kana verb (for example, 汗 + かく). Merge only when the sentence uses the
    /// pair, their meanings overlap, and the bundled dictionary confirms the
    /// complete object-verb expression.
    private static func contextualVocabularyItems(
        _ items: [TranslationVocabularyItem],
        japaneseContent: String
    ) -> [TranslationVocabularyItem] {
        guard items.count >= 2, !japaneseContent.isEmpty else { return items }

        var result: [TranslationVocabularyItem] = []
        var index = 0

        while index < items.count {
            guard index + 1 < items.count,
                  let expression = objectVerbExpression(
                    object: items[index],
                    verb: items[index + 1],
                    japaneseContent: japaneseContent
                  ) else {
                result.append(items[index])
                index += 1
                continue
            }

            result.append(expression)
            index += 2
        }

        return result
    }

    private static func objectVerbExpression(
        object: TranslationVocabularyItem,
        verb: TranslationVocabularyItem,
        japaneseContent: String
    ) -> TranslationVocabularyItem? {
        let objectWord = object.word.trimmingCharacters(in: .whitespacesAndNewlines)
        let verbWord = verb.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !objectWord.isEmpty,
              !verbWord.isEmpty,
              meaningsOverlap(object.meaning, verb.meaning),
              sentenceContainsObjectVerb(japaneseContent, object: objectWord, verb: verbWord) else {
            return nil
        }

        let expression = "\(objectWord)を\(verbWord)"
        let expressionReading = [
            hiraganaReading(from: object.reading),
            "を",
            hiraganaReading(from: verb.reading)
        ].joined()
        guard let resolved = DictionaryDatabase.shared.resolveVocabulary(
            word: expression,
            reading: expressionReading,
            meaning: verb.meaning
        ) else {
            return nil
        }

        let resolvedForms = [resolved.word] + resolved.otherForms.map(\.word)
        guard resolvedForms.contains(expression) else { return nil }

        return TranslationVocabularyItem(
            word: expression,
            reading: resolved.reading,
            meaning: verb.meaning
        )
    }

    private static func sentenceContainsObjectVerb(
        _ sentence: String,
        object: String,
        verb: String
    ) -> Bool {
        let compactSentence = sentence.filter { !$0.isWhitespace }
        return compactSentence.contains("\(object)\(verb)")
            || compactSentence.contains("\(object)を\(verb)")
    }

    private static func meaningsOverlap(_ lhs: String, _ rhs: String) -> Bool {
        let lhsTerms = meaningTerms(lhs)
        let rhsTerms = meaningTerms(rhs)
        return !lhsTerms.isDisjoint(with: rhsTerms)
    }

    private static func meaningTerms(_ meaning: String) -> Set<String> {
        let ignored: Set<String> = ["a", "an", "the", "to"]
        let terms = meaning
            .lowercased()
            .split { !$0.isLetter }
            .map(String.init)
            .filter { $0.count > 1 && !ignored.contains($0) }
        return Set(terms)
    }

    private static func parseVocabularyEntries(
        from content: String,
        resolveFavorites: Bool = true
    ) -> [VocabularyEntry] {
        content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { index, entry in
                let parsed = parseVocabEntry(entry)
                return makeVocabularyEntry(
                    index: index,
                    word: parsed.word,
                    reading: parsed.reading,
                    meaning: parsed.meaning,
                    resolveFavorites: resolveFavorites
                )
            }
    }

    private static func makeVocabularyEntry(
        index: Int,
        word: String,
        reading: String,
        meaning: String,
        resolveFavorites: Bool
    ) -> VocabularyEntry {
        // The server sometimes returns the reading as romaji; show it as hiragana
        // for consistency. Words written entirely in kana need no reading at all.
        let normalizedReading = hiraganaReading(from: reading)
        let displayReading = containsKanji(word) ? normalizedReading : ""

        let favoriteWord = resolveFavorites
            ? favoriteWordFields(word: word, reading: normalizedReading, meaning: meaning)
            : (word: word, reading: normalizedReading, meaning: meaning)

        return VocabularyEntry(
            index: index,
            word: word,
            reading: displayReading,
            meaning: meaning,
            favoriteWord: favoriteWord.word,
            favoriteReading: favoriteWord.reading,
            favoriteMeaning: favoriteWord.meaning
        )
    }

    /// Converts a romaji reading to hiragana. Readings already written in kana or
    /// kanji are left untouched (`RomajiNormalizer` only maps Latin romaji and
    /// returns an empty result for non-Latin input).
    private static func hiraganaReading(from reading: String) -> String {
        let trimmed = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return RomajiNormalizer.kanaForms(for: trimmed).first ?? trimmed
    }

    private static func containsKanji(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x3400...0x9FFF).contains(value)   // CJK Unified (+ Ext A)
                || (0xF900...0xFAFF).contains(value)   // CJK Compatibility
                || (0x20000...0x2FA1F).contains(value) // CJK Ext B–F
                || value == 0x3005                     // 々 iteration mark
        }
    }

    private static func parseVocabEntry(_ entry: String) -> (word: String, reading: String, meaning: String) {
        var cleaned = entry
        if let first = cleaned.first, "•-–—*·".contains(first) {
            cleaned = String(cleaned.dropFirst()).trimmingCharacters(in: .whitespaces)
        }

        var word = cleaned
        var reading = ""
        var meaning = ""

        for separator in [" — ", " – ", " - "] {
            if let range = cleaned.range(of: separator) {
                word = String(cleaned[cleaned.startIndex..<range.lowerBound])
                meaning = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        if let parenStart = word.range(of: "("),
           let parenEnd = word.range(of: ")", range: parenStart.upperBound..<word.endIndex) {
            reading = String(word[parenStart.upperBound..<parenEnd.lowerBound])
            word = String(word[word.startIndex..<parenStart.lowerBound]).trimmingCharacters(in: .whitespaces)
        }

        return (word, reading, meaning)
    }

    private static func favoriteWordFields(
        word: String,
        reading: String,
        meaning: String
    ) -> (word: String, reading: String, meaning: String) {
        guard let resolvedWord = DictionaryDatabase.shared.resolveVocabulary(
            word: word,
            reading: reading,
            meaning: meaning
        ) else {
            return (word, reading, meaning)
        }

        let context = VocabularyDetailContext(word: word, reading: reading, meaning: meaning)
        guard !context.shouldUseGeneratedDetail(resolvedWord: resolvedWord) else {
            return (word, reading, meaning)
        }

        let resolvedMeaning = resolvedWord.senses.first?.definitions.first ?? meaning
        return (resolvedWord.word, resolvedWord.reading, resolvedMeaning)
    }

    private static func furiganaReadingMap(from entries: [VocabularyEntry]) -> [String: String] {
        entries.reduce(into: [:]) { readings, entry in
            addFuriganaReading(word: entry.word, reading: entry.reading, to: &readings)
            addFuriganaReading(word: entry.favoriteWord, reading: entry.favoriteReading, to: &readings)
        }
    }

    private static func addFuriganaReading(
        word: String,
        reading: String,
        to readings: inout [String: String]
    ) {
        let trimmedWord = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedWord.isEmpty,
              !trimmedReading.isEmpty,
              trimmedWord != trimmedReading else {
            return
        }

        readings[trimmedWord] = trimmedReading
    }

    private static func fallbackPreview(from text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { line in
                !line.isEmpty &&
                    !TranslationSectionKind.ordered.contains { line.contains($0.marker) }
            } ?? text
    }

    private static func normalizePreview(_ text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
