import Foundation
import GRDB

// MARK: - Search History (moved from JishoService.swift)

struct SearchHistoryEntry: Codable, Identifiable {
    let id: UUID
    let query: String
    let date: Date

    init(id: UUID = UUID(), query: String, date: Date = Date()) {
        self.id = id
        self.query = query
        self.date = date
    }
}

struct SearchHistoryDateGroup: Identifiable {
    let date: Date
    let entries: [SearchHistoryEntry]

    var id: Date { date }
}

class SearchHistoryStore: ObservableObject {
    static let shared = SearchHistoryStore()

    @Published private(set) var entries: [SearchHistoryEntry] = []
    @Published private(set) var groupedEntries: [SearchHistoryDateGroup] = []
    private let key: String?
    private let maxEntries: Int

    private init(
        entries: [SearchHistoryEntry] = [],
        key: String? = "searchHistoryV1",
        maxEntries: Int = 100
    ) {
        self.key = key
        self.maxEntries = maxEntries

        if let key,
           entries.isEmpty,
           let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SearchHistoryEntry].self, from: data) {
            self.entries = decoded
        } else {
            self.entries = entries
        }
        refreshGroupedEntries()
    }

    #if DEBUG
    static func preview(entries: [SearchHistoryEntry]) -> SearchHistoryStore {
        SearchHistoryStore(entries: entries, key: nil)
    }
    #endif

    func add(_ query: String) {
        entries.removeAll { $0.query.lowercased() == query.lowercased() }
        entries.insert(SearchHistoryEntry(query: query), at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    func remove(_ entry: SearchHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    private func refreshGroupedEntries() {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { entry in
            calendar.startOfDay(for: entry.date)
        }
        groupedEntries = grouped
            .sorted { $0.key > $1.key }
            .map { SearchHistoryDateGroup(date: $0.key, entries: $0.value) }
    }

    private func save() {
        refreshGroupedEntries()
        guard let key else { return }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - Models

struct JishoWord: Codable, Sendable {
    let slug: String
    let word: String
    let reading: String
    let isCommon: Bool
    let jlptLevel: String?
    let senses: [Sense]
    let relatedWords: [String]
    let otherForms: [OtherForm]
    /// JMdict frequency priority (0 when unranked). Search ranking only, so it is
    /// left out of Codable and saved words decode unchanged.
    var priority: Int = 0

    private enum CodingKeys: String, CodingKey {
        case slug, word, reading, isCommon, jlptLevel, senses, relatedWords, otherForms
    }

    struct Sense: Codable, Sendable {
        let definitions: [String]
        let partsOfSpeech: [String]
        let info: [String]
    }

    struct OtherForm: Codable, Sendable {
        let word: String
        let reading: String
    }
}

extension JishoWord.Sense {
    /// Short learner labels for display, such as "Noun" or "Na-adjective". Conjugation and
    /// matching keep using the dictionary's own `partsOfSpeech`.
    var displayPartsOfSpeech: [String] {
        var seen = Set<String>()
        return partsOfSpeech.map(PartOfSpeechLabel.label(for:)).filter { seen.insert($0).inserted }
    }
}

/// Turns JMdict part-of-speech descriptions, such as "noun (common) (futsuumeishi)", into the
/// short labels learner dictionaries like Jisho use.
enum PartOfSpeechLabel {
    static func label(for description: String) -> String {
        if let label = labels[description] { return label }
        if description.hasSuffix("(archaic)") {
            if description.contains("verb") { return "Archaic verb" }
            if description.contains("adjective") { return "Archaic adjective" }
        }
        // Otherwise drop a romanized Japanese term in parentheses, such as "(fukushi)".
        let trimmed = description.replacingOccurrences(of: #"\s*\([a-z]+\)"#, with: "", options: .regularExpression)
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    private static let labels: [String: String] = [
        "noun (common) (futsuumeishi)": "Noun",
        "noun or participle which takes the aux. verb suru": "Suru verb",
        "suru verb - included": "Suru verb",
        "suru verb - special class": "Suru verb (special)",
        "expressions (phrases, clauses, etc.)": "Expression",
        "nouns which may take the genitive case particle 'no'": "No-adjective",
        "adjectival nouns or quasi-adjectives (keiyodoshi)": "Na-adjective",
        "archaic/formal form of na-adjective": "Na-adjective (archaic)",
        "adjective (keiyoushi)": "I-adjective",
        "adjective (keiyoushi) - yoi/ii class": "I-adjective (ii/yoi)",
        "'taru' adjective": "Taru-adjective",
        "pre-noun adjectival (rentaishi)": "Pre-noun adjective",
        "noun or verb acting prenominally": "Pre-noun",
        "adverb (fukushi)": "Adverb",
        "adverb taking the 'to' particle": "Adverb (takes と)",
        "noun, used as a suffix": "Noun (suffix)",
        "noun, used as a prefix": "Noun (prefix)",
        "interjection (kandoushi)": "Interjection",
        "numeric": "Number",
        "Ichidan verb - zuru verb (alternative form of -jiru verbs)": "Ichidan verb (-zuru)",
        "Ichidan verb - kureru special class": "Ichidan verb (kureru)",
        "Godan verb with 'u' ending": "Godan verb (-u)",
        "Godan verb with 'u' ending (special class)": "Godan verb (-u, special)",
        "Godan verb with 'ku' ending": "Godan verb (-ku)",
        "Godan verb with 'gu' ending": "Godan verb (-gu)",
        "Godan verb with 'su' ending": "Godan verb (-su)",
        "Godan verb with 'tsu' ending": "Godan verb (-tsu)",
        "Godan verb with 'nu' ending": "Godan verb (-nu)",
        "Godan verb with 'bu' ending": "Godan verb (-bu)",
        "Godan verb with 'mu' ending": "Godan verb (-mu)",
        "Godan verb with 'ru' ending": "Godan verb (-ru)",
        "Godan verb with 'ru' ending (irregular verb)": "Godan verb (-ru, irregular)",
        "Godan verb - Iku/Yuku special class": "Godan verb (iku)",
        "Godan verb - -aru special class": "Godan verb (-aru)",
        "Kuru verb - special class": "Kuru verb",
        "su verb - precursor to the modern suru": "Su verb (archaic)",
        "irregular ru verb, plain form ends with -ri": "Irregular verb (-ri)",
        "irregular nu verb": "Irregular verb (-nu)",
        "verb unspecified": "Verb"
    ]
}

struct DictionarySearchMatch: Identifiable, Sendable {
    let word: JishoWord
    let displayWord: String
    let displayReading: String

    var id: String {
        "\(word.slug)|\(displayWord)|\(displayReading)"
    }
}

struct DictionarySearchResults: Sendable {
    let primaryMatches: [DictionarySearchMatch]
    let partialMatches: [DictionarySearchMatch]
    let kanjiMatch: KanjiDetail?
    /// When true, the matches are the content words of a multi-word phrase rather
    /// than results for a single headword, so the UI labels the section accordingly.
    let isPhraseBreakdown: Bool

    init(
        primaryMatches: [DictionarySearchMatch],
        partialMatches: [DictionarySearchMatch],
        kanjiMatch: KanjiDetail? = nil,
        isPhraseBreakdown: Bool = false
    ) {
        self.primaryMatches = primaryMatches
        self.partialMatches = partialMatches
        self.kanjiMatch = kanjiMatch
        self.isPhraseBreakdown = isPhraseBreakdown
    }

    static let empty = DictionarySearchResults(primaryMatches: [], partialMatches: [], kanjiMatch: nil)

    var allMatches: [JishoWord] {
        (primaryMatches + partialMatches).map(\.word)
    }

    var isEmpty: Bool {
        primaryMatches.isEmpty && partialMatches.isEmpty && kanjiMatch == nil
    }

    func attaching(kanjiMatch: KanjiDetail?) -> DictionarySearchResults {
        DictionarySearchResults(
            primaryMatches: primaryMatches,
            partialMatches: partialMatches,
            kanjiMatch: kanjiMatch,
            isPhraseBreakdown: isPhraseBreakdown
        )
    }
}

enum DictionarySearchMode: Equatable {
    case fast
    case comprehensive
}

struct KanjiCompound: Identifiable, Hashable, Sendable {
    let word: String
    let reading: String
    let meanings: [String]

    var id: String {
        "\(word)|\(reading)"
    }
}

struct KanjiDetail: Identifiable, Hashable, Sendable {
    let kanji: String
    let grade: Int?
    let strokeCount: Int?
    let meanings: [String]
    let kunReadings: [String]
    let onReadings: [String]
    let nanoriReadings: [String]
    let jlptLevel: String?
    let frequency: Int?
    let radicalNumber: Int?
    let compounds: [KanjiCompound]
    let kanjiVGSVG: String?
    let isExpanded: Bool

    var id: String {
        kanji
    }

    var radicalDisplay: String? {
        guard let radicalNumber, radicalNumber > 0 else { return nil }
        return Self.kangxiRadicals[safe: radicalNumber - 1].map { "\($0) (\(radicalNumber))" } ?? "Radical \(radicalNumber)"
    }

    private static let kangxiRadicals = Array(
        "一丨丶丿乙亅二亠人儿入八冂冖冫几凵刀力勹匕匚匸十卜卩厂厶又口囗土士夂夊夕大女子宀寸小尢尸屮山巛工己巾干幺广廴廾弋弓彐彡彳心戈戶手支攴文斗斤方无日曰月木欠止歹殳毋比毛氏气水火爪父爻爿片牙牛犬玄玉瓜瓦甘生用田疋疒癶白皮皿目矛矢石示禸禾穴立竹米糸缶网羊羽老而耒耳聿肉臣自至臼舌舛舟艮色艸虍虫血行衣襾見角言谷豆豕豸貝赤走足身車辛辰辵邑酉釆里金長門阜隶隹雨青非面革韋韭音頁風飛食首香馬骨高髟鬥鬯鬲鬼魚鳥鹵鹿麥麻黃黍黑黹黽鼎鼓鼠鼻齊齒龍龜龠"
    )
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard indices.contains(index) else { return nil }
        return self[index]
    }
}

struct ExampleSentence: Sendable {
    struct FuriganaToken: Equatable, Sendable {
        let surface: String
        let reading: String?
    }

    let japanese: String
    let english: String
    let furiganaTokens: [FuriganaToken]

    init(
        japanese: String,
        english: String,
        furiganaTokens: [FuriganaToken] = []
    ) {
        self.japanese = japanese
        self.english = english
        self.furiganaTokens = furiganaTokens
    }

    init(
        japanese: String,
        english: String,
        generatingFuriganaWith compoundReadingProvider: ((String) -> String?)?
    ) {
        self.init(
            japanese: japanese,
            english: english,
            furiganaTokens: SentenceFuriganaTokenizer.tokens(
                in: japanese,
                compoundReadingProvider: compoundReadingProvider
            )
        )
    }
}

private struct ExampleSentenceCacheKey: Hashable {
    let word: String
    let reading: String
    let preferredForm: String
    let limit: Int
}

private final class ExampleSentenceMemoryCache: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ExampleSentenceCacheKey: [ExampleSentence]] = [:]
    private var order: [ExampleSentenceCacheKey] = []
    private let maxEntries: Int

    init(maxEntries: Int = 128) {
        self.maxEntries = maxEntries
    }

    func value(for key: ExampleSentenceCacheKey) -> [ExampleSentence]? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    func insert(_ value: [ExampleSentence], for key: ExampleSentenceCacheKey) {
        lock.lock()
        defer { lock.unlock() }

        if storage[key] == nil {
            order.append(key)
        }
        storage[key] = value

        while order.count > maxEntries, let oldest = order.first {
            order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }
}

enum SentenceFuriganaTokenizer {
    #if DEBUG
    static func mergeCompoundReadingsForTesting(
        in tokens: [ExampleSentence.FuriganaToken],
        compoundReadingProvider: ((String) -> String?)? = nil
    ) -> [ExampleSentence.FuriganaToken] {
        mergeCompoundReadings(in: tokens, compoundReadingProvider: compoundReadingProvider)
    }
    #endif

    /// Decodes precomputed furigana tokens (built offline by a morphological analyzer)
    /// stored as a JSON array of `{"s": surface, "r": reading?}` objects, where `r` is the
    /// hiragana reading of a surface that contains kanji and absent/null for pure kana.
    /// The tested `splitKanaAffixes` step then peels okurigana off each kanji so ruby sits
    /// only over the kanji (e.g. {来てる, きてる} → 来=き + てる). Returns `nil` if the JSON
    /// is missing or malformed so the caller can fall back to the heuristic tokenizer.
    static func precomputedTokens(fromJSON json: String) -> [ExampleSentence.FuriganaToken]? {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        let tokens: [ExampleSentence.FuriganaToken] = raw.compactMap { entry in
            guard let surface = entry["s"] as? String, !surface.isEmpty else { return nil }
            let reading = (entry["r"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return ExampleSentence.FuriganaToken(surface: surface, reading: reading)
        }

        return precomputedTokens(from: tokens)
    }

    /// Finalizes precomputed per-morpheme tokens (from the offline analyzer or the
    /// translation server) by reconciling them against the vocabulary-card readings and
    /// then peeling okurigana off each kanji via `splitKanaAffixes`.
    /// Returns `nil` for an empty input so callers can fall back to the heuristic tokenizer.
    ///
    /// A morphological analyzer (kuromoji/IPADIC on the server) picks the statistically
    /// common reading and so misreads ambiguous kanji in idioms — e.g. 郷 in 郷に入っては…
    /// comes back さと (village) when the proverb needs ごう. The vocabulary card already
    /// carries the correct reading (郷=ごう), so `applyPreferredReadings` lets the card win
    /// and stops the ruby from contradicting its own card. Exact vocabulary surfaces win,
    /// and kana-suffixed inflections can also borrow their base stem readings (強い -> 強=つよ)
    /// so analyzer onyomi guesses do not leak into visible ruby.
    static func precomputedTokens(
        from tokens: [ExampleSentence.FuriganaToken],
        preferredReadings: [String: String] = [:]
    ) -> [ExampleSentence.FuriganaToken]? {
        guard !tokens.isEmpty else { return nil }
        return splitKanaAffixes(
            in: applyContextualReadings(
                to: applyPreferredReadings(preferredReadings, to: tokens)
            )
        )
    }

    static func tokens(
        in text: String,
        preferredReadings: [String: String] = [:],
        compoundReadingProvider: ((String) -> String?)? = nil
    ) -> [ExampleSentence.FuriganaToken] {
        let sentence = text as NSString
        guard sentence.length > 0 else { return [] }

        let locale = Locale(identifier: "ja") as NSLocale
        let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault,
            sentence,
            CFRange(location: 0, length: sentence.length),
            kCFStringTokenizerUnitWordBoundary,
            locale
        )
        guard let tokenizer else {
            return [ExampleSentence.FuriganaToken(surface: text, reading: nil)]
        }

        var furiganaTokens: [ExampleSentence.FuriganaToken] = []
        var tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)

        while tokenType.rawValue != 0 {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let token = sentence.substring(with: NSRange(location: range.location, length: range.length))
            furiganaTokens.append(
                ExampleSentence.FuriganaToken(
                    surface: token,
                    reading: reading(for: token, tokenizer: tokenizer)
                )
            )
            tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
        }

        if furiganaTokens.isEmpty {
            return [ExampleSentence.FuriganaToken(surface: text, reading: nil)]
        }

        return splitKanaAffixes(
            in: applyContextualReadings(
                to: applyPreferredReadings(
                    preferredReadings,
                    to: applyDictionaryReadings(
                        to: mergeCompoundReadings(
                            in: furiganaTokens,
                            compoundReadingProvider: compoundReadingProvider
                        ),
                        readingProvider: compoundReadingProvider
                    )
                )
            )
        )
    }

    private static func applyContextualReadings(
        to tokens: [ExampleSentence.FuriganaToken]
    ) -> [ExampleSentence.FuriganaToken] {
        tokens.enumerated().map { index, token in
            guard let reading = contextualSingleKanjiReading(
                for: token.surface,
                before: tokens[safe: index + 1]?.surface
            ) else {
                return token
            }

            return ExampleSentence.FuriganaToken(surface: token.surface, reading: reading)
        }
    }

    private static func applyDictionaryReadings(
        to tokens: [ExampleSentence.FuriganaToken],
        readingProvider: ((String) -> String?)?
    ) -> [ExampleSentence.FuriganaToken] {
        guard let readingProvider else { return tokens }

        return tokens.enumerated().map { index, token in
            guard containsKanji(token.surface),
                  let reading = dictionaryReading(
                    for: token.surface,
                    before: tokens[safe: index + 1]?.surface,
                    currentReading: token.reading,
                    readingProvider: readingProvider
                  ),
                  !reading.isEmpty else {
                return token
            }

            return ExampleSentence.FuriganaToken(surface: token.surface, reading: reading)
        }
    }

    private static func dictionaryReading(
        for surface: String,
        before nextSurface: String?,
        currentReading: String?,
        readingProvider: (String) -> String?
    ) -> String? {
        if let irregularReading = irregularVerbStemReading(
            for: surface,
            before: nextSurface,
            readingProvider: readingProvider
        ) {
            return irregularReading
        }

        if let stemReading = verbStemReading(
            for: surface,
            before: nextSurface,
            matching: currentReading,
            readingProvider: readingProvider
        ) {
            return stemReading
        }

        if let adjectiveStemReading = iAdjectiveStemReading(
            for: surface,
            before: nextSurface,
            readingProvider: readingProvider
        ) {
            return adjectiveStemReading
        }

        if let contextualReading = contextualSingleKanjiReading(for: surface, before: nextSurface) {
            return contextualReading
        }

        if isSingleKanji(surface),
           let currentReading = currentReading?.trimmingCharacters(in: .whitespacesAndNewlines),
           !currentReading.isEmpty {
            return currentReading
        }

        return readingProvider(surface)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func contextualSingleKanjiReading(
        for surface: String,
        before nextSurface: String?
    ) -> String? {
        guard surface == "何" else {
            return nil
        }

        if ["が", "を", "も", "か", "に", "より", "や", "やら"].contains(nextSurface) {
            return "なに"
        }

        if nextSurface?.hasPrefix("見") == true {
            return "なに"
        }

        return nil
    }

    /// A verb whose written kanji stem keeps one surface but changes *reading* across
    /// conjugation — e.g. 来る reads く (来る), き (来て/来ます), or こ (来ない/来られる).
    /// Regular verbs keep a constant kanji reading and are handled by `verbStemReading`;
    /// only these irregulars need a per-form map keyed off the trailing okurigana.
    private struct IrregularKanjiVerb {
        /// Plain-form okurigana, used with the kanji to confirm the verb via the dictionary.
        let dictionaryEnding: String
        /// Expected dictionary reading of `kanji + dictionaryEnding` (guards against
        /// homographs like 来年=らい where 来 is not the verb).
        let dictionaryReading: String
        /// Okurigana-prefix → kanji reading, evaluated in order. List more specific
        /// prefixes first so 来なさい/来ながら (き) win over the generic な-negatives (こ).
        let readingsByOkurigana: [(prefix: String, reading: String)]
    }

    private static let irregularKanjiVerbs: [String: IrregularKanjiVerb] = [
        "来": IrregularKanjiVerb(
            dictionaryEnding: "る",
            dictionaryReading: "くる",
            readingsByOkurigana: [
                ("なさい", "き"),  // polite imperative 来なさい
                ("ながら", "き"),  // 来ながら
                ("な", "こ"),      // negatives: 来ない / 来なかった / 来なく(て)
                ("ま", "き"),      // 来ます / 来ました / 来ません
                ("て", "き"),      // 来て / 来てる / 来ても
                ("た", "き"),      // 来た / 来たら / 来たい
                ("ち", "き"),      // 来ちゃう
                ("ら", "こ"),      // 来られる
                ("さ", "こ"),      // 来させる
                ("よ", "こ"),      // 来よう
                ("い", "こ"),      // 来い
                ("れ", "く"),      // 来れば
                ("る", "く"),      // 来る
            ]
        ),
    ]

    private static func irregularVerbStemReading(
        for surface: String,
        before nextSurface: String?,
        readingProvider: (String) -> String?
    ) -> String? {
        guard let verb = irregularKanjiVerbs[surface],
              let okurigana = nextSurface,
              okurigana.first.map(isKana) == true else {
            return nil
        }

        // Confirm this is the verb (not a homograph) when the dictionary knows its plain
        // form; if the dictionary has no entry, fall through and trust the okurigana.
        if let plainReading = readingProvider(surface + verb.dictionaryEnding)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !plainReading.isEmpty,
           plainReading != verb.dictionaryReading {
            return nil
        }

        return verb.readingsByOkurigana.first { okurigana.hasPrefix($0.prefix) }?.reading
    }

    private static func inflectableStemReading(
        for surface: String,
        before nextSurface: String?,
        matching currentReading: String?,
        readingProvider: (String) -> String?
    ) -> String? {
        verbStemReading(for: surface, before: nextSurface, matching: currentReading, readingProvider: readingProvider)
            ?? iAdjectiveStemReading(for: surface, before: nextSurface, readingProvider: readingProvider)
    }

    private static func verbStemReading(
        for surface: String,
        before nextSurface: String?,
        matching currentReading: String?,
        readingProvider: (String) -> String?
    ) -> String? {
        guard isAllKanji(surface),
              nextSurface?.allSatisfy(isKana) == true,
              let currentReading = currentReading?.trimmingCharacters(in: .whitespacesAndNewlines),
              !currentReading.isEmpty else {
            return nil
        }

        for ending in ["る", "う", "く", "ぐ", "す", "つ", "ぬ", "ぶ", "む"] {
            guard var reading = readingProvider(surface + ending)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  reading.hasSuffix(ending) else {
                continue
            }

            reading.removeLast()
            if reading == currentReading {
                return reading
            }
        }

        return nil
    }

    private static func iAdjectiveStemReading(
        for surface: String,
        before nextSurface: String?,
        readingProvider: (String) -> String?
    ) -> String? {
        guard isAllKanji(surface),
              nextSurface?.allSatisfy(isKana) == true,
              var reading = readingProvider(surface + "い")?.trimmingCharacters(in: .whitespacesAndNewlines),
              reading.hasSuffix("い") else {
            return nil
        }

        reading.removeLast()
        return reading.isEmpty ? nil : reading
    }

    /// Upper bound on how many adjacent tokens a single vocabulary word may span.
    /// Vocabulary keys are short words, so a small window keeps the scan cheap.
    private static let maxPreferredReadingSpan = 8

    private static func applyPreferredReadings(
        _ preferredReadings: [String: String],
        to tokens: [ExampleSentence.FuriganaToken]
    ) -> [ExampleSentence.FuriganaToken] {
        guard !preferredReadings.isEmpty else { return tokens }

        var result: [ExampleSentence.FuriganaToken] = []
        var index = 0

        while index < tokens.count {
            if let match = preferredReadingMatch(
                in: tokens,
                startingAt: index,
                preferredReadings: preferredReadings
            ) {
                let surface = tokens[index..<(index + match.span)]
                    .map(\.surface)
                    .joined()
                result.append(
                    ExampleSentence.FuriganaToken(surface: surface, reading: match.reading)
                )
                index += match.span
                continue
            }

            result.append(tokens[index])
            index += 1
        }

        return result
    }

    /// Finds the longest run of consecutive tokens (starting at `start`) whose combined
    /// surface matches a preferred-reading key, returning the span length and normalized
    /// reading. Apple's tokenizer splits compounds such as この前 into separate kana and
    /// kanji tokens and mis-reads the isolated kanji (前 → ぜん); matching across tokens
    /// lets the vocabulary reading (このまえ) win. The merged token is split back onto its
    /// kanji by `splitKanaAffixes` later in the pipeline.
    private static func preferredReadingMatch(
        in tokens: [ExampleSentence.FuriganaToken],
        startingAt start: Int,
        preferredReadings: [String: String]
    ) -> (span: Int, reading: String)? {
        var combined = ""
        var bestMatch: (span: Int, reading: String)?

        let maxSpan = min(tokens.count - start, maxPreferredReadingSpan)
        for offset in 0..<maxSpan {
            combined += tokens[start + offset].surface
            let surface = combined.trimmingCharacters(in: .whitespacesAndNewlines)
            guard containsKanji(surface),
                  let preferredReading = preferredReading(
                    for: surface,
                    preferredReadings: preferredReadings
                  ),
                  !preferredReading.isEmpty else {
                continue
            }

            bestMatch = (span: offset + 1, reading: preferredReading)
        }

        return bestMatch
    }

    private static func preferredReading(
        for surface: String,
        preferredReadings: [String: String]
    ) -> String? {
        if let rawPreferredReading = preferredReadings[surface],
           let preferredReading = normalizedPreferredReading(rawPreferredReading) {
            return preferredReading
        }

        return inflectedPreferredReading(for: surface, preferredReadings: preferredReadings)
    }

    private static func inflectedPreferredReading(
        for surface: String,
        preferredReadings: [String: String]
    ) -> String? {
        for (preferredSurface, rawPreferredReading) in preferredReadings {
            guard let preferredReading = normalizedPreferredReading(rawPreferredReading),
                  let stem = preferredInflectableStem(
                    surface: preferredSurface,
                    reading: preferredReading
                  ),
                  surface.hasPrefix(stem.surface) else {
                continue
            }

            let suffix = String(surface.dropFirst(stem.surface.count))
            guard suffix.isEmpty || suffix.allSatisfy(isKana) else {
                continue
            }

            return stem.reading + kanaReading(for: suffix)
        }

        return nil
    }

    private static func preferredInflectableStem(
        surface: String,
        reading: String
    ) -> (surface: String, reading: String)? {
        let runs = surfaceRuns(in: surface)
        guard runs.count >= 2,
              let kanaSuffix = runs.last,
              !kanaSuffix.isKanji,
              kanaSuffix.text.allSatisfy(isKana) else {
            return nil
        }

        let suffixReading = kanaReading(for: kanaSuffix.text)
        guard !suffixReading.isEmpty, reading.hasSuffix(suffixReading) else {
            return nil
        }

        let stemSurface = runs.dropLast().map(\.text).joined()
        guard containsKanji(stemSurface) else { return nil }

        var stemReading = reading
        stemReading.removeLast(suffixReading.count)
        return stemReading.isEmpty ? nil : (stemSurface, stemReading)
    }

    private static func normalizedPreferredReading(_ reading: String) -> String? {
        let trimmed = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if containsLatinLetter(trimmed),
           let hiragana = RomajiNormalizer.kanaForms(for: trimmed).first {
            return normalizedKanaReading(hiragana)
        }

        return normalizedKanaReading(trimmed)
    }

    private static func normalizedKanaReading(_ reading: String) -> String? {
        let compact = String(reading.filter { !isReadingSeparator($0) })
        guard !compact.isEmpty,
              compact.allSatisfy(isKana) else {
            return nil
        }

        let converted = NSMutableString(string: compact)
        CFStringTransform(converted, nil, kCFStringTransformHiraganaKatakana, true)

        let normalized = converted as String
        return normalized.isEmpty ? nil : normalized
    }

    private static func containsLatinLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0041...0x005A).contains(scalar.value) ||
                (0x0061...0x007A).contains(scalar.value) ||
                (0x00C0...0x024F).contains(scalar.value)
        }
    }

    private static func isReadingSeparator(_ character: Character) -> Bool {
        if character.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
            return true
        }

        return ["'", "’", "-", "‐", "‑", "‒", "–", "—", "・", "･"].contains(character)
    }

    private static func mergeCompoundReadings(
        in tokens: [ExampleSentence.FuriganaToken],
        compoundReadingProvider: ((String) -> String?)?
    ) -> [ExampleSentence.FuriganaToken] {
        var merged: [ExampleSentence.FuriganaToken] = []
        var index = 0

        while index < tokens.count {
            if index + 1 < tokens.count,
               !shouldKeepRightKanjiSeparate(
                tokens[index + 1],
                before: tokens[safe: index + 2]?.surface,
                compoundReadingProvider: compoundReadingProvider
               ),
               let compound = mergedKanjiCompound(
                tokens[index],
                tokens[index + 1],
                compoundReadingProvider: compoundReadingProvider
               ) {
                merged.append(compound)
                index += 2
                continue
            }

            merged.append(tokens[index])
            index += 1
        }

        return merged
    }

    private static func shouldKeepRightKanjiSeparate(
        _ right: ExampleSentence.FuriganaToken,
        before nextSurface: String?,
        compoundReadingProvider: ((String) -> String?)?
    ) -> Bool {
        guard let compoundReadingProvider,
              let currentReading = right.reading?.trimmingCharacters(in: .whitespacesAndNewlines),
              !currentReading.isEmpty,
              let stemReading = inflectableStemReading(
                for: right.surface,
                before: nextSurface,
                matching: currentReading,
                readingProvider: compoundReadingProvider
              ) else {
            return false
        }

        return currentReading == stemReading
    }

    private static func mergedKanjiCompound(
        _ left: ExampleSentence.FuriganaToken,
        _ right: ExampleSentence.FuriganaToken,
        compoundReadingProvider: ((String) -> String?)?
    ) -> ExampleSentence.FuriganaToken? {
        guard isAllKanji(left.surface),
              isAllKanji(right.surface),
              let leftReading = left.reading,
              let rightReading = right.reading,
              !leftReading.isEmpty,
              !rightReading.isEmpty else {
            return nil
        }

        let surface = left.surface + right.surface
        let reading = compoundReadingProvider?(surface) ?? leftReading + rightReading
        return ExampleSentence.FuriganaToken(surface: surface, reading: reading)
    }

    private static func splitKanaAffixes(
        in tokens: [ExampleSentence.FuriganaToken]
    ) -> [ExampleSentence.FuriganaToken] {
        tokens.flatMap(splitKanaAffixes)
    }

    private static func splitKanaAffixes(
        in token: ExampleSentence.FuriganaToken
    ) -> [ExampleSentence.FuriganaToken] {
        guard let reading = token.reading,
              token.surface.contains(where: isKanji) else {
            return [token]
        }

        let runs = surfaceRuns(in: token.surface)
        var splitTokens: [ExampleSentence.FuriganaToken] = []
        var cursor = Substring(reading)

        for (index, run) in runs.enumerated() {
            if run.isKanji {
                let nextKanaRun = runs[(index + 1)...].first(where: { !$0.isKanji })
                let kanjiReading: String
                if let nextKanaRun {
                    let nextKanaReading = kanaReading(for: nextKanaRun.text)
                    guard !nextKanaReading.isEmpty,
                          let range = matchingKanaRange(
                              for: nextKanaRun.text,
                              normalizedReading: nextKanaReading,
                              in: cursor
                          ) else {
                        return [token]
                    }
                    kanjiReading = String(cursor[..<range.lowerBound])
                    cursor = cursor[range.lowerBound...]
                } else {
                    kanjiReading = String(cursor)
                    cursor = Substring()
                }

                guard !kanjiReading.isEmpty else { return [token] }
                splitTokens.append(
                    ExampleSentence.FuriganaToken(surface: run.text, reading: kanjiReading)
                )
            } else {
                let runReading = kanaReading(for: run.text)
                guard !runReading.isEmpty,
                      let range = matchingKanaRange(
                          for: run.text,
                          normalizedReading: runReading,
                          in: cursor
                      ),
                      range.lowerBound == cursor.startIndex else {
                    return [token]
                }
                splitTokens.append(
                    ExampleSentence.FuriganaToken(surface: run.text, reading: nil)
                )
                cursor = cursor[range.upperBound...]
            }
        }

        guard cursor.isEmpty else { return [token] }
        return splitTokens
    }

    private static func matchingKanaRange(
        for surface: String,
        normalizedReading: String,
        in reading: Substring
    ) -> Range<String.Index>? {
        if let exactRange = reading.range(of: normalizedReading) {
            return exactRange
        }

        let spokenParticle: String?
        switch surface {
        case "は":
            spokenParticle = "わ"
        case "へ":
            spokenParticle = "え"
        case "を":
            spokenParticle = "お"
        default:
            spokenParticle = nil
        }

        guard let spokenParticle else { return nil }
        return reading.range(of: spokenParticle)
    }

    private struct SurfaceRun {
        let text: String
        let isKanji: Bool
    }

    private static func surfaceRuns(in text: String) -> [SurfaceRun] {
        var runs: [SurfaceRun] = []
        var currentText = ""
        var currentIsKanji: Bool?

        for character in text {
            let charIsKanji = isKanji(character)
            if currentIsKanji == nil || currentIsKanji == charIsKanji {
                currentText.append(character)
                currentIsKanji = charIsKanji
            } else {
                if let isKanji = currentIsKanji {
                    runs.append(SurfaceRun(text: currentText, isKanji: isKanji))
                }
                currentText = String(character)
                currentIsKanji = charIsKanji
            }
        }

        if let isKanji = currentIsKanji, !currentText.isEmpty {
            runs.append(SurfaceRun(text: currentText, isKanji: isKanji))
        }

        return runs
    }

    private static func kanaReading(for text: String) -> String {
        guard !text.isEmpty else { return "" }
        guard text.allSatisfy(isKana) else { return "" }

        let converted = NSMutableString(string: text)
        CFStringTransform(converted, nil, kCFStringTransformHiraganaKatakana, true)
        return converted as String
    }

    private static func reading(
        for token: String,
        tokenizer: CFStringTokenizer
    ) -> String? {
        guard containsKanji(token) else { return nil }
        guard let latinReading = CFStringTokenizerCopyCurrentTokenAttribute(
            tokenizer,
            kCFStringTokenizerAttributeLatinTranscription
        ) as? String else {
            return nil
        }

        return latinToHiragana(latinReading)
    }

    private static func latinToHiragana(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let converted = NSMutableString(string: trimmed.lowercased())
        CFStringTransform(converted, nil, kCFStringTransformLatinHiragana, false)

        let normalized = (converted as String)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .replacingOccurrences(of: "-", with: "")

        return normalized.isEmpty ? nil : normalized
    }

    private static func containsKanji(_ text: String) -> Bool {
        text.contains(where: isKanji)
    }

    private static func isAllKanji(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(isKanji)
    }

    private static func isSingleKanji(_ text: String) -> Bool {
        text.count == 1 && text.allSatisfy(isKanji)
    }

    private static func isKanji(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        let value = scalar.value
        return (0x4E00...0x9FFF).contains(value) || (0x3400...0x4DBF).contains(value)
    }

    private static func isKana(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            return (0x3040...0x309F).contains(value) || (0x30A0...0x30FF).contains(value)
        }
    }
}

// MARK: - Database

final class DictionaryDatabase: Sendable {
    static let shared = DictionaryDatabase()

    private static let latinTokenFallbackStopWords: Set<String> = [
        "a", "an", "and", "are", "as", "be", "by", "for", "from", "in", "is",
        "it", "of", "on", "or", "the", "to", "with"
    ]

    private let dbQueue: DatabaseQueue
    private let exampleSentenceCache = ExampleSentenceMemoryCache()
    /// Whether the database has `words.priority` and the `glosses` meaning index
    /// (added by scripts/add_search_ranking_data.py).
    private let hasRankingData: Bool

    private init() {
        guard let databaseURL = Self.bundledDatabaseURL(in: .main) else {
            fatalError("dictionary.db not found in app bundle")
        }
        do {
            dbQueue = try Self.makeDatabaseQueue(at: databaseURL)
            hasRankingData = try Self.detectRankingData(in: dbQueue)
        } catch {
            fatalError("Failed to open dictionary.db: \(error)")
        }
    }

    init(databaseURL: URL) throws {
        dbQueue = try Self.makeDatabaseQueue(at: databaseURL)
        hasRankingData = try Self.detectRankingData(in: dbQueue)
    }

    private static func detectRankingData(in dbQueue: DatabaseQueue) throws -> Bool {
        try dbQueue.read { db in
            try db.tableExists("glosses") && db.columns(in: "words").contains { $0.name == "priority" }
        }
    }

    // MARK: - Search (batched queries — no N+1)

    func search(_ query: String) -> [JishoWord] {
        searchResults(query).allMatches
    }

    func searchResults(_ query: String, mode: DictionarySearchMode = .comprehensive) -> DictionarySearchResults {
        let trimmed = normalizedLookupInput(query)
        guard !trimmed.isEmpty else { return .empty }

        do {
            return try dbQueue.read { db in
                let kanjiMatch = try self.fetchKanjiSummary(for: trimmed, db: db)
                let wordResults: DictionarySearchResults
                switch self.queryKind(for: trimmed) {
                case .latin:
                    wordResults = try self.searchLatin(trimmed, mode: mode, db: db)
                case .japanese, .other:
                    wordResults = try self.searchJapanese(trimmed, mode: mode, db: db)
                }
                return wordResults.attaching(kanjiMatch: kanjiMatch)
            }
        } catch {
            return .empty
        }
    }

    private func fetchKanjiSummary(for query: String, db: Database) throws -> KanjiDetail? {
        guard isSingleKanji(query) else { return nil }
        guard let row = try Row.fetchOne(db, sql: """
            SELECT character, meanings, kun_readings, on_readings, nanori_readings,
                   stroke_count, jlpt_level, grade, frequency, radical_number
            FROM kanji
            WHERE character = ?
        """, arguments: [query]) else {
            return nil
        }
        return makeKanjiDetail(from: row)
    }

    // MARK: - Lookup

    func lookup(_ word: String) -> JishoWord? {
        let trimmed = normalizedLookupInput(word)
        guard !trimmed.isEmpty else { return nil }

        do {
            return try dbQueue.read { db in
                if let word = try self.lookupStrict(trimmed, db: db) {
                    return word
                }

                guard self.queryKind(for: trimmed) == .japanese else {
                    return nil
                }

                let variants = self.lookupVariants(forJapaneseQuery: trimmed)
                for variant in variants.dropFirst() {
                    if let word = try self.lookupStrict(variant, db: db) {
                        return word
                    }
                }

                for variant in variants {
                    if let wordID = try self.fetchWordPrefixIDs(db: db, query: variant, limit: 1).first,
                       let word = try self.fetchWords(db: db, wordIDs: [wordID]).first {
                        return word
                    }
                }

                for variant in variants {
                    if let word = try self.searchJapanese(variant, db: db).allMatches.first {
                        return word
                    }
                }

                if trimmed.count >= 2,
                   let wordID = try self.fetchContainedWordIDs(db: db, query: trimmed, limit: 1, includeReadings: false).first,
                   let word = try self.fetchWords(db: db, wordIDs: [wordID]).first {
                        return word
                }

                return nil
            }
        } catch {
            return nil
        }
    }

    func resolve(_ query: String) -> JishoWord? {
        lookup(query)
    }

    func resolveVocabulary(word: String, reading: String, meaning: String) -> JishoWord? {
        let trimmedWord = normalizedLookupInput(word)
        let trimmedReading = normalizedLookupInput(reading)
        let meaningTerms = meaningHintTerms(from: meaning)

        do {
            let readingMatchedWord = try dbQueue.read { db -> JishoWord? in
                let candidates = try fetchVocabularyReadingCandidates(
                    db: db,
                    word: trimmedWord,
                    reading: trimmedReading
                )

                if !meaningTerms.isEmpty,
                   let hintedWord = bestMeaningHintMatch(in: candidates, terms: meaningTerms) {
                    return hintedWord
                }

                return candidates.first
            }

            if let readingMatchedWord {
                return readingMatchedWord
            }
        } catch {
            // Fall through to normal lookup.
        }

        if !meaningTerms.isEmpty {
            do {
                let hintedWord = try dbQueue.read { db -> JishoWord? in
                    var orderedIDs: [Int64] = []
                    var seen = Set<Int64>()
                    var queriesSeen = Set<String>()

                    let queryVariants = vocabularyKanaVariants(for: trimmedWord)
                        + vocabularyKanaVariants(for: trimmedReading)
                    for query in queryVariants where !query.isEmpty && queriesSeen.insert(query).inserted {
                        appendUniqueIDs(try fetchExactWordIDs(db: db, query: query, limit: 20), to: &orderedIDs, seen: &seen)
                        appendUniqueIDs(try fetchExactOtherFormWordIDs(db: db, query: query, limit: 20), to: &orderedIDs, seen: &seen)
                    }

                    let candidates = try fetchWords(db: db, wordIDs: orderedIDs)
                    return bestMeaningHintMatch(in: candidates, terms: meaningTerms)
                }

                if let hintedWord {
                    return hintedWord
                }
            } catch {
                // Fall through to normal lookup.
            }
        }

        return lookup(trimmedWord) ?? lookup(trimmedReading)
    }

    private func fetchVocabularyReadingCandidates(db: Database, word: String, reading: String) throws -> [JishoWord] {
        guard !word.isEmpty, !reading.isEmpty else { return [] }

        let wordVariants = vocabularyKanaVariants(for: word)
        let readingVariants = vocabularyReadingVariants(for: reading)
        guard !wordVariants.isEmpty, !readingVariants.isEmpty else { return [] }

        var orderedIDs: [Int64] = []
        var seen = Set<Int64>()

        for wordVariant in wordVariants {
            for readingVariant in readingVariants {
                appendUniqueIDs(try fetchExactWordReadingIDs(db: db, word: wordVariant, reading: readingVariant, limit: 20), to: &orderedIDs, seen: &seen)
                appendUniqueIDs(try fetchExactOtherFormWordReadingIDs(db: db, word: wordVariant, reading: readingVariant, limit: 20), to: &orderedIDs, seen: &seen)
            }
        }

        return try fetchWords(db: db, wordIDs: orderedIDs)
    }

    private func vocabularyReadingVariants(for reading: String) -> [String] {
        vocabularyKanaVariants(for: reading)
    }

    private func vocabularyKanaVariants(for text: String) -> [String] {
        var variants: [String] = []
        var seen = Set<String>()

        func append(_ value: String) {
            let normalized = normalizedLookupInput(value)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return }
            variants.append(normalized)
        }

        append(text)
        RomajiNormalizer.kanaForms(for: text).forEach(append)
        kanaOrthographyVariants(for: text).forEach(append)

        return variants
    }

    func furiganaReading(for surface: String) -> String? {
        let trimmed = normalizedLookupInput(surface)
        guard !trimmed.isEmpty else { return nil }

        do {
            return try dbQueue.read { db in
                try furiganaReading(for: trimmed, db: db)
            }
        } catch {
            return nil
        }
    }

    private func furiganaReading(for surface: String, db: Database) throws -> String? {
        if let reading: String = try Row.fetchOne(db, sql: """
            WITH candidates AS (
                SELECT id, reading, is_common
                FROM words
                WHERE word = ? AND reading != ''

                UNION ALL

                SELECT w.id, forms.reading, w.is_common
                FROM other_forms forms
                JOIN words w ON w.id = forms.word_id
                WHERE forms.word = ? AND forms.reading != ''
            )
            SELECT reading
            FROM candidates
            LEFT JOIN senses ON senses.word_id = candidates.id
            GROUP BY reading
            ORDER BY max(is_common) DESC, count(senses.id) DESC, length(reading) ASC
            LIMIT 1
        """, arguments: [surface, surface])?["reading"] {
            return reading
        }

        return nil
    }

    private func lookupStrict(_ query: String, db: Database) throws -> JishoWord? {
        if let wordID = try fetchExactWordID(db: db, query: query)
            ?? fetchExactOtherFormWordID(db: db, query: query),
           let word = try fetchWords(db: db, wordIDs: [wordID]).first {
            return word
        }
        return nil
    }

    private func fetchExactWordID(db: Database, query: String) throws -> Int64? {
        try Row.fetchOne(db, sql: """
            SELECT id
            FROM words
            WHERE word = ? OR reading = ?
            ORDER BY is_common DESC, length(word) ASC
            LIMIT 1
        """, arguments: [query, query])?["id"]
    }

    private func fetchExactOtherFormWordID(db: Database, query: String) throws -> Int64? {
        try Row.fetchOne(db, sql: """
            SELECT w.id
            FROM words w
            JOIN other_forms forms ON forms.word_id = w.id
            WHERE forms.word = ? OR forms.reading = ?
            ORDER BY w.is_common DESC, length(w.word) ASC
            LIMIT 1
        """, arguments: [query, query])?["id"]
    }

    private func meaningHintTerms(from meaning: String) -> [String] {
        let stopWords: Set<String> = [
            "a", "an", "and", "are", "as", "be", "for", "in", "is", "it", "of",
            "on", "or", "the", "to", "with"
        ]
        var seen = Set<String>()

        return normalizeLatinQuery(meaning)
            .split(separator: " ")
            .map(String.init)
            .filter { term in
                term.count > 1 && !stopWords.contains(term)
            }
            .filter { term in
                seen.insert(term).inserted
            }
    }

    private func bestMeaningHintMatch(in candidates: [JishoWord], terms: [String]) -> JishoWord? {
        candidates
            .enumerated()
            .compactMap { index, word -> (word: JishoWord, score: Int, index: Int)? in
                let score = meaningHintScore(for: word, terms: terms)
                guard score > 0 else { return nil }
                return (word, score, index)
            }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                return lhs.index < rhs.index
            }
            .first?
            .word
    }

    private func meaningHintScore(for word: JishoWord, terms: [String]) -> Int {
        var bestScore = 0

        for (senseIndex, sense) in word.senses.enumerated() {
            for (definitionIndex, definition) in sense.definitions.enumerated() {
                let normalizedDefinition = normalizeLatinQuery(definition)
                guard !normalizedDefinition.isEmpty else { continue }

                var score = 0
                for term in terms {
                    if containsWholePhrase(normalizedDefinition, term) {
                        score += 120
                    } else if normalizedDefinition.contains(term) {
                        score += 35
                    }
                }

                guard score > 0 else { continue }
                score += max(0, 60 - senseIndex * 12)
                score += max(0, 24 - definitionIndex * 6)
                if word.isCommon {
                    score += 20
                }
                bestScore = max(bestScore, score)
            }
        }

        return bestScore
    }

    private func fetchFTSWordID(db: Database, query: String) throws -> Int64? {
        let escaped = escapedFTS(query)
        let pattern = "\"\(escaped)\"*"
        return try Row.fetchOne(db, sql: """
            SELECT rowid
            FROM words_fts
            WHERE words_fts MATCH ?
            ORDER BY rank
            LIMIT 1
        """, arguments: [pattern])?["rowid"]
    }

    // MARK: - Batched Fetch (4 queries total instead of 4 * N)

    private enum QueryKind {
        case latin
        case japanese
        case other
    }

    private struct LatinSearchContext {
        let query: String
        let compactQuery: String
        let tokens: [String]
        let isSingleToken: Bool
        let toQuery: String
        let kanaForms: [String]
        /// The query as a gloss key: a leading "to " removed, as in the `glosses` table.
        var meaningKey: String {
            query.hasPrefix("to ") ? String(query.dropFirst(3)) : query
        }
    }

    private static let learnerPreferredLatinHeadwords: [String: [String: Int]] = [
        "easy": [
            "簡単|かんたん": 1_500,
            "易しい|やさしい": 900,
            "楽|らく": 700,
            "手軽|てがる": 450
        ],
        "simple": [
            "簡単|かんたん": 1_200,
            "単純|たんじゅん": 900,
            "易しい|やさしい": 500
        ],
        // 駅 only has "railway station" and "train station", so rarer words whose gloss is
        // exactly "station" (停留所, 牧場, 詰め所) used to fill the first screen.
        "station": [
            "駅|えき": 7_000
        ]
    ]

    private static func latinConnectorPreferences(for context: LatinSearchContext) -> [(word: String, score: Int)] {
        if context.query == "so" {
            return [
                ("だから", 6_100),
                ("ですから", 6_000),
                ("ので", 5_600),
                ("なので", 5_500),
                ("それ故", 0),
                ("それ故に", 0),
                ("其れで", 0),
                ("其処で", 0)
            ]
        }

        let tokenSet = Set(context.tokens)
        if context.query == "therefore" || tokenSet.isSuperset(of: ["so", "therefore"]) {
            return [
                ("故に", 1_200),
                ("従って", 1_100),
                ("だから", 1_000),
                ("ですから", 950),
                ("其れで", 850),
                ("其処で", 800),
                ("ので", 700),
                ("なので", 650),
                ("それ故", 600),
                ("それ故に", 600)
            ]
        }

        return []
    }

    private struct JapaneseSearchContext {
        let query: String
        let directVariants: [String]
        let variants: [String]
    }

    private struct RankedWord {
        let match: DictionarySearchMatch
        let score: Int
        let isPrimaryMatch: Bool
        let matchTier: Int
        let commonBonus: Int
        let verbBonus: Int
        let lengthPenalty: Int
        let sourceOrder: Int
    }

    private struct JapaneseRankedWord {
        let match: DictionarySearchMatch
        let score: Int
        let isPrimaryMatch: Bool
        let matchTier: Int
        let commonBonus: Int
        let displayPriority: Int
        let lengthPenalty: Int
        let sourceOrder: Int
    }

    private static func bundledDatabaseURL(in bundle: Bundle) -> URL? {
        bundle.url(forResource: "dictionary", withExtension: "db")
    }

    private static func makeDatabaseQueue(at databaseURL: URL) throws -> DatabaseQueue {
        var config = Configuration()
        config.readonly = true
        return try DatabaseQueue(path: databaseURL.path, configuration: config)
    }

    private func searchJapanese(
        _ query: String,
        mode: DictionarySearchMode = .comprehensive,
        db: Database
    ) throws -> DictionarySearchResults {
        let fastMode = mode == .fast

        // A pasted phrase/sentence has no exact match of its own. Break it into its
        // component content words — verbs deinflected to dictionary form, grammar-only
        // particles/auxiliaries dropped — instead of running the single-word pipeline.
        let phraseMatches = try phraseWordMatches(query, fastMode: fastMode, db: db)
        if phraseMatches.count > 1 {
            return phraseBreakdownResults(phraseMatches, query: query, fastMode: fastMode, db: db)
        }

        let variants = Array(lookupVariants(forJapaneseQuery: query).prefix(fastMode ? 6 : 18))
        let directVariants = Array(directJapaneseVariants(forJapaneseQuery: query).prefix(fastMode ? 4 : 8))
        var orderedIDs: [Int64] = []
        var seen = Set<Int64>()

        for (index, variant) in variants.enumerated() {
            let exactLimit = fastMode ? (index == 0 ? 12 : 4) : (index == 0 ? 20 : 8)

            appendUniqueIDs(try fetchExactWordIDs(db: db, query: variant, limit: exactLimit), to: &orderedIDs, seen: &seen)
            appendUniqueIDs(try fetchExactOtherFormWordIDs(db: db, query: variant, limit: exactLimit), to: &orderedIDs, seen: &seen)

            if fastMode && orderedIDs.count >= 48 {
                break
            }
        }

        for (index, variant) in directVariants.enumerated() {
            let fuzzyLimit = fastMode ? (index == 0 ? 48 : 12) : (index == 0 ? 80 : 24)

            let ftsQuery = escapedFTS(variant)
            let prefixPattern = "\"\(ftsQuery)\"*"
            appendUniqueIDs(try fetchFTSWordIDs(db: db, pattern: prefixPattern, limit: fuzzyLimit), to: &orderedIDs, seen: &seen)

            if !fastMode && orderedIDs.count < 60 {
                appendUniqueIDs(try fetchWordPrefixIDs(db: db, query: variant, limit: fuzzyLimit), to: &orderedIDs, seen: &seen)
            }

            if orderedIDs.count >= (fastMode ? 72 : 120) {
                break
            }
        }

        if !fastMode, let primary = variants.first, primary.count >= 2 {
            appendUniqueIDs(try fetchContainedWordIDs(db: db, query: primary, limit: 32, includeReadings: false), to: &orderedIDs, seen: &seen)
        }

        if !fastMode, orderedIDs.count < 6, let primary = variants.first, primary.count >= 3 {
            let variantSet = Set(variants)
            for prefixLength in stride(from: primary.count - 1, through: 2, by: -1) {
                let slice = String(primary.prefix(prefixLength))
                if variantSet.contains(slice) { continue }
                appendUniqueIDs(try fetchExactWordIDs(db: db, query: slice, limit: 6), to: &orderedIDs, seen: &seen)
                appendUniqueIDs(try fetchWordPrefixIDs(db: db, query: slice, limit: 10), to: &orderedIDs, seen: &seen)
                if orderedIDs.count >= 20 { break }
            }
        }

        guard !orderedIDs.isEmpty else { return .empty }

        let words = try fetchWords(db: db, wordIDs: Array(orderedIDs.prefix(fastMode ? 72 : 120)))
        let context = JapaneseSearchContext(query: query, directVariants: directVariants, variants: variants)
        let rankedWords = words
            .enumerated()
            .map { rankJapanese(word: $0.element, context: context, sourceOrder: $0.offset) }
            .sorted(by: compareJapaneseRankedWords)

        return splitSearchResults(
            primaryMatches: rankedWords.filter(\.isPrimaryMatch).map(\.match),
            partialMatches: rankedWords.filter { !$0.isPrimaryMatch }.map(\.match),
            preferredPrimaryLimit: fastMode ? 24 : 36,
            preferredPartialLimit: fastMode ? 8 : 18
        )
    }

    // MARK: - Phrase Breakdown

    /// One content word extracted from a phrase: its dictionary-form surface (used
    /// for ranking/tiering) and the matching word-table IDs.
    private struct PhraseWordMatch {
        let term: String
        let ids: [Int64]
    }

    /// Greedy longest-match segmentation of a query into dictionary words. Walks each
    /// run of word characters left to right; at each position it takes the longest
    /// span whose surface — or a deinflected/orthographic variant of it — is a real
    /// dictionary entry, so 入力してください resolves to 入力する + くださる rather than a pile
    /// of fragments. Returns the ordered matches; a single match (or none) means the
    /// query is just one word, so the caller falls back to normal single-word search.
    private func phraseWordMatches(_ query: String, fastMode: Bool, db: Database) throws -> [PhraseWordMatch] {
        let maxSpan = 8
        let perTermLimit = fastMode ? 4 : 8
        var matches: [PhraseWordMatch] = []

        for run in wordCharacterRuns(in: query) {
            let characters = Array(run)
            var index = 0

            while index < characters.count {
                var matchedLength = 0
                var matchedTerm: String?
                var matchedIDs: [Int64] = []

                let maxLength = min(maxSpan, characters.count - index)
                spanSearch: for length in stride(from: maxLength, through: 1, by: -1) {
                    let span = String(characters[index..<(index + length)])
                    for variant in lookupVariants(forJapaneseQuery: span).prefix(12) {
                        let ids = try fetchExactWordIDs(db: db, query: variant, limit: perTermLimit)
                            + fetchExactOtherFormWordIDs(db: db, query: variant, limit: perTermLimit)
                        if !ids.isEmpty {
                            matchedLength = length
                            matchedTerm = variant
                            matchedIDs = ids
                            break spanSearch
                        }
                    }
                }

                if matchedLength > 0, let matchedTerm {
                    matches.append(PhraseWordMatch(term: matchedTerm, ids: matchedIDs))
                    index += matchedLength
                } else {
                    index += 1
                }
            }
        }

        return matches
    }

    private func phraseBreakdownResults(
        _ phraseMatches: [PhraseWordMatch],
        query: String,
        fastMode: Bool,
        db: Database
    ) -> DictionarySearchResults {
        var orderedIDs: [Int64] = []
        var seen = Set<Int64>()
        for match in phraseMatches {
            appendUniqueIDs(match.ids, to: &orderedIDs, seen: &seen)
        }

        guard !orderedIDs.isEmpty,
              let words = try? fetchWords(db: db, wordIDs: Array(orderedIDs.prefix(80))) else {
            return .empty
        }

        // Tier each component word as an exact match via its own dictionary-form term.
        let context = JapaneseSearchContext(
            query: query,
            directVariants: [],
            variants: phraseMatches.map(\.term)
        )
        // Keep the words in reading order (the order they appear in the phrase) rather
        // than re-ranking by frequency, so the breakdown reads left to right.
        let breakdownWords = words
            .map { rankJapanese(word: $0, context: context, sourceOrder: 0) }
            .filter { !isGrammarOnlyWord($0.match.word) }
            .map(\.match)

        // Everything is a component of the phrase, so present it as a single breakdown
        // list rather than a primary/partial split.
        return splitSearchResults(
            primaryMatches: [],
            partialMatches: breakdownWords,
            preferredPrimaryLimit: 0,
            preferredPartialLimit: 50,
            isPhraseBreakdown: true
        )
    }

    /// Splits a query into maximal runs of word characters (kanji/kana/latin/digits),
    /// breaking at punctuation, symbols, and whitespace so a breakdown never spans a
    /// 、 or 。 boundary.
    private func wordCharacterRuns(in query: String) -> [String] {
        var runs: [String] = []
        var current = String.UnicodeScalarView()

        for scalar in query.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.append(scalar)
            } else if !current.isEmpty {
                runs.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        if !current.isEmpty {
            runs.append(String(current))
        }

        return runs
    }

    /// True when every sense of a kana-only word is a pure function word (particle,
    /// copula, or auxiliary) — the grammar glue a phrase breakdown drops. Kanji/content
    /// words are never treated as grammar-only, and a word keeps its place if it has
    /// any non-grammar sense (e.g. ください carries an "expression" sense), so only the
    /// unambiguous は/を/が/だ-type entries are removed.
    private func isGrammarOnlyWord(_ word: JishoWord) -> Bool {
        guard isKanaOnly(word.word.isEmpty ? word.reading : word.word) else { return false }

        let partsOfSpeech = word.senses.flatMap(\.partsOfSpeech)
        guard !partsOfSpeech.isEmpty else { return false }

        let grammarTags = ["particle", "copula", "auxiliary"]
        return partsOfSpeech.allSatisfy { pos in
            let lowercased = pos.lowercased()
            return grammarTags.contains { lowercased.contains($0) }
        }
    }

    private func searchLatin(
        _ rawQuery: String,
        mode: DictionarySearchMode = .comprehensive,
        db: Database
    ) throws -> DictionarySearchResults {
        let normalizedQuery = normalizeLatinQuery(rawQuery)
        guard !normalizedQuery.isEmpty else { return .empty }
        let fastMode = mode == .fast

        let kanaForms = RomajiNormalizer.kanaForms(for: normalizedQuery)

        let context = LatinSearchContext(
            query: normalizedQuery,
            compactQuery: compactLatinText(normalizedQuery),
            tokens: normalizedQuery.split(separator: " ").map(String.init),
            isSingleToken: !normalizedQuery.contains(" "),
            toQuery: "to \(normalizedQuery)",
            kanaForms: kanaForms
        )

        var orderedIDs: [Int64] = []
        var seen = Set<Int64>()

        appendUniqueIDs(try fetchExactWordIDs(db: db, query: rawQuery, limit: 20), to: &orderedIDs, seen: &seen)
        appendUniqueIDs(try fetchExactOtherFormWordIDs(db: db, query: rawQuery, limit: 20), to: &orderedIDs, seen: &seen)

        if context.isSingleToken {
            for kanaForm in kanaForms {
                appendUniqueIDs(try fetchExactWordIDs(db: db, query: kanaForm, limit: 20), to: &orderedIDs, seen: &seen)
                appendUniqueIDs(try fetchExactOtherFormWordIDs(db: db, query: kanaForm, limit: 20), to: &orderedIDs, seen: &seen)
            }
        }

        // Exact meanings first, in both modes: full-text rank buries entries with many
        // senses (走る is #334 of the "run" matches), so they must not depend on it.
        appendUniqueIDs(try fetchExactMeaningWordIDs(db: db, key: context.meaningKey, limit: fastMode ? 60 : 100), to: &orderedIDs, seen: &seen)
        appendUniqueIDs(try fetchLatinConnectorWordIDs(db: db, context: context), to: &orderedIDs, seen: &seen)

        let exactPattern = "\"\(escapedFTS(normalizedQuery))\""
        appendUniqueIDs(try fetchFTSWordIDs(db: db, pattern: exactPattern, limit: 120), to: &orderedIDs, seen: &seen)

        if let prefixPattern = makeLatinFTSPrefixPattern(from: context.tokens) {
            appendUniqueIDs(try fetchFTSWordIDs(db: db, pattern: prefixPattern, limit: fastMode ? 120 : 240), to: &orderedIDs, seen: &seen)
        }

        if !fastMode {
            appendUniqueIDs(try fetchGlossPriorityWordIDs(db: db, normalizedQuery: normalizedQuery, limit: 160), to: &orderedIDs, seen: &seen)
            appendUniqueIDs(try fetchWordPrefixIDs(db: db, query: rawQuery, limit: 80), to: &orderedIDs, seen: &seen)
        }

        if context.isSingleToken {
            for kanaForm in kanaForms {
                appendUniqueIDs(try fetchWordPrefixIDs(db: db, query: kanaForm, limit: fastMode ? 48 : 80), to: &orderedIDs, seen: &seen)
            }
        }

        guard !orderedIDs.isEmpty else {
            return try searchLatinTokenFallback(context: context, mode: mode, db: db)
        }

        let candidateWords = try fetchWords(db: db, wordIDs: Array(orderedIDs.prefix(fastMode ? 160 : 320)))
        let rankedWords = candidateWords
            .enumerated()
            .map { rank(word: $0.element, context: context, sourceOrder: $0.offset) }
            .sorted(by: compareRankedWords)
        let primaryMatches = rankedWords.filter(\.isPrimaryMatch)
        var partialMatches = rankedWords.filter { !$0.isPrimaryMatch }
        if !context.isSingleToken && !primaryMatches.isEmpty {
            partialMatches = partialMatches.filter { isExactLatinTokenPartial($0.match.word, context: context) }
        }

        return splitSearchResults(
            primaryMatches: primaryMatches.map(\.match),
            partialMatches: partialMatches.map(\.match),
            preferredPrimaryLimit: fastMode ? 28 : 40,
            preferredPartialLimit: fastMode ? 8 : 14
        )
    }

    private func isExactLatinTokenPartial(_ word: JishoWord, context: LatinSearchContext) -> Bool {
        let tokenSet = Set(latinTokenFallbackTokens(from: context))
        guard !tokenSet.isEmpty else { return false }

        let forms = [word.word, word.reading] + word.otherForms.flatMap { [$0.word, $0.reading] }
        if forms.contains(where: { tokenSet.contains(normalizeLatinQuery($0)) }) {
            return true
        }

        return word.senses.contains { sense in
            sense.definitions.contains { definition in
                tokenSet.contains(normalizeLatinQuery(definition))
            }
        }
    }

    private func searchLatinTokenFallback(
        context: LatinSearchContext,
        mode: DictionarySearchMode,
        db: Database
    ) throws -> DictionarySearchResults {
        let tokens = latinTokenFallbackTokens(from: context)
        guard tokens.count >= 2 else { return .empty }

        let tokenLimit = mode == .fast ? 3 : 5
        let tokenMatches = try tokens.prefix(tokenLimit).compactMap { token -> DictionarySearchMatch? in
            try searchLatinDefinitionTokenMatch(token, mode: mode, db: db)
        }

        var partialMatches: [DictionarySearchMatch] = []
        var seenWordSlugs = Set<String>()

        for match in tokenMatches {
            guard seenWordSlugs.insert(match.word.slug).inserted else { continue }
            partialMatches.append(match)
        }

        guard !partialMatches.isEmpty else { return .empty }
        return DictionarySearchResults(primaryMatches: [], partialMatches: partialMatches)
    }

    private func fetchLatinConnectorWordIDs(db: Database, context: LatinSearchContext) throws -> [Int64] {
        let preferences = Self.latinConnectorPreferences(for: context)
        guard !preferences.isEmpty else { return [] }

        var orderedIDs: [Int64] = []
        var seen = Set<Int64>()
        for preference in preferences {
            appendUniqueIDs(try fetchExactWordIDs(db: db, query: preference.word, limit: 4), to: &orderedIDs, seen: &seen)
        }
        return orderedIDs
    }

    private func searchLatinDefinitionTokenMatch(
        _ token: String,
        mode: DictionarySearchMode,
        db: Database
    ) throws -> DictionarySearchMatch? {
        let candidateIDs = try fetchGlossPriorityWordIDs(
            db: db,
            normalizedQuery: token,
            limit: mode == .fast ? 40 : 80
        )
        guard !candidateIDs.isEmpty else { return nil }

        let context = LatinSearchContext(
            query: token,
            compactQuery: compactLatinText(token),
            tokens: [token],
            isSingleToken: true,
            toQuery: "to \(token)",
            kanaForms: []
        )
        let words = try fetchWords(db: db, wordIDs: candidateIDs)

        return words
            .enumerated()
            .map { rank(word: $0.element, context: context, sourceOrder: $0.offset) }
            .sorted(by: compareRankedWords)
            .first?
            .match
    }

    private func latinTokenFallbackTokens(from context: LatinSearchContext) -> [String] {
        var seen = Set<String>()
        return context.tokens
            .filter { token in
                token.count > 1 && !Self.latinTokenFallbackStopWords.contains(token)
            }
            .filter { token in
                seen.insert(token).inserted
            }
    }

    /// Words with a gloss whose key equals `key` ("lottery", "to run (of a vehicle)"
    /// for "run"): earlier senses and more frequent words first.
    private func fetchExactMeaningWordIDs(db: Database, key: String, limit: Int) throws -> [Int64] {
        guard hasRankingData, !key.isEmpty else { return [] }
        return try Row.fetchAll(db, sql: """
            SELECT g.word_id
            FROM glosses g
            JOIN words w ON w.id = g.word_id
            WHERE g.gloss_key = ?
            GROUP BY g.word_id
            ORDER BY MIN(g.sense_index) ASC, w.priority DESC, MIN(g.has_note) ASC, g.word_id ASC
            LIMIT ?
        """, arguments: [key, limit]).map { $0["word_id"] }
    }

    private func fetchFTSWordIDs(db: Database, pattern: String, limit: Int) throws -> [Int64] {
        try Row.fetchAll(db, sql: """
            SELECT rowid FROM words_fts
            WHERE words_fts MATCH ?
            ORDER BY rank
            LIMIT ?
        """, arguments: [pattern, limit]).map { $0["rowid"] }
    }

    private func fetchExactWordIDs(db: Database, query: String, limit: Int) throws -> [Int64] {
        try Row.fetchAll(db, sql: """
            SELECT id FROM words
            WHERE word = ? OR reading = ?
            ORDER BY is_common DESC, length(word) ASC, id ASC
            LIMIT ?
        """, arguments: [query, query, limit]).map { $0["id"] }
    }

    private func fetchExactOtherFormWordIDs(db: Database, query: String, limit: Int) throws -> [Int64] {
        try Row.fetchAll(db, sql: """
            SELECT DISTINCT w.id
            FROM words w
            JOIN other_forms forms ON forms.word_id = w.id
            WHERE forms.word = ? OR forms.reading = ?
            ORDER BY w.is_common DESC, length(w.word) ASC, w.id ASC
            LIMIT ?
        """, arguments: [query, query, limit]).map { $0["id"] }
    }

    private func fetchExactWordReadingIDs(db: Database, word: String, reading: String, limit: Int) throws -> [Int64] {
        try Row.fetchAll(db, sql: """
            SELECT id FROM words
            WHERE word = ? AND reading = ?
            ORDER BY is_common DESC, length(word) ASC, id ASC
            LIMIT ?
        """, arguments: [word, reading, limit]).map { $0["id"] }
    }

    private func fetchExactOtherFormWordReadingIDs(db: Database, word: String, reading: String, limit: Int) throws -> [Int64] {
        try Row.fetchAll(db, sql: """
            SELECT DISTINCT w.id
            FROM words w
            JOIN other_forms forms ON forms.word_id = w.id
            WHERE forms.word = ? AND forms.reading = ?
            ORDER BY w.is_common DESC, length(w.word) ASC, w.id ASC
            LIMIT ?
        """, arguments: [word, reading, limit]).map { $0["id"] }
    }

    private func fetchWordPrefixIDs(db: Database, query: String, limit: Int) throws -> [Int64] {
        let likePattern = "\(query)%"
        return try Row.fetchAll(db, sql: """
            SELECT DISTINCT w.id
            FROM words w
            LEFT JOIN other_forms forms ON forms.word_id = w.id
            WHERE w.word LIKE ? OR w.reading LIKE ? OR forms.word LIKE ? OR forms.reading LIKE ?
            ORDER BY w.is_common DESC, length(w.word) ASC, w.id ASC
            LIMIT ?
        """, arguments: [likePattern, likePattern, likePattern, likePattern, limit]).map { $0["id"] }
    }

    private func fetchContainedWordIDs(
        db: Database,
        query: String,
        limit: Int,
        includeReadings: Bool = true
    ) throws -> [Int64] {
        guard query.count >= 2 else { return [] }
        let minimumContainedLength = query.count <= 2 ? 1 : 2

        if includeReadings {
            return try Row.fetchAll(db, sql: """
                SELECT DISTINCT w.id
                FROM words w
                LEFT JOIN other_forms forms ON forms.word_id = w.id
                WHERE (
                    (? LIKE '%' || w.word || '%' AND length(w.word) >= ?)
                    OR (? LIKE '%' || w.reading || '%' AND length(w.reading) >= ?)
                    OR (? LIKE '%' || forms.word || '%' AND length(forms.word) >= ?)
                    OR (? LIKE '%' || forms.reading || '%' AND length(forms.reading) >= ?)
                )
                ORDER BY w.is_common DESC, length(w.word) DESC, w.id ASC
                LIMIT ?
            """, arguments: [
                query, minimumContainedLength,
                query, minimumContainedLength,
                query, minimumContainedLength,
                query, minimumContainedLength,
                limit
            ]).map { $0["id"] }
        }

        return try Row.fetchAll(db, sql: """
            SELECT DISTINCT w.id
            FROM words w
            LEFT JOIN other_forms forms ON forms.word_id = w.id
            WHERE (
                (? LIKE '%' || w.word || '%' AND length(w.word) >= ?)
                OR (? LIKE '%' || forms.word || '%' AND length(forms.word) >= ?)
            )
            ORDER BY w.is_common DESC, length(w.word) DESC, w.id ASC
            LIMIT ?
        """, arguments: [
            query, minimumContainedLength,
            query, minimumContainedLength,
            limit
        ]).map { $0["id"] }
    }

    private func fetchGlossPriorityWordIDs(db: Database, normalizedQuery: String, limit: Int) throws -> [Int64] {
        let lowerQuery = normalizedQuery.lowercased()
        let toPrefix = "to \(lowerQuery)%"
        let toPipePrefix = "%|to \(lowerQuery)%"
        let exactPrefix = "\(lowerQuery)%"
        let pipePrefix = "%|\(lowerQuery)%"
        let substring = "%\(lowerQuery)%"

        return try Row.fetchAll(db, sql: """
            SELECT s.word_id
            FROM senses s
            JOIN words w ON w.id = s.word_id
            WHERE lower(s.definitions) LIKE ?
               OR lower(s.definitions) LIKE ?
               OR lower(s.definitions) LIKE ?
               OR lower(s.definitions) LIKE ?
               OR lower(s.definitions) LIKE ?
            GROUP BY s.word_id
            ORDER BY
                MAX(CASE
                    WHEN lower(s.definitions) LIKE ? OR lower(s.definitions) LIKE ? THEN 5
                    WHEN lower(s.definitions) LIKE ? OR lower(s.definitions) LIKE ? THEN 4
                    WHEN lower(s.definitions) LIKE ? THEN 3
                    ELSE 1
                END) DESC,
                w.is_common DESC,
                length(w.word) ASC,
                w.id ASC
            LIMIT ?
        """, arguments: [
            toPrefix, toPipePrefix, exactPrefix, pipePrefix, substring,
            toPrefix, toPipePrefix, exactPrefix, pipePrefix, substring,
            limit
        ]).map { $0["word_id"] }
    }

    private func appendUniqueIDs(_ ids: [Int64], to orderedIDs: inout [Int64], seen: inout Set<Int64>) {
        for id in ids where seen.insert(id).inserted {
            orderedIDs.append(id)
        }
    }

    private func escapedFTS(_ query: String) -> String {
        query.replacingOccurrences(of: "\"", with: "\"\"")
    }

    private func makeLatinFTSPrefixPattern(from tokens: [String]) -> String? {
        let cleaned = tokens.filter { !$0.isEmpty }.map(escapedFTS)
        guard !cleaned.isEmpty else { return nil }
        return cleaned.map { "\($0)*" }.joined(separator: " ")
    }

    private func queryKind(for query: String) -> QueryKind {
        if query.contains(where: isJapaneseCharacter) {
            return .japanese
        }

        let scalars = query.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard !scalars.isEmpty else { return .other }

        let allowedASCII = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-'")
        if scalars.allSatisfy({ allowedASCII.contains($0) }) {
            return .latin
        }

        return .other
    }

    private func normalizedLookupInput(_ text: String) -> String {
        let normalized = text.precomposedStringWithCompatibilityMapping
        var cleaned = String.UnicodeScalarView()
        for scalar in normalized.unicodeScalars {
            let category = scalar.properties.generalCategory
            if category == .format || category == .control {
                continue
            }
            cleaned.append(scalar)
        }
        return String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func compactJapaneseSearchText(_ text: String) -> String {
        normalizedLookupInput(text)
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    private func directJapaneseVariants(forJapaneseQuery query: String) -> [String] {
        var variants: [String] = []
        var seen = Set<String>()

        func add(_ candidate: String) {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            guard seen.insert(trimmed).inserted else { return }
            variants.append(trimmed)
        }

        add(normalizedLookupInput(query))
        add(query)
        add(query.precomposedStringWithCompatibilityMapping)

        for seed in Array(variants) {
            for variant in kanaOrthographyVariants(for: seed) {
                add(variant)
            }
        }

        let punctuation = CharacterSet(charactersIn: "「」『』（）()【】［］｛｝{}〈〉《》〔〕、。！？!?,.・…〜～")
        for seed in Array(variants) {
            add(seed.trimmingCharacters(in: punctuation))
        }

        for seed in Array(variants) {
            add(seed.components(separatedBy: .whitespacesAndNewlines).joined())
        }

        for seed in Array(variants) {
            for variant in kanaOrthographyVariants(for: seed) {
                add(variant)
            }
        }

        return variants
    }

    private func kanaOrthographyVariants(for text: String) -> [String] {
        let hiragana = convertingKana(text) { value in
            guard (0x30A1...0x30F6).contains(value), let shifted = UnicodeScalar(value - 0x60) else {
                return nil
            }
            return shifted
        }
        let katakana = convertingKana(text) { value in
            guard (0x3041...0x3096).contains(value), let shifted = UnicodeScalar(value + 0x60) else {
                return nil
            }
            return shifted
        }

        return [hiragana, katakana].filter { !$0.isEmpty && $0 != text }
    }

    private func convertingKana(_ text: String, transform: (UInt32) -> UnicodeScalar?) -> String {
        String(text.unicodeScalars.map { scalar in
            if let converted = transform(scalar.value) {
                return Character(converted)
            }
            return Character(scalar)
        })
    }

    private func lookupVariants(forJapaneseQuery query: String) -> [String] {
        var variants: [String] = []
        var seen = Set<String>()

        func add(_ candidate: String) {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            guard seen.insert(trimmed).inserted else { return }
            variants.append(trimmed)
        }

        for variant in directJapaneseVariants(forJapaneseQuery: query) {
            add(variant)
        }

        let singleCharSuffixes = ["は", "が", "を", "に", "で", "と", "も", "へ", "や", "か", "な", "ね", "よ", "ぞ", "ぜ", "さ", "わ", "よね"]
        for seed in Array(variants) {
            for suffix in singleCharSuffixes where seed.hasSuffix(suffix) && seed.count > suffix.count {
                add(String(seed.dropLast(suffix.count)))
            }
        }

        let politePrefixes = ["お", "ご", "御"]
        for seed in Array(variants) {
            for prefix in politePrefixes where seed.hasPrefix(prefix) && seed.count > prefix.count {
                add(String(seed.dropFirst(prefix.count)))
            }
        }

        let honorificSuffixes = ["さん", "さま", "様", "ちゃん", "くん", "君", "氏", "殿"]
        for seed in Array(variants) {
            for suffix in honorificSuffixes where seed.hasSuffix(suffix) && seed.count > suffix.count {
                add(String(seed.dropLast(suffix.count)))
            }
        }

        let directEndingStrips = [
            "でした", "です", "だった", "だ",
            "じゃない", "ではない", "じゃなかった", "ではなかった"
        ]
        for seed in Array(variants) {
            for ending in directEndingStrips where seed.hasSuffix(ending) && seed.count > ending.count {
                add(String(seed.dropLast(ending.count)))
            }
        }

        let suruCompoundEndings = [
            "する", "します", "しました", "しません", "しませんでした",
            "した", "して", "しない", "しなかった"
        ]
        for seed in Array(variants) {
            for ending in suruCompoundEndings where seed.hasSuffix(ending) && seed.count > ending.count {
                let stem = String(seed.dropLast(ending.count))
                add(stem)
                add(stem + "する")
            }
        }

        let replacements: [(suffix: String, replacements: [String])] = [
            ("ませんでした", ["る", "う"]),
            ("ました", ["る", "う"]),
            ("ません", ["る", "う"]),
            ("ます", ["る", "う"]),
            ("たくない", ["い", "る", "う"]),
            ("かった", ["い"]),
            ("くない", ["い"]),
            ("んで", ["む", "ぶ", "ぬ"]),
            ("んだ", ["む", "ぶ", "ぬ"]),
            ("いて", ["く"]),
            ("いた", ["く"]),
            ("いで", ["ぐ"]),
            ("いだ", ["ぐ"]),
            ("して", ["す"]),
            ("した", ["す"]),
            ("って", ["う", "つ", "る", "く"]),
            ("った", ["う", "つ", "る", "く"]),
            ("ない", ["る", "う", "い"]),
            ("なかった", ["る", "う", "い"]),
            // ~ておく contraction (~とく / ~どく)
            ("いとく", ["く"]),
            ("しとく", ["す"]),
            ("っとく", ["う", "つ", "る", "く"]),
            ("んどく", ["む", "ぶ", "ぬ"]),
            ("とく", ["る"]),
            ("いといた", ["く"]),
            ("しといた", ["す"]),
            ("っといた", ["う", "つ", "る", "く"]),
            ("んどいた", ["む", "ぶ", "ぬ"]),
            ("といた", ["る"]),
            // ~てしまう contraction (~ちゃう / ~じゃう)
            ("いちゃう", ["く"]),
            ("しちゃう", ["す"]),
            ("っちゃう", ["う", "つ", "る", "く"]),
            ("んじゃう", ["む", "ぶ", "ぬ"]),
            ("ちゃう", ["る"]),
            ("いちゃった", ["く"]),
            ("しちゃった", ["す"]),
            ("っちゃった", ["う", "つ", "る", "く"]),
            ("んじゃった", ["む", "ぶ", "ぬ"]),
            ("ちゃった", ["る"]),
            // Informal progressive (~ている → ~てる)
            ("いてる", ["く"]),
            ("してる", ["す"]),
            ("ってる", ["う", "つ", "る", "く"]),
            ("んでる", ["む", "ぶ", "ぬ"]),
            ("てる", ["る"]),
            ("て", ["る"]),
            ("た", ["る"])
        ]

        for seed in Array(variants) {
            for rule in replacements where seed.hasSuffix(rule.suffix) && seed.count > rule.suffix.count {
                let base = String(seed.dropLast(rule.suffix.count))
                add(base)
                for suffix in rule.replacements where !suffix.isEmpty {
                    add(base + suffix)
                }
            }
        }

        return variants
    }

    private func rank(word: JishoWord, context: LatinSearchContext, sourceOrder: Int) -> RankedWord {
        let glossMatch = bestGlossMatch(for: word, context: context)
        let normalizedReading = normalizeLatinQuery(word.reading)
        let normalizedWord = normalizeLatinQuery(word.word)
        let compactRomajiReading = compactLatinText(romanizedReading(for: word.reading))
        let compactRomajiWord = compactLatinText(romanizedReading(for: word.word))
        let japaneseForms = [word.word, word.reading] + word.otherForms.flatMap { [$0.word, $0.reading] }
        let hasExactHeadwordMatch = normalizedWord == context.query || normalizedReading == context.query
        let hasPrefixHeadwordMatch = normalizedWord.hasPrefix(context.query) || normalizedReading.hasPrefix(context.query)
        let hasExactKanaHeadwordMatch = context.kanaForms.contains { kana in
            japaneseForms.contains(where: { $0 == kana })
        }
        let hasExactPreferredKanaHeadwordMatch = context.isSingleToken && context.kanaForms.first.map { kana in
            japaneseForms.contains(where: { $0 == kana })
        } ?? false
        let hasPrefixKanaHeadwordMatch = context.kanaForms.contains { kana in
            japaneseForms.contains(where: { $0.hasPrefix(kana) })
        }
        let hasExactRomajiHeadwordMatch = compactRomajiReading == context.compactQuery || compactRomajiWord == context.compactQuery
        let hasPrefixRomajiHeadwordMatch = compactRomajiReading.hasPrefix(context.compactQuery) || compactRomajiWord.hasPrefix(context.compactQuery)
        let katakanaWord = isKatakanaOnly(word.word)
        let verbLike = word.senses.contains { sense in
            sense.partsOfSpeech.contains { $0.localizedCaseInsensitiveContains("verb") }
        }
        let isPrimaryMatch =
            hasExactHeadwordMatch ||
            hasPrefixHeadwordMatch ||
            hasExactKanaHeadwordMatch ||
            hasPrefixKanaHeadwordMatch ||
            hasExactRomajiHeadwordMatch ||
            hasPrefixRomajiHeadwordMatch ||
            glossMatch.tier >= 4

        var score = glossMatch.score
        if hasExactHeadwordMatch {
            score += 7_000
        } else if hasPrefixHeadwordMatch {
            score += 4_000
        } else if hasExactKanaHeadwordMatch {
            score += 9_200
        } else if hasPrefixKanaHeadwordMatch {
            score += 5_400
        } else if hasExactRomajiHeadwordMatch {
            score += katakanaWord ? 1_000 : 2_800
        } else if hasPrefixRomajiHeadwordMatch {
            score += katakanaWord ? 350 : 1_400
        }

        // Graded JMdict frequency when the database has it, instead of a flat bonus for
        // "common": core words (ichi1) and top news bands rank above rarer common words.
        let commonBonus = hasRankingData ? min(word.priority, 150) * 4 : (word.isCommon ? 300 : 0)
        score += commonBonus

        if glossMatch.tier >= 8 {
            // More glosses on the query's meaning: 宝くじ ("lottery", "lottery ticket") over 抽選.
            score += min(glossMatch.matchingGlossCount - 1, 3) * 80
        }

        if hasExactKanaHeadwordMatch {
            score += word.isCommon ? 1_800 : -600
        }

        if hasExactPreferredKanaHeadwordMatch {
            score += 7_000
            if !word.isCommon && glossMatch.score > 0 {
                score -= glossMatch.score + 500
            }
        }

        // Only when the word is matched as a verb: 抽選's "noun … takes the aux. verb suru"
        // must not lift it for "lottery". Romaji and headword matches keep the old bonus.
        let verbBonus = verbLike && (glossMatch.tier <= 1 || glossMatch.isVerbGloss) ? 280 : 0
        score += verbBonus

        if glossMatch.matchesFirstSense {
            score += 180
        }

        if word.isCommon && glossMatch.hasLeadingQueryMatch && !hasExactRomajiHeadwordMatch && !hasPrefixRomajiHeadwordMatch {
            score += 2_200
        }

        score += learnerPreferenceBonus(for: word, context: context)
        score += latinConnectorPreferenceBonus(for: word, context: context)

        if !isPrimaryMatch {
            score -= 900
        }

        if context.isSingleToken {
            if glossMatch.nounCompoundPenalty {
                score -= 450
            }

            if katakanaWord {
                score -= glossMatch.romajiMatch ? 1_200 : 420
            }
        }

        // From the second character on, so 本 edges out 書籍 for "book".
        let lengthPenalty = max(0, word.word.count - 1) * 18
        score -= lengthPenalty

        return RankedWord(
            match: DictionarySearchMatch(
                word: word,
                displayWord: word.word,
                displayReading: word.reading
            ),
            score: score,
            isPrimaryMatch: isPrimaryMatch,
            matchTier: glossMatch.tier,
            commonBonus: commonBonus,
            verbBonus: verbBonus,
            lengthPenalty: lengthPenalty,
            sourceOrder: sourceOrder
        )
    }

    private func learnerPreferenceBonus(for word: JishoWord, context: LatinSearchContext) -> Int {
        guard context.isSingleToken,
              let preferredHeadwords = Self.learnerPreferredLatinHeadwords[context.query] else {
            return 0
        }

        return preferredHeadwords["\(word.word)|\(word.reading)"] ?? 0
    }

    private func latinConnectorPreferenceBonus(for word: JishoWord, context: LatinSearchContext) -> Int {
        Self.latinConnectorPreferences(for: context).first { preference in
            preference.word == word.word
        }?.score ?? 0
    }

    private func compareRankedWords(_ lhs: RankedWord, _ rhs: RankedWord) -> Bool {
        if lhs.isPrimaryMatch != rhs.isPrimaryMatch {
            return lhs.isPrimaryMatch && !rhs.isPrimaryMatch
        }
        if lhs.score != rhs.score {
            return lhs.score > rhs.score
        }
        if lhs.matchTier != rhs.matchTier {
            return lhs.matchTier > rhs.matchTier
        }
        if lhs.commonBonus != rhs.commonBonus {
            return lhs.commonBonus > rhs.commonBonus
        }
        if lhs.verbBonus != rhs.verbBonus {
            return lhs.verbBonus > rhs.verbBonus
        }
        if lhs.lengthPenalty != rhs.lengthPenalty {
            return lhs.lengthPenalty < rhs.lengthPenalty
        }
        if lhs.sourceOrder != rhs.sourceOrder {
            return lhs.sourceOrder < rhs.sourceOrder
        }
        if lhs.match.word.word.count != rhs.match.word.word.count {
            return lhs.match.word.word.count < rhs.match.word.word.count
        }
        return lhs.match.word.word < rhs.match.word.word
    }

    private func rankJapanese(word: JishoWord, context: JapaneseSearchContext, sourceOrder: Int) -> JapaneseRankedWord {
        let forms = japaneseSearchForms(for: word)
        let match = bestJapaneseMatch(in: forms, context: context)

        let commonBonus = word.isCommon ? 280 : 0
        let exactLengthBonus = forms.contains { form in
            form.kind == .headword &&
            context.variants.contains(form.text)
        } ? 220 : 0
        let lengthPenalty = max(0, word.word.count - max(1, context.query.count)) * 28

        var score = japaneseScore(forTier: match.tier)
        score += commonBonus
        score += exactLengthBonus
        score += match.displayPriority
        score -= lengthPenalty

        if !match.isPrimary {
            score -= 600
        }

        return JapaneseRankedWord(
            match: DictionarySearchMatch(
                word: word,
                displayWord: match.displayWord.isEmpty ? word.word : match.displayWord,
                displayReading: match.displayReading
            ),
            score: score,
            isPrimaryMatch: match.isPrimary,
            matchTier: match.tier,
            commonBonus: commonBonus,
            displayPriority: match.displayPriority,
            lengthPenalty: lengthPenalty,
            sourceOrder: sourceOrder
        )
    }

    private func compareJapaneseRankedWords(_ lhs: JapaneseRankedWord, _ rhs: JapaneseRankedWord) -> Bool {
        if lhs.isPrimaryMatch != rhs.isPrimaryMatch {
            return lhs.isPrimaryMatch && !rhs.isPrimaryMatch
        }
        if lhs.score != rhs.score {
            return lhs.score > rhs.score
        }
        if lhs.matchTier != rhs.matchTier {
            return lhs.matchTier > rhs.matchTier
        }
        if lhs.commonBonus != rhs.commonBonus {
            return lhs.commonBonus > rhs.commonBonus
        }
        if lhs.displayPriority != rhs.displayPriority {
            return lhs.displayPriority > rhs.displayPriority
        }
        if lhs.lengthPenalty != rhs.lengthPenalty {
            return lhs.lengthPenalty < rhs.lengthPenalty
        }
        if lhs.sourceOrder != rhs.sourceOrder {
            return lhs.sourceOrder < rhs.sourceOrder
        }
        if lhs.match.word.word.count != rhs.match.word.word.count {
            return lhs.match.word.word.count < rhs.match.word.word.count
        }
        return lhs.match.word.word < rhs.match.word.word
    }

    private func splitSearchResults(
        primaryMatches: [DictionarySearchMatch],
        partialMatches: [DictionarySearchMatch],
        preferredPrimaryLimit: Int,
        preferredPartialLimit: Int,
        isPhraseBreakdown: Bool = false
    ) -> DictionarySearchResults {
        guard !primaryMatches.isEmpty || !partialMatches.isEmpty else { return .empty }

        let deduplicatedPrimary = deduplicateMatches(primaryMatches)
        let deduplicatedPartial = deduplicateMatches(partialMatches, key: \.displayWord)

        let totalLimit = 50
        let limitedPrimary = Array(deduplicatedPrimary.prefix(min(preferredPrimaryLimit, totalLimit)))
        let limitedPartial = Array(deduplicatedPartial.prefix(min(preferredPartialLimit, max(0, totalLimit - limitedPrimary.count))))
        let overflowPrimaryCapacity = max(0, totalLimit - limitedPrimary.count - limitedPartial.count)
        let overflowPrimary = Array(deduplicatedPrimary.dropFirst(limitedPrimary.count).prefix(overflowPrimaryCapacity))
        let overflowPartialCapacity = max(0, totalLimit - limitedPrimary.count - limitedPartial.count - overflowPrimary.count)
        let overflowPartial = Array(deduplicatedPartial.dropFirst(limitedPartial.count).prefix(overflowPartialCapacity))

        return DictionarySearchResults(
            primaryMatches: limitedPrimary + overflowPrimary,
            partialMatches: limitedPartial + overflowPartial,
            isPhraseBreakdown: isPhraseBreakdown
        )
    }

    private func deduplicateMatches(
        _ matches: [DictionarySearchMatch],
        key: KeyPath<DictionarySearchMatch, String> = \.id
    ) -> [DictionarySearchMatch] {
        var seen = Set<String>()
        var deduplicated: [DictionarySearchMatch] = []

        for match in matches {
            let dedupeKey = match[keyPath: key]
            guard seen.insert(dedupeKey).inserted else { continue }
            deduplicated.append(match)
        }

        return deduplicated
    }

    private enum JapaneseFormKind {
        case headword
        case otherForm
    }

    private enum JapaneseFormSource {
        case word
        case reading
    }

    private struct JapaneseSearchForm {
        let text: String
        let kind: JapaneseFormKind
        let source: JapaneseFormSource
        let displayWord: String
        let displayReading: String
    }

    private struct JapaneseMatch {
        let tier: Int
        let isPrimary: Bool
        let displayWord: String
        let displayReading: String
        let displayPriority: Int
    }

    private func japaneseSearchForms(for word: JishoWord) -> [JapaneseSearchForm] {
        var forms: [JapaneseSearchForm] = []
        var seen = Set<String>()

        func append(
            _ text: String,
            kind: JapaneseFormKind,
            source: JapaneseFormSource,
            displayWord: String,
            displayReading: String
        ) {
            let normalized = compactJapaneseSearchText(text)
            guard !normalized.isEmpty else { return }
            guard seen.insert("\(kind)-\(normalized)").inserted else { return }
            forms.append(
                JapaneseSearchForm(
                    text: normalized,
                    kind: kind,
                    source: source,
                    displayWord: displayWord,
                    displayReading: displayReading
                )
            )
        }

        append(word.word, kind: .headword, source: .word, displayWord: word.word, displayReading: word.reading)
        append(word.reading, kind: .headword, source: .reading, displayWord: word.word, displayReading: word.reading)

        for form in word.otherForms {
            let displayWord = form.word.isEmpty ? word.word : form.word
            let displayReading = form.reading.isEmpty ? word.reading : form.reading
            append(form.word, kind: .otherForm, source: .word, displayWord: displayWord, displayReading: displayReading)
            append(form.reading, kind: .otherForm, source: .reading, displayWord: displayWord, displayReading: displayReading)
        }

        return forms
    }

    private func bestJapaneseMatch(in forms: [JapaneseSearchForm], context: JapaneseSearchContext) -> JapaneseMatch {
        let normalizedDirectVariants = context.directVariants
            .map(compactJapaneseSearchText)
            .filter { !$0.isEmpty }
        let normalizedVariants = context.variants
            .map(compactJapaneseSearchText)
            .filter { !$0.isEmpty }
        guard !normalizedVariants.isEmpty else {
            return JapaneseMatch(
                tier: 0,
                isPrimary: false,
                displayWord: "",
                displayReading: "",
                displayPriority: 0
            )
        }

        var bestTier = 0
        var hasWholeQuerySubstring = false
        var bestForm: JapaneseSearchForm?
        var bestDisplayPriority = 0

        for variant in normalizedDirectVariants {
            for form in forms {
                if form.text == variant {
                    let tier = form.kind == .headword ? 6 : 5
                    let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                    if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                        bestTier = tier
                        bestForm = form
                        bestDisplayPriority = displayPriority
                    }
                    hasWholeQuerySubstring = true
                    continue
                }

                if form.text.hasPrefix(variant) {
                    let tier = form.kind == .headword ? 4 : 3
                    let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                    if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                        bestTier = tier
                        bestForm = form
                        bestDisplayPriority = displayPriority
                    }
                    hasWholeQuerySubstring = true
                    continue
                }

                if form.text.contains(variant) {
                    let tier = 2
                    let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                    if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                        bestTier = tier
                        bestForm = form
                        bestDisplayPriority = displayPriority
                    }
                    hasWholeQuerySubstring = true
                }
            }
        }

        if bestTier == 0 {
            for variant in normalizedVariants {
                for form in forms {
                    if form.text == variant {
                        let tier = form.kind == .headword ? 5 : 4
                        let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                        if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                            bestTier = tier
                            bestForm = form
                            bestDisplayPriority = displayPriority
                        }
                        continue
                    }

                    if form.text.hasPrefix(variant) {
                        let tier = form.kind == .headword ? 3 : 2
                        let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                        if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                            bestTier = tier
                            bestForm = form
                            bestDisplayPriority = displayPriority
                        }
                    }
                }
            }
        }

        if bestTier == 0 {
            let query = compactJapaneseSearchText(context.query)
            for form in forms {
                guard form.text.count >= 1 else { continue }
                guard form.source == .word else { continue }
                guard !form.displayWord.isEmpty else { continue }
                let compactDisplayWord = compactJapaneseSearchText(form.displayWord)
                guard query.contains(compactDisplayWord) else { continue }

                let tier = 1
                let displayPriority = japaneseDisplayPriority(for: form, query: context.query)
                if tier > bestTier || (tier == bestTier && displayPriority > bestDisplayPriority) {
                    bestTier = tier
                    bestForm = form
                    bestDisplayPriority = displayPriority
                }
            }
        }

        let canonicalForm = forms.first(where: { $0.kind == .headword }) ?? forms.first
        let display = japaneseDisplayForm(
            bestForm: bestForm,
            canonicalForm: canonicalForm,
            bestTier: bestTier,
            query: context.query
        )

        return JapaneseMatch(
            tier: bestTier,
            isPrimary: hasWholeQuerySubstring && bestTier >= 2,
            displayWord: display.word,
            displayReading: display.reading,
            displayPriority: bestDisplayPriority
        )
    }

    private func japaneseDisplayForm(
        bestForm: JapaneseSearchForm?,
        canonicalForm: JapaneseSearchForm?,
        bestTier: Int,
        query: String
    ) -> (word: String, reading: String) {
        let defaultWord = bestTier == 1 ? (bestForm?.displayWord ?? canonicalForm?.displayWord ?? "") : (canonicalForm?.displayWord ?? "")
        let defaultReading = bestTier == 1 ? (bestForm?.displayReading ?? canonicalForm?.displayReading ?? "") : (canonicalForm?.displayReading ?? "")

        guard let preferredKanaStyle = preferredKanaStyle(for: query),
              let bestForm,
              isKanaOnly(bestForm.text) else {
            return (defaultWord, defaultReading)
        }

        let kanaWord = convertingKana(bestForm.text, to: preferredKanaStyle)
        guard !kanaWord.isEmpty else {
            return (defaultWord, defaultReading)
        }

        return (kanaWord, defaultWord)
    }

    private func japaneseDisplayPriority(for form: JapaneseSearchForm, query: String) -> Int {
        var priority = 0
        let compactQuery = compactJapaneseSearchText(query)
        let compactDisplayWord = compactJapaneseSearchText(form.displayWord)

        if form.kind == .otherForm {
            priority += 120
        }
        if form.source == .word {
            priority += 140
        } else {
            priority -= 80
        }
        if compactQuery.contains(compactDisplayWord), !compactDisplayWord.isEmpty {
            priority += 220
        }
        if form.text.count == 1 {
            priority += form.source == .word ? 80 : 20
        }
        if compactJapaneseSearchText(form.displayWord) == form.text {
            priority += 20
        }
        if !form.displayReading.isEmpty && form.displayReading != form.displayWord {
            priority += 30
        }
        if compactQuery.contains(form.text) {
            priority += 10
        }

        return priority
    }

    private func japaneseScore(forTier tier: Int) -> Int {
        switch tier {
        case 6: return 12_000
        case 5: return 10_400
        case 4: return 8_800
        case 3: return 7_200
        case 2: return 5_600
        case 1: return 1_600
        default: return 0
        }
    }

    private struct GlossMatch {
        let score: Int
        let tier: Int
        /// How many of the word's glosses contain the query (宝くじ: "lottery", "lottery ticket").
        let matchingGlossCount: Int
        let matchesFirstSense: Bool
        /// The best gloss is a verb gloss ("to run"), not a noun that merely takes suru.
        let isVerbGloss: Bool
        let hasLeadingQueryMatch: Bool
        let nounCompoundPenalty: Bool
        let romajiMatch: Bool
    }

    private func bestGlossMatch(for word: JishoWord, context: LatinSearchContext) -> GlossMatch {
        var bestScore = 0
        var bestTier = 0
        var matchesFirstSense = false
        var hasLeadingQueryMatch = false
        var nounCompoundPenalty = false
        var isVerbGloss = false
        var matchingGlossCount = 0

        for (senseIndex, sense) in word.senses.enumerated() {
            for (definitionIndex, definition) in sense.definitions.enumerated() {
                let normalizedDefinition = normalizeLatinQuery(definition)
                guard !normalizedDefinition.isEmpty else { continue }

                let tier = glossMatchTier(definition: normalizedDefinition, rawDefinition: definition, context: context)
                guard tier > 0 else { continue }
                if tier >= 4 {
                    matchingGlossCount += 1
                }

                let score = glossScore(forTier: tier)
                    + sensePositionBonus(for: senseIndex)
                    + definitionPositionBonus(for: definitionIndex)
                    - queryOffsetPenalty(in: normalizedDefinition, context: context)
                if score > bestScore {
                    bestScore = score
                    bestTier = tier
                    matchesFirstSense = senseIndex == 0
                    hasLeadingQueryMatch = firstQueryTokenOffset(in: normalizedDefinition, context: context) == 0
                    nounCompoundPenalty = hasCompoundPenalty(in: normalizedDefinition, context: context)
                    isVerbGloss = normalizedDefinition.hasPrefix("to ")
                }
            }
        }

        let compactReading = compactLatinText(romanizedReading(for: word.reading))
        let compactWord = compactLatinText(romanizedReading(for: word.word))
        let romajiMatch = compactReading.hasPrefix(context.compactQuery) || compactWord.hasPrefix(context.compactQuery)

        if bestScore == 0, romajiMatch {
            bestScore = 2_300
            bestTier = 1
        }

        return GlossMatch(
            score: bestScore,
            tier: bestTier,
            matchingGlossCount: matchingGlossCount,
            matchesFirstSense: matchesFirstSense,
            isVerbGloss: isVerbGloss,
            hasLeadingQueryMatch: hasLeadingQueryMatch,
            nounCompoundPenalty: nounCompoundPenalty,
            romajiMatch: romajiMatch
        )
    }

    private func sensePositionBonus(for senseIndex: Int) -> Int {
        if senseIndex == 0 { return 340 }
        return -min(senseIndex * 180, 540)
    }

    private func definitionPositionBonus(for definitionIndex: Int) -> Int {
        if definitionIndex == 0 { return 220 }
        return -min(definitionIndex * 90, 360)
    }

    private func queryOffsetPenalty(in definition: String, context: LatinSearchContext) -> Int {
        guard let offset = firstQueryTokenOffset(in: definition, context: context) else { return 0 }
        switch offset {
        case 0: return 0
        case 1: return 120
        case 2...3: return 220
        default: return 420
        }
    }

    private func firstQueryTokenOffset(in definition: String, context: LatinSearchContext) -> Int? {
        let tokens = definition.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }

        var offsets: [Int] = []
        let queryTokens = context.query.split(separator: " ").map(String.init)
        if let offset = firstPhraseOffset(in: tokens, phraseTokens: queryTokens) {
            offsets.append(offset)
        }

        let toQueryTokens = context.toQuery.split(separator: " ").map(String.init)
        if let offset = firstPhraseOffset(in: tokens, phraseTokens: toQueryTokens) {
            offsets.append(offset)
        }

        return offsets.min()
    }

    private func firstPhraseOffset(in tokens: [String], phraseTokens: [String]) -> Int? {
        guard !phraseTokens.isEmpty, tokens.count >= phraseTokens.count else { return nil }
        let maxStart = tokens.count - phraseTokens.count
        for start in 0...maxStart {
            if tokens[start..<(start + phraseTokens.count)].elementsEqual(phraseTokens) {
                return start
            }
        }
        return nil
    }

    private func glossMatchTier(definition: String, rawDefinition: String, context: LatinSearchContext) -> Int {
        // Same key as the `glosses` table: notes in parentheses and a leading "to " removed.
        let hasNote = rawDefinition.contains("(")
        var key = definition
        if hasNote {
            var stripped = rawDefinition
            while true { // nested notes: "dog (Canis (lupus) familiaris)"
                let reduced = stripped.replacingOccurrences(of: #"\([^()]*\)"#, with: " ", options: .regularExpression)
                if reduced == stripped { break }
                stripped = reduced
            }
            key = normalizeLatinQuery(stripped)
        }
        if key.hasPrefix("to ") {
            key.removeFirst(3)
        }
        if key == context.meaningKey {
            // "lottery", "to run" before "lottery (event)", "to run (of a vehicle)".
            return hasNote ? 8 : 9
        }
        if definition.hasPrefix(context.toQuery) {
            return 7
        }
        if containsWholePhrase(definition, context.toQuery) {
            return 6
        }
        if definition.hasPrefix(context.query) {
            return 5
        }
        if containsWholePhrase(definition, context.query) {
            return 4
        }
        if context.tokens.allSatisfy({ containsWholeToken(definition, token: $0) }) {
            return 3
        }
        if definition.contains(context.query) {
            return 2
        }
        return 0
    }

    private func glossScore(forTier tier: Int) -> Int {
        switch tier {
        case 9: return 6_000
        case 8: return 5_900
        case 7: return 5_200
        case 6: return 4_600
        case 5: return 3_800
        case 4: return 3_200
        case 3: return 2_500
        case 2: return 1_100
        default: return 0
        }
    }

    private func hasCompoundPenalty(in definition: String, context: LatinSearchContext) -> Bool {
        guard context.isSingleToken else { return false }
        let compoundMarkers = [
            "good \(context.query)",
            "test \(context.query)",
            "trial \(context.query)",
            "home \(context.query)",
            "approach \(context.query)",
            "substitute \(context.query)",
            "recreational \(context.query)",
            "\(context.query) rampant",
            "\(context.query) up",
            "\(context.query) off",
            "\(context.query) well",
            "\(context.query) shorts",
            "\(context.query) pants",
            "\(context.query) away",
            "\(context.query) around"
        ]
        return compoundMarkers.contains { definition.contains($0) }
            || definition.contains("\(context.query)ner")
            || definition.contains("\(context.query)ning")
    }

    private func normalizeLatinQuery(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()

        var normalized = ""
        var previousWasSpace = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                normalized.unicodeScalars.append(scalar)
                previousWasSpace = false
            } else if !previousWasSpace {
                normalized.append(" ")
                previousWasSpace = true
            }
        }

        return normalized.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func compactLatinText(_ text: String) -> String {
        normalizeLatinQuery(text).replacingOccurrences(of: " ", with: "")
    }

    private func containsWholePhrase(_ haystack: String, _ phrase: String) -> Bool {
        let paddedHaystack = " \(haystack) "
        let paddedPhrase = " \(phrase) "
        return paddedHaystack.contains(paddedPhrase)
    }

    private func containsWholeToken(_ haystack: String, token: String) -> Bool {
        containsWholePhrase(haystack, token)
    }

    private func romanizedReading(for text: String) -> String {
        guard !text.isEmpty else { return "" }
        let transformed = text.applyingTransform(.toLatin, reverse: false) ?? text
        return normalizeLatinQuery(transformed)
    }

    private func fetchWords(db: Database, wordIDs: [Int64]) throws -> [JishoWord] {
        guard !wordIDs.isEmpty else { return [] }

        let placeholders = wordIDs.map { _ in "?" }.joined(separator: ",")
        let args = wordIDs.map { $0 as DatabaseValueConvertible }

        // 1. All words in one query
        let priorityColumn = hasRankingData ? "priority" : "0 AS priority"
        let wordRows = try Row.fetchAll(db, sql: """
            SELECT id, word, reading, is_common, jlpt_level, \(priorityColumn) FROM words WHERE id IN (\(placeholders))
        """, arguments: StatementArguments(args))

        // 2. All senses in one query
        let senseRows = try Row.fetchAll(db, sql: """
            SELECT word_id, parts_of_speech, definitions, info FROM senses WHERE word_id IN (\(placeholders))
        """, arguments: StatementArguments(args))

        // 3. All other forms in one query
        let formRows = try Row.fetchAll(db, sql: """
            SELECT word_id, word, reading FROM other_forms WHERE word_id IN (\(placeholders))
        """, arguments: StatementArguments(args))

        // 4. All related words in one query
        let relatedRows = try Row.fetchAll(db, sql: """
            SELECT word_id, related FROM related_words WHERE word_id IN (\(placeholders))
        """, arguments: StatementArguments(args))

        // Group by word_id
        var sensesMap: [Int64: [JishoWord.Sense]] = [:]
        for row in senseRows {
            let wid: Int64 = row["word_id"]
            let pos: String = row["parts_of_speech"] ?? ""
            let defs: String = row["definitions"] ?? ""
            let info: String = row["info"] ?? ""
            let sense = JishoWord.Sense(
                definitions: defs.split(separator: "|").map(String.init),
                partsOfSpeech: pos.split(separator: "|").map(String.init),
                info: info.split(separator: "|").map(String.init).filter { !$0.isEmpty }
            )
            sensesMap[wid, default: []].append(sense)
        }

        var formsMap: [Int64: [JishoWord.OtherForm]] = [:]
        for row in formRows {
            let wid: Int64 = row["word_id"]
            formsMap[wid, default: []].append(
                JishoWord.OtherForm(word: row["word"], reading: row["reading"])
            )
        }

        var relatedMap: [Int64: [String]] = [:]
        for row in relatedRows {
            let wid: Int64 = row["word_id"]
            let val: String = row["related"]
            relatedMap[wid, default: []].append(contentsOf: val.split(separator: "|").map(String.init))
        }

        // Build ordered result preserving wordIDs order
        let idToRow: [Int64: Row] = Dictionary(wordRows.map { ($0["id"] as Int64, $0) }, uniquingKeysWith: { a, _ in a })

        var results: [JishoWord] = []
        for wid in wordIDs {
            guard let wordRow = idToRow[wid],
                  let senses = sensesMap[wid], !senses.isEmpty else { continue }

            let word: String = wordRow["word"]
            results.append(JishoWord(
                slug: word,
                word: word,
                reading: wordRow["reading"],
                isCommon: (wordRow["is_common"] as Int) == 1,
                jlptLevel: wordRow["jlpt_level"],
                senses: senses,
                relatedWords: relatedMap[wid] ?? [],
                otherForms: formsMap[wid] ?? [],
                priority: wordRow["priority"]
            ))
        }
        return results
    }

    // MARK: - Kanji

    func kanjiDetails(for word: String) -> [KanjiDetail] {
        let kanjiChars = extractKanji(from: word)
        guard !kanjiChars.isEmpty else { return [] }

        do {
            return try dbQueue.read { db in
                let placeholders = kanjiChars.map { _ in "?" }.joined(separator: ",")
                let args = kanjiChars.map { $0 as DatabaseValueConvertible }
                let rows = try Row.fetchAll(db, sql: """
                    SELECT character, meanings, kun_readings, on_readings, nanori_readings,
                           stroke_count, jlpt_level, grade, frequency, radical_number
                    FROM kanji WHERE character IN (\(placeholders))
                """, arguments: StatementArguments(args))

                // Preserve order of kanji as they appear in the word
                let rowMap = Dictionary(rows.map { ($0["character"] as String, $0) }, uniquingKeysWith: { a, _ in a })
                var results: [KanjiDetail] = []
                for char in kanjiChars {
                    guard let row = rowMap[char] else { continue }
                    results.append(makeKanjiDetail(from: row))
                }
                return results
            }
        } catch {
            return []
        }
    }

    func kanjiDetail(for character: String) -> KanjiDetail? {
        guard isSingleKanji(character) else { return nil }

        do {
            return try dbQueue.read { db in
                guard let row = try Row.fetchOne(db, sql: """
                    SELECT character, meanings, kun_readings, on_readings, nanori_readings,
                           stroke_count, jlpt_level, grade, frequency, radical_number
                    FROM kanji
                    WHERE character = ?
                """, arguments: [character]) else {
                    return nil
                }

                let compounds = try kanjiCompounds(for: character, db: db)
                let kanjiVGSVG = try String.fetchOne(
                    db,
                    sql: "SELECT svg FROM kanji_svg WHERE character = ?",
                    arguments: [character]
                )
                return makeKanjiDetail(
                    from: row,
                    compounds: compounds,
                    kanjiVGSVG: kanjiVGSVG,
                    isExpanded: true
                )
            }
        } catch {
            return nil
        }
    }

    private func makeKanjiDetail(
        from row: Row,
        compounds: [KanjiCompound] = [],
        kanjiVGSVG: String? = nil,
        isExpanded: Bool = false
    ) -> KanjiDetail {
        let meanings: String = row["meanings"] ?? ""
        let kun: String = row["kun_readings"] ?? ""
        let on: String = row["on_readings"] ?? ""
        let nanori: String = row["nanori_readings"] ?? ""

        return KanjiDetail(
            kanji: row["character"],
            grade: row["grade"],
            strokeCount: row["stroke_count"],
            meanings: meanings.split(separator: "|").map(String.init).filter { !$0.isEmpty },
            kunReadings: kun.split(separator: "|").map(String.init).filter { !$0.isEmpty },
            onReadings: on.split(separator: "|").map(String.init).filter { !$0.isEmpty },
            nanoriReadings: nanori.split(separator: "|").map(String.init).filter { !$0.isEmpty },
            jlptLevel: row["jlpt_level"],
            frequency: row["frequency"],
            radicalNumber: row["radical_number"],
            compounds: compounds,
            kanjiVGSVG: kanjiVGSVG,
            isExpanded: isExpanded
        )
    }

    private func kanjiCompounds(
        for character: String,
        db: Database
    ) throws -> [KanjiCompound] {
        let likePattern = "%\(character)%"
        let rows = try Row.fetchAll(db, sql: """
            SELECT w.word, w.reading, s.definitions
            FROM words AS w
            LEFT JOIN senses AS s ON s.id = (
                SELECT s1.id
                FROM senses AS s1
                WHERE s1.word_id = w.id
                ORDER BY s1.id
                LIMIT 1
            )
            WHERE w.word IS NOT NULL
              AND w.word <> ''
              AND w.word <> ?
              AND w.word LIKE ?
            ORDER BY w.is_common DESC, LENGTH(w.word) ASC, w.word ASC
            LIMIT 12
        """, arguments: [character, likePattern])

        return rows.compactMap { row in
            guard let word: String = row["word"], !word.isEmpty else { return nil }
            let definitions: String = row["definitions"] ?? ""
            return KanjiCompound(
                word: word,
                reading: row["reading"] ?? "",
                meanings: definitions.split(separator: "|").map(String.init).filter { !$0.isEmpty }
            )
        }
    }

    private func extractKanji(from word: String) -> [String] {
        var seen = Set<Character>()
        var result: [String] = []
        for char in word {
            guard !seen.contains(char), isKanji(char) else { continue }
            seen.insert(char)
            result.append(String(char))
        }
        return result
    }

    private func isKanji(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        let value = scalar.value
        return (0x4E00...0x9FFF).contains(value) || (0x3400...0x4DBF).contains(value)
    }

    private func isSingleKanji(_ text: String) -> Bool {
        guard text.count == 1, let character = text.first else { return false }
        return isKanji(character)
    }

    private func isJapaneseCharacter(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        let value = scalar.value
        return isKanji(character)
            || (0x3040...0x309F).contains(value)
            || (0x30A0...0x30FF).contains(value)
            || (0xFF66...0xFF9D).contains(value)
    }

    private func isKatakanaOnly(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard !scalars.isEmpty else { return false }
        return scalars.allSatisfy { scalar in
            let value = scalar.value
            return (0x30A0...0x30FF).contains(value) || (0xFF66...0xFF9D).contains(value)
        }
    }

    private enum KanaStyle {
        case hiragana
        case katakana
    }

    private func preferredKanaStyle(for text: String) -> KanaStyle? {
        let kanaScalars = text.unicodeScalars.filter { scalar in
            let value = scalar.value
            return (0x3041...0x3096).contains(value) || (0x30A1...0x30F6).contains(value)
        }
        guard !kanaScalars.isEmpty else { return nil }

        let hasHiragana = kanaScalars.contains { (0x3041...0x3096).contains($0.value) }
        let hasKatakana = kanaScalars.contains { (0x30A1...0x30F6).contains($0.value) }

        if hasKatakana && !hasHiragana { return .katakana }
        if hasHiragana && !hasKatakana { return .hiragana }
        return nil
    }

    private func isKanaOnly(_ text: String) -> Bool {
        let scalars = text.unicodeScalars.filter { !$0.properties.isWhitespace }
        guard !scalars.isEmpty else { return false }
        return scalars.allSatisfy { scalar in
            let value = scalar.value
            return (0x3041...0x3096).contains(value) || (0x30A1...0x30F6).contains(value)
        }
    }

    private func convertingKana(_ text: String, to style: KanaStyle) -> String {
        convertingKana(text) { value in
            switch style {
            case .hiragana:
                guard (0x30A1...0x30F6).contains(value), let shifted = UnicodeScalar(value - 0x60) else {
                    return nil
                }
                return shifted
            case .katakana:
                guard (0x3041...0x3096).contains(value), let shifted = UnicodeScalar(value + 0x60) else {
                    return nil
                }
                return shifted
            }
        }
    }

    // MARK: - Example Sentences

    func exampleSentences(for word: JishoWord, preferredForm: String? = nil, limit: Int = 5) -> [ExampleSentence] {
        guard limit > 0 else { return [] }
        let cacheKey = exampleSentenceCacheKey(for: word, preferredForm: preferredForm, limit: limit)
        if let cached = exampleSentenceCache.value(for: cacheKey) {
            return cached
        }

        do {
            let rows = try dbQueue.read { db in
                let exactTerms = exampleSentenceLinkedTerms(for: word, preferredForm: preferredForm)
                var collected = try fetchExampleSentenceRows(
                    db: db,
                    linkedTerms: exactTerms,
                    limit: max(limit * 3, Self.exampleSentenceRankingCandidates)
                )

                if collected.count < limit {
                    let fallbackTerms = exampleSentenceFallbackTerms(for: word, preferredForm: preferredForm)
                    let fallbackRows = try fetchExampleSentenceFallbackRows(
                        db: db,
                        fallbackTerms: fallbackTerms,
                        excluding: Set(collected.map(\.id)),
                        limit: limit * 6
                    )
                    collected.append(contentsOf: fallbackRows)
                }

                collected = collected.filter { isExampleRowValidForStrictMatch($0, word: word) }

                let rankedRows = rankExampleSentenceRows(collected, for: word, preferredForm: preferredForm)
                let trimmedPreferredForm = preferredForm?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let trimmedPreferredForm, !trimmedPreferredForm.isEmpty {
                    let preferredRows = rankedRows.filter { $0.matchedTerm == trimmedPreferredForm }
                    if !preferredRows.isEmpty {
                        return Array(preferredRows.prefix(limit))
                    }
                }

                return Array(rankedRows.prefix(limit))
            }

            let sentences = rows.map { row in
                ExampleSentence(
                    japanese: row.japanese,
                    english: row.english,
                    furiganaTokens: self.furiganaTokens(for: row.japanese, precomputed: row.furigana)
                )
            }
            exampleSentenceCache.insert(sentences, for: cacheKey)
            return sentences
        } catch {
            return []
        }
    }

    func cachedExampleSentences(for word: JishoWord, preferredForm: String? = nil, limit: Int = 5) -> [ExampleSentence]? {
        guard limit > 0 else { return [] }
        return exampleSentenceCache.value(for: exampleSentenceCacheKey(for: word, preferredForm: preferredForm, limit: limit))
    }

    func prepareExampleSentences(for word: JishoWord, preferredForm: String? = nil, limit: Int = 5) {
        _ = exampleSentences(for: word, preferredForm: preferredForm, limit: limit)
    }

    /// Furigana tokens for an example sentence. Prefers the precomputed tokens baked
    /// into the database by the offline morphological analyzer; falls back to the
    /// on-device heuristic tokenizer only for databases built before the column existed.
    private func furiganaTokens(
        for japanese: String,
        precomputed: String?
    ) -> [ExampleSentence.FuriganaToken] {
        if let precomputed,
           let tokens = SentenceFuriganaTokenizer.precomputedTokens(fromJSON: precomputed) {
            return tokens
        }
        return SentenceFuriganaTokenizer.tokens(
            in: japanese,
            compoundReadingProvider: furiganaReading
        )
    }

    private func exampleSentenceCacheKey(
        for word: JishoWord,
        preferredForm: String?,
        limit: Int
    ) -> ExampleSentenceCacheKey {
        ExampleSentenceCacheKey(
            word: word.word,
            reading: word.reading,
            preferredForm: preferredForm?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            limit: limit
        )
    }

    func exampleSentences(for word: String, limit: Int = 5) -> [ExampleSentence] {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let resolved = resolve(trimmed) {
            return exampleSentences(for: resolved, limit: limit)
        }

        do {
            let rows = try dbQueue.read { db in
                let rows = try Row.fetchAll(db, sql: """
                    SELECT s.japanese, s.english, s.furigana
                    FROM sentences s
                    JOIN sentence_words sw ON sw.sentence_id = s.id
                    WHERE sw.word = ?
                    LIMIT ?
                """, arguments: [trimmed, limit])

                return rows.map { row in
                    (
                        japanese: row["japanese"] as String,
                        english: row["english"] as String,
                        furigana: row["furigana"] as String?
                    )
                }
            }

            return rows.map { row in
                ExampleSentence(
                    japanese: row.japanese,
                    english: row.english,
                    furiganaTokens: self.furiganaTokens(for: row.japanese, precomputed: row.furigana)
                )
            }
        } catch {
            return []
        }
    }

    private struct ExampleSentenceRow {
        let id: Int64
        let japanese: String
        let english: String
        let matchedTerm: String
        let source: ExampleSentenceSource
        /// Precomputed furigana token JSON from the `sentences.furigana` column
        /// (built offline by a proper morphological analyzer). `nil` for rows from
        /// a database built before that column existed.
        let furigana: String?
    }

    private enum ExampleSentenceSource {
        case exactLink
        case fallbackText
    }

    private func isExampleRowValidForStrictMatch(_ row: ExampleSentenceRow, word: JishoWord) -> Bool {
        let term = row.matchedTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term == "がち" || term == "ガチ" else { return true }

        let partsOfSpeech = word.senses.flatMap(\.partsOfSpeech).map { $0.lowercased() }.joined(separator: " ")
        let isSuffixSense = partsOfSpeech.contains("suffix")
        if !isSuffixSense {
            return false
        }

        let sentence = row.japanese
        guard let range = sentence.range(of: term) else { return true }
        guard range.upperBound < sentence.endIndex else { return true }

        let nextChar = sentence[range.upperBound]
        let invalidFollowers: Set<Character> = [
            "ょ", "ゃ", "ゅ", "ョ", "ャ", "ュ",
            "ら", "り", "る", "れ", "ろ",
            "ラ", "リ", "ル", "レ", "ロ",
            "ん", "ン", "っ", "ッ"
        ]
        return !invalidFollowers.contains(nextChar)
    }

    private func exampleSentenceLinkedTerms(for word: JishoWord, preferredForm: String? = nil) -> [String] {
        var terms: [String] = []
        var seen = Set<String>()

        // One-character words are allowed: the database links only kanji words of one
        // character, by whole token, so 猫 does not match inside 子猫.
        func append(_ text: String?) {
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else { return }
            guard seen.insert(trimmed).inserted else { return }
            terms.append(trimmed)
        }

        append(preferredForm)
        append(word.word)
        for form in word.otherForms {
            append(form.word)
        }

        return terms
    }

    private func exampleSentenceFallbackTerms(for word: JishoWord, preferredForm: String? = nil) -> [String] {
        var terms: [String] = []
        var seen = Set<String>()

        func append(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { return }
            guard seen.insert(trimmed).inserted else { return }
            terms.append(trimmed)
        }

        let baseWord = preferredForm?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? preferredForm!.trimmingCharacters(in: .whitespacesAndNewlines)
            : word.word
        let partsOfSpeech = word.senses.flatMap(\.partsOfSpeech).map { $0.lowercased() }
        let joinedPOS = partsOfSpeech.joined(separator: " ")
        let isNaAdjective =
            joinedPOS.contains("na-adjective") ||
            joinedPOS.contains("na-adj") ||
            joinedPOS.contains("adjectival noun") ||
            joinedPOS.contains("quasi-adjective") ||
            joinedPOS.contains("keiyodoshi")
        let isIAdjective =
            joinedPOS.contains("i-adjective") ||
            joinedPOS.contains("i-adj") ||
            joinedPOS.contains("keiyoushi")

        if isNaAdjective {
            append(baseWord + "な")
            append(baseWord + "だ")
            append(baseWord + "で")
            append(baseWord + "では")
            append(baseWord + "じゃ")
            append(baseWord + "に")
            append(baseWord + "だった")
            append(baseWord + "ではない")
            append(baseWord + "ではなくて")
        } else if isIAdjective, baseWord.hasSuffix("い"), baseWord.count >= 2 {
            let stem = String(baseWord.dropLast())
            append(baseWord)
            append(stem + "く")
            append(stem + "くて")
            append(stem + "かった")
            append(stem + "くない")
        }

        return terms
    }

    /// Shortest linked sentences handed to ranking, so the gloss check has real choices.
    private static let exampleSentenceRankingCandidates = 40
    /// Linked sentences sorted by length. The busiest words (彼, 私) link to over 30,000
    /// sentences, and sorting all of them cold takes a quarter of a second or more.
    private static let exampleSentenceLinkedPool = 2_000
    /// Characters a sentence needs besides the word itself to show how it is used.
    private static let exampleSentenceMinimumContext = 4

    private func fetchExampleSentenceRows(
        db: Database,
        linkedTerms: [String],
        limit: Int
    ) throws -> [ExampleSentenceRow] {
        guard !linkedTerms.isEmpty else { return [] }

        let placeholders = linkedTerms.map { _ in "?" }.joined(separator: ",")
        var args = StatementArguments()
        for term in linkedTerms {
            args += [term]
        }
        args += [Self.exampleSentenceLinkedPool, limit]

        let rows = try Row.fetchAll(db, sql: """
            SELECT s.id, s.japanese, s.english, s.furigana, sw.word AS matched_word
            FROM (
                SELECT sentence_id, word
                FROM sentence_words
                WHERE word IN (\(placeholders))
                LIMIT ?
            ) sw
            JOIN sentences s ON s.id = sw.sentence_id
            ORDER BY length(s.japanese), s.id
            LIMIT ?
        """, arguments: args)

        return rows.compactMap { row in
            guard let id: Int64 = row["id"],
                  let japanese: String = row["japanese"],
                  let english: String = row["english"],
                  let matchedWord: String = row["matched_word"] else {
                return nil
            }

            return ExampleSentenceRow(
                id: id,
                japanese: japanese,
                english: english,
                matchedTerm: matchedWord,
                source: .exactLink,
                furigana: row["furigana"]
            )
        }
    }

    private func fetchExampleSentenceFallbackRows(
        db: Database,
        fallbackTerms: [String],
        excluding excludedIDs: Set<Int64>,
        limit: Int
    ) throws -> [ExampleSentenceRow] {
        guard !fallbackTerms.isEmpty else { return [] }

        let conditions = fallbackTerms.map { _ in "japanese LIKE ?" }.joined(separator: " OR ")
        var args = StatementArguments()
        for term in fallbackTerms {
            args += ["%\(term)%"]
        }
        args += [limit]

        let rows = try Row.fetchAll(db, sql: """
            SELECT id, japanese, english, furigana
            FROM sentences
            WHERE \(conditions)
            LIMIT ?
        """, arguments: args)

        var matches: [ExampleSentenceRow] = []
        for row in rows {
            guard let id: Int64 = row["id"],
                  !excludedIDs.contains(id),
                  let japanese: String = row["japanese"],
                  let english: String = row["english"] else {
                continue
            }

            guard let matchedTerm = fallbackTerms.first(where: { japanese.contains($0) }) else { continue }
            matches.append(
                ExampleSentenceRow(
                    id: id,
                    japanese: japanese,
                    english: english,
                    matchedTerm: matchedTerm,
                    source: .fallbackText,
                    furigana: row["furigana"]
                )
            )
        }

        return matches
    }

    private func rankExampleSentenceRows(
        _ rows: [ExampleSentenceRow],
        for word: JishoWord,
        preferredForm: String? = nil
    ) -> [ExampleSentenceRow] {
        let preferredTerms = exampleSentenceFallbackTerms(for: word, preferredForm: preferredForm)
        let preferredExactTerms = Set(exampleSentenceLinkedTerms(for: word, preferredForm: preferredForm))
        let glossPattern = exampleSentenceGlossPattern(for: word)

        let preferredForm = preferredForm?.trimmingCharacters(in: .whitespacesAndNewlines)

        return rows.sorted { lhs, rhs in
            let lhsScore = exampleSentenceScore(lhs, preferredTerms: preferredTerms, preferredExactTerms: preferredExactTerms, preferredForm: preferredForm, glossPattern: glossPattern)
            let rhsScore = exampleSentenceScore(rhs, preferredTerms: preferredTerms, preferredExactTerms: preferredExactTerms, preferredForm: preferredForm, glossPattern: glossPattern)
            if lhsScore != rhsScore {
                return lhsScore > rhsScore
            }
            if lhs.japanese.count != rhs.japanese.count {
                return lhs.japanese.count < rhs.japanese.count
            }
            return lhs.id < rhs.id
        }
    }

    /// Matches the first sense's English glosses as whole words, plural and verb endings
    /// included, so a sentence that uses 猫 to mean "cat" ranks above the idiom 猫に小判
    /// ("pearls before swine").
    private func exampleSentenceGlossPattern(for word: JishoWord) -> NSRegularExpression? {
        let glosses = (word.senses.first?.definitions ?? []).compactMap { definition -> String? in
            var gloss = definition
            while let note = gloss.range(of: #"\([^()]*\)"#, options: .regularExpression) {
                gloss.replaceSubrange(note, with: " ")
            }
            gloss = gloss.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if gloss.hasPrefix("to ") {
                gloss.removeFirst(3)
            }
            return gloss.isEmpty ? nil : NSRegularExpression.escapedPattern(for: gloss)
        }
        guard !glosses.isEmpty else { return nil }
        return try? NSRegularExpression(
            pattern: #"\b(?:"# + glosses.joined(separator: "|") + #")(?:s|es|d|ed|ing)?\b"#,
            options: [.caseInsensitive]
        )
    }

    private func exampleSentenceScore(
        _ row: ExampleSentenceRow,
        preferredTerms: [String],
        preferredExactTerms: Set<String>,
        preferredForm: String?,
        glossPattern: NSRegularExpression?
    ) -> Int {
        var score = 0

        switch row.source {
        case .exactLink:
            score += 1_000
        case .fallbackText:
            score += 400
        }

        if let index = preferredTerms.firstIndex(of: row.matchedTerm) {
            score += 300 - index * 12
        }

        if preferredExactTerms.contains(row.matchedTerm) {
            score += 250
        }

        if let preferredForm, row.matchedTerm == preferredForm {
            score += 2_000
        }

        // Larger than the whole length penalty: the main meaning outranks a shorter idiom.
        if let glossPattern,
           glossPattern.firstMatch(in: row.english, range: NSRange(row.english.startIndex..., in: row.english)) != nil {
            score += 300
        }

        // A sentence that is little more than the word itself (食べる。) shows no usage.
        if row.japanese.count - row.matchedTerm.count < Self.exampleSentenceMinimumContext {
            score -= 200
        }

        score -= min(row.japanese.count, 160)
        return score
    }
}

enum RomajiNormalizer {
    private static let kanaMap: [String: String] = [
        "kya": "きゃ", "kyu": "きゅ", "kyo": "きょ",
        "gya": "ぎゃ", "gyu": "ぎゅ", "gyo": "ぎょ",
        "sha": "しゃ", "shu": "しゅ", "sho": "しょ",
        "sya": "しゃ", "syu": "しゅ", "syo": "しょ",
        "ja": "じゃ", "ju": "じゅ", "jo": "じょ",
        "jya": "じゃ", "jyu": "じゅ", "jyo": "じょ",
        "cha": "ちゃ", "chu": "ちゅ", "cho": "ちょ",
        "cya": "ちゃ", "cyu": "ちゅ", "cyo": "ちょ",
        "nya": "にゃ", "nyu": "にゅ", "nyo": "にょ",
        "hya": "ひゃ", "hyu": "ひゅ", "hyo": "ひょ",
        "bya": "びゃ", "byu": "びゅ", "byo": "びょ",
        "pya": "ぴゃ", "pyu": "ぴゅ", "pyo": "ぴょ",
        "mya": "みゃ", "myu": "みゅ", "myo": "みょ",
        "rya": "りゃ", "ryu": "りゅ", "ryo": "りょ",
        "fa": "ふぁ", "fi": "ふぃ", "fe": "ふぇ", "fo": "ふぉ",
        "tsa": "つぁ", "tsi": "つぃ", "tse": "つぇ", "tso": "つぉ",
        "she": "しぇ", "je": "じぇ", "che": "ちぇ",
        "ti": "てぃ", "tu": "とぅ", "di": "でぃ", "du": "どぅ",
        "wi": "うぃ", "we": "うぇ", "wo": "を",
        "va": "ゔぁ", "vi": "ゔぃ", "vu": "ゔ", "ve": "ゔぇ", "vo": "ゔぉ",
        "shi": "し", "chi": "ち", "tsu": "つ", "fu": "ふ", "ji": "じ",
        "ka": "か", "ki": "き", "ku": "く", "ke": "け", "ko": "こ",
        "ga": "が", "gi": "ぎ", "gu": "ぐ", "ge": "げ", "go": "ご",
        "sa": "さ", "su": "す", "se": "せ", "so": "そ",
        "za": "ざ", "zu": "ず", "ze": "ぜ", "zo": "ぞ",
        "ta": "た", "te": "て", "to": "と",
        "da": "だ", "de": "で", "do": "ど",
        "na": "な", "ni": "に", "nu": "ぬ", "ne": "ね", "no": "の",
        "ha": "は", "hi": "ひ", "he": "へ", "ho": "ほ",
        "ba": "ば", "bi": "び", "bu": "ぶ", "be": "べ", "bo": "ぼ",
        "pa": "ぱ", "pi": "ぴ", "pu": "ぷ", "pe": "ぺ", "po": "ぽ",
        "ma": "ま", "mi": "み", "mu": "む", "me": "め", "mo": "も",
        "ya": "や", "yu": "ゆ", "yo": "よ",
        "ra": "ら", "ri": "り", "ru": "る", "re": "れ", "ro": "ろ",
        "wa": "わ",
        "a": "あ", "i": "い", "u": "う", "e": "え", "o": "お"
    ]

    static func kanaForms(for query: String) -> [String] {
        guard let hiragana = hiragana(from: query) else { return [] }
        let katakana = hiraganaToKatakana(hiragana)
        if katakana == hiragana {
            return [hiragana]
        }
        return [hiragana, katakana]
    }

    private static func hiragana(from query: String) -> String? {
        let normalized = query
            .lowercased()
            .filter { $0.isLetter }

        guard !normalized.isEmpty else { return nil }

        let characters = Array(normalized)
        var result = ""
        var index = 0

        while index < characters.count {
            let current = characters[index]

            if shouldInsertSmallTsu(characters: characters, index: index) {
                result.append("っ")
                index += 1
                continue
            }

            if current == "n" {
                if index + 1 >= characters.count {
                    result.append("ん")
                    index += 1
                    continue
                }

                let next = characters[index + 1]
                if next == "n" {
                    result.append("ん")
                    index += 1
                    continue
                }

                if !isVowel(next) && next != "y" {
                    result.append("ん")
                    index += 1
                    continue
                }
            }

            if let matched = longestKanaMatch(characters: characters, index: index) {
                result.append(matched.kana)
                index += matched.length
            } else {
                return nil
            }
        }

        return result
    }

    private static func longestKanaMatch(characters: [Character], index: Int) -> (kana: String, length: Int)? {
        for length in stride(from: 3, through: 1, by: -1) {
            guard index + length <= characters.count else { continue }
            let key = String(characters[index..<(index + length)])
            if let kana = kanaMap[key] {
                return (kana, length)
            }
        }
        return nil
    }

    private static func shouldInsertSmallTsu(characters: [Character], index: Int) -> Bool {
        guard index + 1 < characters.count else { return false }
        let current = characters[index]
        let next = characters[index + 1]
        guard current == next else { return false }
        guard !isVowel(current), current != "n" else { return false }
        return true
    }

    private static func isVowel(_ character: Character) -> Bool {
        ["a", "i", "u", "e", "o"].contains(character)
    }

    private static func hiraganaToKatakana(_ text: String) -> String {
        String(text.unicodeScalars.map { scalar in
            let value = scalar.value
            if (0x3041...0x3096).contains(value), let shifted = UnicodeScalar(value + 0x60) {
                return Character(shifted)
            }
            return Character(scalar)
        })
    }
}
