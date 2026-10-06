import Compression
import Foundation
import GRDB
import libzstd

// MARK: - Import table

/// What a picked or pasted file turned out to be, shown in the import sheet.
enum FlashcardImportSource: Equatable, Sendable {
    case ankiPackage
    case ankiText
    case quizlet
    case spreadsheet

    var label: String {
        switch self {
        case .ankiPackage: return "Anki deck"
        case .ankiText: return "Anki text export"
        case .quizlet: return "Quizlet-style list"
        case .spreadsheet: return "Spreadsheet"
        }
    }
}

/// Which source column feeds each card field; nil leaves the field empty.
struct FlashcardImportMapping: Equatable, Sendable {
    var word: Int?
    var reading: Int?
    var meaning: Int?
    var example: Int?
    var exampleTranslation: Int?
}

/// A source reduced to named columns of plain text, before the user confirms which column is which.
struct FlashcardImportTable: Equatable, Sendable {
    let source: FlashcardImportSource
    let columns: [String]
    let records: [[String]]
    let suggestedDeckName: String?
    let suggestedMapping: FlashcardImportMapping

    func sampleValue(forColumn index: Int) -> String? {
        records.lazy.map { Self.value(at: index, in: $0) }.first { !$0.isEmpty }
    }

    func result(for mapping: FlashcardImportMapping) -> FlashcardImportParseResult {
        guard let wordIndex = mapping.word, let meaningIndex = mapping.meaning else {
            return FlashcardImportParseResult(rows: [], excludedCardCount: 0)
        }

        var rows: [FlashcardImportRow] = []
        var excludedCardCount = 0

        for record in records {
            let rawWord = Self.value(at: wordIndex, in: record)
            let word = AnkiText.expression(rawWord)
            let meaning = Self.value(at: meaningIndex, in: record)
            guard !word.isEmpty, !meaning.isEmpty else { continue }

            // Anki's 漢字[かんじ] notation carries the reading when no reading column is chosen.
            var reading = mapping.reading.map { AnkiText.reading(Self.value(at: $0, in: record)) } ?? ""
            if reading.isEmpty, AnkiText.hasFurigana(rawWord) {
                reading = AnkiText.reading(rawWord)
            }
            let example = mapping.example
                .map { AnkiText.expression(Self.value(at: $0, in: record)) }
                .flatMap(\.nilIfEmpty)
            let exampleTranslation = mapping.exampleTranslation
                .map { Self.value(at: $0, in: record) }
                .flatMap(\.nilIfEmpty)

            if (example?.count ?? 0) > FlashcardCSVParser.japaneseExampleCharacterLimit
                || (exampleTranslation?.count ?? 0) > FlashcardCSVParser.englishExampleCharacterLimit {
                excludedCardCount += 1
                continue
            }

            rows.append(FlashcardImportRow(
                word: word,
                reading: reading,
                meaning: meaning,
                example: example,
                exampleTranslation: exampleTranslation
            ))
        }

        return FlashcardImportParseResult(rows: rows, excludedCardCount: excludedCardCount)
    }

    fileprivate static func value(at index: Int, in record: [String]) -> String {
        guard record.indices.contains(index) else { return "" }
        return record[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum FlashcardImportError: LocalizedError {
    case unsupportedEncoding
    case needsTwoColumns
    case damagedPackage
    case packageTooLarge

    var errorDescription: String? {
        switch self {
        case .unsupportedEncoding:
            return "This file’s text encoding isn’t supported. Save it as UTF-8 and try again."
        case .needsTwoColumns:
            return "Each card needs at least a word and a meaning, separated by a tab or comma."
        case .damagedPackage:
            return "This Anki deck couldn’t be opened. Export it again from Anki and try once more."
        case .packageTooLarge:
            return "This Anki deck is too large to import. Export it without media and try again."
        }
    }
}

/// Kotoba's original CSV entry point, now a thin wrapper over the general importer.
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
        let table: FlashcardImportTable
        do {
            table = try FlashcardImportReader.table(fromText: text, suggestedDeckName: nil)
        } catch FlashcardImportError.needsTwoColumns {
            throw ParseError.missingRequiredColumns
        }
        guard table.suggestedMapping.word != nil, table.suggestedMapping.meaning != nil else {
            throw ParseError.missingRequiredColumns
        }
        return table.result(for: table.suggestedMapping)
    }
}

// MARK: - Reader

/// Turns Anki decks, Anki text exports, Quizlet exports, and spreadsheets into an import table.
enum FlashcardImportReader {
    static let maximumPackageBytes = 1024 * 1024 * 1024
    static let maximumCollectionBytes = 512 * 1024 * 1024

    static func table(fromFileAt url: URL) throws -> FlashcardImportTable {
        let deckName = url.deletingPathExtension().lastPathComponent.nilIfEmpty
        switch url.pathExtension.lowercased() {
        case "apkg", "colpkg":
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attributes[.size] as? Int, size > maximumPackageBytes {
                throw FlashcardImportError.packageTooLarge
            }
            let data = try Data(contentsOf: url, options: .alwaysMapped)
            return try AnkiPackageReader.table(from: data, suggestedDeckName: deckName)
        default:
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let data = try file.read(upToCount: FlashcardCSVParser.maximumFileBytes + 1) ?? Data()
            guard data.count <= FlashcardCSVParser.maximumFileBytes else {
                throw FlashcardCSVParser.ParseError.fileTooLarge
            }
            return try table(fromText: decodeText(data), suggestedDeckName: deckName)
        }
    }

    /// Japanese Excel saves CSV as Shift-JIS, and some tools write UTF-16, so try those after UTF-8.
    static func decodeText(_ data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) {
            return text
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .shiftJIS) { return text }
        throw FlashcardImportError.unsupportedEncoding
    }

    static func table(fromText rawText: String, suggestedDeckName: String?) throws -> FlashcardImportTable {
        guard rawText.utf8.count <= FlashcardCSVParser.maximumFileBytes else {
            throw FlashcardCSVParser.ParseError.fileTooLarge
        }
        let text = rawText.hasPrefix("\u{FEFF}") ? String(rawText.dropFirst()) : rawText
        let (options, body) = ankiHeader(in: text)

        let delimiter = options["separator"].flatMap(ankiSeparator) ?? detectDelimiter(in: body)
        var table = rows(in: body, delimiter: delimiter)
            .filter { $0.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        guard !table.isEmpty else { throw FlashcardCSVParser.ParseError.emptyFile }

        let cleansMarkup = options["html"]?.lowercased() == "true"
        table = table.map { row in
            row.map { cleansMarkup || AnkiText.looksLikeMarkup($0) ? AnkiText.plain($0) : $0 }
        }

        var names: [String]?
        if let declared = options["columns"] {
            names = declared.components(separatedBy: delimiter).map { $0.trimmingCharacters(in: .whitespaces) }
        } else if looksLikeHeader(table[0]) {
            names = table.removeFirst()
        }
        guard table.count <= FlashcardCSVParser.maximumRows else {
            throw FlashcardCSVParser.ParseError.tooManyRows
        }

        // Quizlet never quotes fields, so a comma inside a definition splits it; rejoin the tail.
        if names == nil, delimiter != "\t", modalWidth(of: table) == 2 {
            table = table.map { $0.count > 2 ? [$0[0], $0[1...].joined(separator: delimiter)] : $0 }
        }

        let width = max(names?.count ?? 0, table.map(\.count).max() ?? 0)
        guard width >= 2 else { throw FlashcardImportError.needsTwoColumns }

        var columns = (0..<width).map { index in
            names.flatMap { $0.indices.contains(index) ? $0[index].nilIfEmpty : nil } ?? "Column \(index + 1)"
        }
        // Anki marks bookkeeping columns by 1-based position; they never hold card text.
        var ignored = Set<Int>()
        for (key, label) in [("guid column", "GUID"), ("notetype column", "Note type"), ("deck column", "Deck"), ("tags column", "Tags")] {
            if let position = options[key].flatMap(Int.init), (1...width).contains(position) {
                columns[position - 1] = label
                ignored.insert(position - 1)
            }
        }

        let records = table.map { row in (0..<width).map { row.indices.contains($0) ? row[$0] : "" } }
        let source: FlashcardImportSource
        if !options.isEmpty {
            source = .ankiText
        } else if names == nil, width == 2 {
            source = .quizlet
        } else {
            source = .spreadsheet
        }

        return FlashcardImportTable(
            source: source,
            columns: columns,
            records: records,
            suggestedDeckName: suggestedDeckName,
            suggestedMapping: FieldRole.suggestMapping(
                columns: columns,
                hasHeader: names != nil,
                records: records,
                ignored: ignored
            )
        )
    }

    // MARK: Text helpers

    private static let ankiHeaderKeys: Set<String> = [
        "separator", "html", "columns", "tags", "deck", "notetype",
        "guid column", "notetype column", "deck column", "tags column",
    ]

    /// Anki 2.1.55+ text exports open with `#key:value` lines describing the file.
    private static func ankiHeader(in text: String) -> ([String: String], String) {
        var options: [String: String] = [:]
        var index = text.startIndex
        while index < text.endIndex {
            let lineEnd = text[index...].firstIndex(where: \.isNewline) ?? text.endIndex
            let line = text[index..<lineEnd]
            guard line.hasPrefix("#"), let colon = line.firstIndex(of: ":") else { break }
            let key = line[line.index(after: line.startIndex)..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard ankiHeaderKeys.contains(key) else { break }
            options[key] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            index = lineEnd < text.endIndex ? text.index(after: lineEnd) : lineEnd
        }
        return (options, String(text[index...]))
    }

    private static func ankiSeparator(_ value: String) -> String? {
        switch value.lowercased() {
        case "tab": return "\t"
        case "comma": return ","
        case "semicolon": return ";"
        case "space": return " "
        case "pipe": return "|"
        case "colon": return ":"
        default: return value.count == 1 ? value : nil
        }
    }

    /// Tab wins whenever most lines carry one; otherwise the separator shared by the most lines.
    static func detectDelimiter(in body: String) -> String {
        let lines = body.split(whereSeparator: \.isNewline)
            .prefix(50)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !lines.isEmpty else { return "," }
        func share(_ delimiter: String) -> Double {
            Double(lines.filter { $0.contains(delimiter) }.count) / Double(lines.count)
        }
        if share("\t") >= 0.5 { return "\t" }
        let best = [",", ";", " - ", "|"].max { share($0) < share($1) } ?? ","
        return share(best) >= 0.8 ? best : ","
    }

    private static let exactHeaderNames: Set<String> = [
        "word", "japanese", "front", "term", "expression", "vocab", "vocabulary", "kanji",
        "meaning", "english", "definition", "back", "reading", "kana", "furigana",
    ]

    /// English headers name fields in plain Latin text. A Japanese header such as 単語,意味 counts
    /// only when every cell names a field and they name different ones, so a card like
    /// 日本語 / Japanese (both naming the word) stays a card.
    private static func looksLikeHeader(_ row: [String]) -> Bool {
        let cells = row.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let roles = cells.map(FieldRole.classify)
        let distinctRoles = Set(roles.compactMap { $0 }.filter { $0 != .ignore })
        if cells.contains(where: AnkiText.containsJapanese) {
            return !cells.isEmpty && roles.allSatisfy { $0 != nil } && distinctRoles.count >= 2
        }
        if cells.contains(where: { exactHeaderNames.contains(FieldRole.normalize($0)) }) { return true }
        return distinctRoles.count >= 2
    }

    /// The most common field count; ties go to the narrower width, the likelier true shape.
    private static func modalWidth(of table: [[String]]) -> Int {
        var counts: [Int: Int] = [:]
        for row in table { counts[row.count, default: 0] += 1 }
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? 0
    }

    /// Splits delimited text. A quote opens a quoted field only at the start of a field, so
    /// unquoted Quizlet text containing a stray quote mark stays intact.
    static func rows(in text: String, delimiter: String) -> [[String]] {
        guard delimiter.count == 1, let separator = delimiter.first else {
            return text.split(whereSeparator: \.isNewline).map { $0.components(separatedBy: delimiter) }
        }

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var insideQuotes = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if insideQuotes {
                if character == "\"" {
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = next
                    } else {
                        insideQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"", field.isEmpty {
                insideQuotes = true
            } else if character == separator {
                row.append(field)
                field = ""
            } else if character.isNewline {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(character)
            }
            index = next
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

// MARK: - Field roles

enum FieldRole: Equatable {
    case word
    case reading
    case meaning
    case example
    case exampleTranslation
    case ignore

    static func normalize(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Reads a column name from Anki note types, Anki text exports, and spreadsheet headers.
    static func classify(_ name: String) -> FieldRole? {
        let n = normalize(name)
        guard !n.isEmpty else { return nil }
        func has(_ parts: String...) -> Bool { parts.contains { n.contains($0) } }

        // Japanese spreadsheet headers (単語, 意味, 読み, 例文…) sit beside the English names.
        if has("audio", "sound", "image", "picture", "pitch", "note", "tag", "frequency", "index",
               "guid", "deck", "hint", "mnemonic", "stroke", "jlpt", "speech",
               "音声", "画像", "備考", "メモ", "タグ", "品詞")
            || n == "id" || n.hasSuffix("pos") {
            return .ignore
        }
        if n == "translation" || n == "訳文"
            || (has("sentence", "example", "context", "例文") && has("english", "translation", "meaning", "訳", "英")) {
            return .exampleTranslation
        }
        if has("sentence", "example", "context", "例文") {
            return has("furigana", "reading", "kana", "読み", "ふりがな") ? .ignore : .example
        }
        if has("furigana", "reading", "kana", "hiragana", "yomi", "pronunciation",
               "読み", "よみ", "ふりがな", "フリガナ", "かな", "仮名") {
            return .reading
        }
        if has("meaning", "english", "definition", "gloss", "意味", "英語", "訳", "定義") || ["back", "answer"].contains(n) {
            return .meaning
        }
        if has("word", "expression", "vocab", "kanji", "japanese", "単語", "言葉", "語彙", "漢字", "日本語", "表現", "用語")
            || ["front", "term", "question", "target"].contains(n) {
            return .word
        }
        return nil
    }

    static func suggestMapping(
        columns: [String],
        hasHeader: Bool,
        records: [[String]],
        ignored: Set<Int>
    ) -> FlashcardImportMapping {
        var mapping = FlashcardImportMapping()
        var ignored = ignored

        if hasHeader {
            for (index, name) in columns.enumerated() where !ignored.contains(index) {
                switch classify(name) {
                case .word where mapping.word == nil: mapping.word = index
                case .reading where mapping.reading == nil: mapping.reading = index
                case .meaning where mapping.meaning == nil: mapping.meaning = index
                case .example where mapping.example == nil: mapping.example = index
                case .exampleTranslation where mapping.exampleTranslation == nil: mapping.exampleTranslation = index
                case .ignore: ignored.insert(index)
                default: break
                }
            }
        }
        guard mapping.word == nil || mapping.meaning == nil || !hasHeader else { return mapping }

        // Fill the gaps from what the columns hold: Japanese for the word, Latin text for the meaning.
        let profiles = columns.indices.map { ColumnProfile(records: records, column: $0) }
        var used = Set([mapping.word, mapping.reading, mapping.meaning, mapping.example, mapping.exampleTranslation].compactMap { $0 })
        let open = { columns.indices.filter { !used.contains($0) && !ignored.contains($0) } }

        if mapping.word == nil {
            let japanese = open().filter { profiles[$0].japanese >= 0.5 }
            mapping.word = japanese.max { profiles[$0].kanji + profiles[$0].japanese < profiles[$1].kanji + profiles[$1].japanese }
                ?? open().first
            if let word = mapping.word { used.insert(word) }
        }
        if mapping.meaning == nil {
            mapping.meaning = open().first { profiles[$0].latin >= 0.5 } ?? open().first
            if let meaning = mapping.meaning { used.insert(meaning) }
        }
        if !hasHeader, mapping.reading == nil, let word = mapping.word, profiles[word].kanji > 0.2 {
            mapping.reading = open().first { profiles[$0].kanaOnly >= 0.8 }
        }
        return mapping
    }
}

private struct ColumnProfile {
    var japanese = 0.0
    var kanji = 0.0
    var kanaOnly = 0.0
    var latin = 0.0

    init(records: [[String]], column: Int) {
        let values = records.prefix(200)
            .map { FlashcardImportTable.value(at: column, in: $0) }
            .filter { !$0.isEmpty }
        guard !values.isEmpty else { return }
        let total = Double(values.count)
        japanese = Double(values.filter(AnkiText.containsJapanese).count) / total
        kanji = Double(values.filter(AnkiText.containsKanji).count) / total
        kanaOnly = Double(values.filter(AnkiText.isKanaOnly).count) / total
        latin = Double(values.filter { !AnkiText.containsJapanese($0) && $0.contains(where: \.isLetter) }.count) / total
    }
}

// MARK: - Anki text

/// Anki fields carry HTML, sound tags, cloze markers, and `漢字[かんじ]` furigana.
enum AnkiText {
    private static let furiganaRegex = try! NSRegularExpression(pattern: " ?([^ >\\[\\]]+?)\\[([^\\]]+)\\]")
    private static let soundRegex = try! NSRegularExpression(pattern: "\\[sound:[^\\]]*\\]")
    private static let clozeRegex = try! NSRegularExpression(pattern: "\\{\\{c\\d+::(.*?)(::[^}]*)?\\}\\}")
    private static let lineBreakRegex = try! NSRegularExpression(
        pattern: "<\\s*(br|/div|/p|/li)\\s*/?>",
        options: .caseInsensitive
    )
    private static let tagRegex = try! NSRegularExpression(pattern: "<[a-zA-Z/!][^>]*>")
    private static let numericEntityRegex = try! NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
    private static let markupRegex = try! NSRegularExpression(
        pattern: "<[a-zA-Z/][^>]*>|&(nbsp|amp|lt|gt|quot|#\\d+);|\\[sound:|\\{\\{c\\d+::"
    )

    static func looksLikeMarkup(_ text: String) -> Bool {
        markupRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func plain(_ html: String) -> String {
        var text = replace(soundRegex, in: html, with: "")
        text = replace(clozeRegex, in: text, with: "$1")
        text = replace(lineBreakRegex, in: text, with: "\n")
        text = replace(tagRegex, in: text, with: "")
        text = decodeEntities(text)
        return text
            .components(separatedBy: .newlines)
            .map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    static func hasFurigana(_ text: String) -> Bool {
        furiganaRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The written form: `日本語[にほんご]` becomes `日本語`, matching Anki's `kanji:` filter.
    static func expression(_ text: String) -> String {
        replace(furiganaRegex, in: text, with: "$1").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The reading: `日本語[にほんご]` becomes `にほんご`, matching Anki's `kana:` filter.
    static func reading(_ text: String) -> String {
        replace(furiganaRegex, in: text, with: "$2").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func containsJapanese(_ text: String) -> Bool {
        text.unicodeScalars.contains { isKana($0) || isKanji($0) }
    }

    static func containsKanji(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isKanji)
    }

    static func isKanaOnly(_ text: String) -> Bool {
        var sawKana = false
        for scalar in text.unicodeScalars {
            if isKana(scalar) {
                sawKana = true
            } else if !(scalar.properties.isWhitespace || CharacterSet.punctuationCharacters.contains(scalar)) {
                return false
            }
        }
        return sawKana
    }

    private static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0x31F0...0x31FF).contains(scalar.value) || (0xFF66...0xFF9D).contains(scalar.value)
    }

    private static func isKanji(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value) || scalar.value == 0x3005
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        for (entity, value) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")] {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        let matches = numericEntityRegex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed()
        for match in matches {
            guard let range = Range(match.range, in: result),
                  let hexRange = Range(match.range(at: 1), in: result),
                  let digitsRange = Range(match.range(at: 2), in: result),
                  let code = UInt32(result[digitsRange], radix: result[hexRange].isEmpty ? 10 : 16),
                  let scalar = Unicode.Scalar(code) else { continue }
            result.replaceSubrange(range, with: String(Character(scalar)))
        }
        // Last, so `&amp;lt;` decodes to the literal text `&lt;` rather than `<`.
        return result.replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Anki packages

/// Reads `.apkg` and `.colpkg` files: a zip holding an SQLite collection, zstd-compressed since Anki 2.1.50.
enum AnkiPackageReader {
    static func table(from data: Data, suggestedDeckName: String?) throws -> FlashcardImportTable {
        let archive = try ZipArchive(data: data)
        let collection: Data
        if let entry = archive.entry(named: "collection.anki21b") {
            collection = try ZstdDecoder.decompress(
                archive.contents(of: entry, limit: FlashcardImportReader.maximumCollectionBytes),
                limit: FlashcardImportReader.maximumCollectionBytes
            )
        } else if let entry = archive.entry(named: "collection.anki21") ?? archive.entry(named: "collection.anki2") {
            collection = try archive.contents(of: entry, limit: FlashcardImportReader.maximumCollectionBytes)
        } else {
            throw FlashcardImportError.damagedPackage
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("anki-import-\(UUID().uuidString).sqlite")
        try collection.write(to: url)
        defer {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                try? FileManager.default.removeItem(atPath: url.path + suffix)
            }
        }

        var configuration = Configuration()
        configuration.prepareDatabase { db in
            // Newer collections index names with Anki's own collation.
            db.add(collation: DatabaseCollation("unicase") { $0.caseInsensitiveCompare($1) })
        }
        let queue: DatabaseQueue
        do {
            queue = try DatabaseQueue(path: url.path, configuration: configuration)
        } catch {
            throw FlashcardImportError.damagedPackage
        }

        let (fieldNames, notes) = try queue.read { db -> ([Int64: [String]], [(Int64, String)]) in
            guard try db.tableExists("notes") else { throw FlashcardImportError.damagedPackage }
            let noteCount = try Int.fetchOne(db, sql: "SELECT count(*) FROM notes") ?? 0
            guard noteCount <= FlashcardCSVParser.maximumRows else {
                throw FlashcardCSVParser.ParseError.tooManyRows
            }
            let notes = try Row.fetchAll(db, sql: "SELECT mid, flds FROM notes ORDER BY id")
                .map { (row: Row) -> (Int64, String) in (row["mid"], row["flds"]) }
            return (try noteTypeFields(db), notes)
        }
        guard !notes.isEmpty else { throw FlashcardCSVParser.ParseError.emptyFile }

        // Columns follow the most common note type first; types sharing a field name share its column.
        var notesPerType: [Int64: Int] = [:]
        for (typeID, _) in notes { notesPerType[typeID, default: 0] += 1 }
        let typeOrder = notesPerType.keys.sorted { notesPerType[$0]! > notesPerType[$1]! }
        let widest = notes.map { $0.1.split(separator: "\u{1f}", omittingEmptySubsequences: false).count }.max() ?? 0

        func names(for typeID: Int64) -> [String] {
            fieldNames[typeID] ?? (0..<widest).map { "Field \($0 + 1)" }
        }

        // A deck mixing note types (say Expression/Meaning beside Front/Back) shares one column per
        // role, so every type's cards land in the same word and meaning columns.
        var columnNames: [[String]] = []
        var columnIndex: [String: Int] = [:]
        var keysByType: [Int64: [String]] = [:]
        for typeID in typeOrder {
            var claimed = Set<FieldRole>()
            keysByType[typeID] = names(for: typeID).map { name in
                let key: String
                if let role = FieldRole.classify(name), role != .ignore, !claimed.contains(role) {
                    claimed.insert(role)
                    key = "role:\(role)"
                } else {
                    key = "name:\(name)"
                }
                if let column = columnIndex[key] {
                    if !columnNames[column].contains(name) { columnNames[column].append(name) }
                } else {
                    columnIndex[key] = columnNames.count
                    columnNames.append([name])
                }
                return key
            }
        }
        let columns = columnNames.map { $0.joined(separator: " / ") }
        guard columns.count >= 2 else { throw FlashcardImportError.needsTwoColumns }

        let records = notes.map { typeID, fields -> [String] in
            var record = Array(repeating: "", count: columns.count)
            let values = fields.split(separator: "\u{1f}", omittingEmptySubsequences: false)
            for (position, key) in (keysByType[typeID] ?? []).enumerated() where values.indices.contains(position) {
                if let column = columnIndex[key] {
                    record[column] = AnkiText.plain(String(values[position]))
                }
            }
            return record
        }

        return FlashcardImportTable(
            source: .ankiPackage,
            columns: columns,
            records: records,
            suggestedDeckName: suggestedDeckName,
            suggestedMapping: FieldRole.suggestMapping(columns: columns, hasHeader: true, records: records, ignored: [])
        )
    }

    /// Field names per note type: a `fields` table in newer collections, JSON in `col.models` before.
    private static func noteTypeFields(_ db: Database) throws -> [Int64: [String]] {
        var result: [Int64: [String]] = [:]
        if try db.tableExists("fields") {
            for row in try Row.fetchAll(db, sql: "SELECT ntid, name FROM fields ORDER BY ntid, ord") {
                result[row["ntid"], default: []].append(row["name"])
            }
        }
        if result.isEmpty,
           let json = try String.fetchOne(db, sql: "SELECT models FROM col"),
           let models = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
            for (key, value) in models {
                guard let typeID = Int64(key),
                      let model = value as? [String: Any],
                      let fields = model["flds"] as? [[String: Any]] else { continue }
                result[typeID] = fields
                    .sorted { ($0["ord"] as? Int ?? 0) < ($1["ord"] as? Int ?? 0) }
                    .compactMap { $0["name"] as? String }
            }
        }
        return result
    }
}

/// The minimal zip reading an Anki package needs: stored and deflated entries, including zip64 sizes.
struct ZipArchive {
    struct Entry {
        let name: String
        let method: Int
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let data: Data
    private let entries: [Entry]

    init(data: Data) throws {
        self.data = data
        let reader = ByteReader(data: data)

        // The end-of-central-directory record sits within the last 64 KB plus its own 22 bytes.
        var eocd: Int?
        var offset = data.count - 22
        let floor = max(0, data.count - 65_557)
        while offset >= floor {
            if try reader.u32(offset) == 0x0605_4B50 { eocd = offset; break }
            offset -= 1
        }
        guard let eocd else { throw FlashcardImportError.damagedPackage }

        var count = try reader.u16(eocd + 10)
        var directoryOffset = try reader.u32(eocd + 16)
        if count == 0xFFFF || directoryOffset == 0xFFFF_FFFF {
            let locator = eocd - 20
            guard locator >= 0, try reader.u32(locator) == 0x0706_4B50 else { throw FlashcardImportError.damagedPackage }
            let zip64 = try reader.u64(locator + 8)
            guard try reader.u32(zip64) == 0x0606_4B50 else { throw FlashcardImportError.damagedPackage }
            count = try reader.u64(zip64 + 32)
            directoryOffset = try reader.u64(zip64 + 48)
        }

        var entries: [Entry] = []
        var cursor = directoryOffset
        for _ in 0..<count {
            guard try reader.u32(cursor) == 0x0201_4B50 else { throw FlashcardImportError.damagedPackage }
            let method = try reader.u16(cursor + 10)
            var compressed = try reader.u32(cursor + 20)
            var uncompressed = try reader.u32(cursor + 24)
            let nameLength = try reader.u16(cursor + 28)
            let extraLength = try reader.u16(cursor + 30)
            let commentLength = try reader.u16(cursor + 32)
            var localOffset = try reader.u32(cursor + 42)
            let name = String(decoding: try reader.bytes(cursor + 46, count: nameLength), as: UTF8.self)

            // Zip64 stores only the oversized values, in this order, in extra field 0x0001.
            var extra = cursor + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = try reader.u16(extra)
                let size = try reader.u16(extra + 2)
                if id == 0x0001 {
                    var field = extra + 4
                    if uncompressed == 0xFFFF_FFFF { uncompressed = try reader.u64(field); field += 8 }
                    if compressed == 0xFFFF_FFFF { compressed = try reader.u64(field); field += 8 }
                    if localOffset == 0xFFFF_FFFF { localOffset = try reader.u64(field) }
                }
                extra += 4 + size
            }

            entries.append(Entry(
                name: name,
                method: method,
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                localHeaderOffset: localOffset
            ))
            cursor = extraEnd + commentLength
        }
        self.entries = entries
    }

    func entry(named name: String) -> Entry? {
        entries.first { $0.name == name }
    }

    func contents(of entry: Entry, limit: Int) throws -> Data {
        guard entry.uncompressedSize <= limit else { throw FlashcardImportError.packageTooLarge }
        let reader = ByteReader(data: data)
        guard try reader.u32(entry.localHeaderOffset) == 0x0403_4B50 else { throw FlashcardImportError.damagedPackage }
        let start = entry.localHeaderOffset + 30
            + (try reader.u16(entry.localHeaderOffset + 26))
            + (try reader.u16(entry.localHeaderOffset + 28))
        let compressed = try reader.bytes(start, count: entry.compressedSize)

        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            guard entry.uncompressedSize > 0 else { return Data() }
            guard !compressed.isEmpty else { throw FlashcardImportError.damagedPackage }
            var output = Data(count: entry.uncompressedSize)
            let written = output.withUnsafeMutableBytes { destination in
                compressed.withUnsafeBytes { source in
                    // COMPRESSION_ZLIB is raw DEFLATE, the format zip uses.
                    compression_decode_buffer(
                        destination.bindMemory(to: UInt8.self).baseAddress!,
                        entry.uncompressedSize,
                        source.bindMemory(to: UInt8.self).baseAddress!,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.uncompressedSize else { throw FlashcardImportError.damagedPackage }
            return output
        default:
            throw FlashcardImportError.damagedPackage
        }
    }
}

private struct ByteReader {
    let data: Data

    /// No real package has a size or offset near this (1 TB), and capping values here keeps
    /// the offset arithmetic on them from overflowing.
    private static let maximumValue: UInt64 = 1 << 40

    func bytes(_ offset: Int, count: Int) throws -> Data.SubSequence {
        guard offset >= 0, count >= 0, offset + count <= data.count else { throw FlashcardImportError.damagedPackage }
        let start = data.startIndex + offset
        return data[start..<(start + count)]
    }

    func u16(_ offset: Int) throws -> Int { try integer(offset, count: 2) }
    func u32(_ offset: Int) throws -> Int { try integer(offset, count: 4) }
    func u64(_ offset: Int) throws -> Int { try integer(offset, count: 8) }

    private func integer(_ offset: Int, count: Int) throws -> Int {
        var value: UInt64 = 0
        for (shift, byte) in try bytes(offset, count: count).enumerated() {
            value |= UInt64(byte) << (8 * UInt64(shift))
        }
        guard value <= Self.maximumValue else { throw FlashcardImportError.damagedPackage }
        return Int(value)
    }
}

enum ZstdDecoder {
    static func decompress(_ input: Data, limit: Int) throws -> Data {
        guard let stream = ZSTD_createDStream() else { throw FlashcardImportError.damagedPackage }
        defer { ZSTD_freeDStream(stream) }
        guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else { throw FlashcardImportError.damagedPackage }

        var output = Data()
        var buffer = [UInt8](repeating: 0, count: ZSTD_DStreamOutSize())
        var remaining: Int = 0

        try input.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            var inBuffer = ZSTD_inBuffer(src: source.baseAddress, size: source.count, pos: 0)
            while true {
                let produced = try buffer.withUnsafeMutableBytes { destination -> Int in
                    var outBuffer = ZSTD_outBuffer(dst: destination.baseAddress, size: destination.count, pos: 0)
                    remaining = ZSTD_decompressStream(stream, &outBuffer, &inBuffer)
                    guard ZSTD_isError(remaining) == 0 else { throw FlashcardImportError.damagedPackage }
                    return outBuffer.pos
                }
                output.append(contentsOf: buffer[0..<produced])
                guard output.count <= limit else { throw FlashcardImportError.packageTooLarge }
                // Done once all input is read and the decoder had room to spare.
                if inBuffer.pos >= inBuffer.size && produced < buffer.count { break }
            }
        }
        guard remaining == 0 else { throw FlashcardImportError.damagedPackage }
        return output
    }
}
