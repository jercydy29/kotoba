import Foundation

// MARK: - Data Models

struct ConjugationTable {
    let sections: [ConjugationSection]
}

struct ConjugationSection {
    let title: String
    let forms: [ConjugationForm]
}

struct ConjugationForm {
    let label: String
    let value: String
    let alternateValue: String?

    init(label: String, value: String, alternateValue: String? = nil) {
        self.label = label
        self.value = value
        self.alternateValue = alternateValue
    }
}

// MARK: - Verb Type Detection

private enum ConjugatableType {
    case godanVerb
    case ichidanVerb
    case suruVerb
    case kuruVerb
    case iAdjective
    case naAdjective
}

// MARK: - Engine

struct ConjugationEngine {

    static func conjugate(word: String, reading: String, partsOfSpeech: [String]) -> ConjugationTable? {
        guard let type = detectType(partsOfSpeech) else { return nil }

        switch type {
        case .godanVerb:
            return conjugateGodanVerb(word: word, reading: reading)
        case .ichidanVerb:
            return conjugateIchidanVerb(word: word, reading: reading)
        case .suruVerb:
            return conjugateSuruVerb(word: word, reading: reading)
        case .kuruVerb:
            return conjugateKuruVerb(word: word, reading: reading)
        case .iAdjective:
            return conjugateIAdjective(word: word)
        case .naAdjective:
            return conjugateNaAdjective(word: word)
        }
    }

    // MARK: - Type Detection

    private static func detectType(_ partsOfSpeech: [String]) -> ConjugatableType? {
        let normalizedParts = partsOfSpeech.map { $0.lowercased() }
        let joined = normalizedParts.joined(separator: " ")

        func containsPOS(_ patterns: [String]) -> Bool {
            normalizedParts.contains { part in
                patterns.contains { pattern in part.contains(pattern) }
            }
        }

        if joined.contains("suru verb") || joined.contains("suru") && joined.contains("verb") {
            return .suruVerb
        }
        if joined.contains("kuru verb") || joined.contains("kuru") && joined.contains("verb") {
            return .kuruVerb
        }
        if joined.contains("godan verb") || joined.contains("godan") {
            return .godanVerb
        }
        if joined.contains("ichidan verb") || joined.contains("ichidan") {
            return .ichidanVerb
        }
        if containsPOS([
            "na-adjective",
            "na-adj",
            "adjectival noun",
            "adjectival nouns",
            "quasi-adjective",
            "quasi-adjectives",
            "keiyodoshi"
        ]) {
            return .naAdjective
        }
        if containsPOS([
            "i-adjective",
            "i-adj",
            "adjective (keiyoushi)",
            "keiyoushi"
        ]) {
            return .iAdjective
        }

        return nil
    }

    // MARK: - Godan Verb Conjugation

    /// Maps the final kana of a godan verb stem to its vowel-row variants.
    /// Order: [a-row, i-row, u-row (dictionary), e-row, o-row]
    private static let godanMap: [Character: [Character]] = [
        "う": ["わ", "い", "う", "え", "お"],
        "く": ["か", "き", "く", "け", "こ"],
        "ぐ": ["が", "ぎ", "ぐ", "げ", "ご"],
        "す": ["さ", "し", "す", "せ", "そ"],
        "つ": ["た", "ち", "つ", "て", "と"],
        "ぬ": ["な", "に", "ぬ", "ね", "の"],
        "ぶ": ["ば", "び", "ぶ", "べ", "ぼ"],
        "む": ["ま", "み", "む", "め", "も"],
        "る": ["ら", "り", "る", "れ", "ろ"],
    ]

    /// Returns the -te/-ta suffix pair based on the final kana.
    private static func teSuffix(for lastKana: Character) -> (te: String, ta: String) {
        switch lastKana {
        case "う", "つ", "る": return ("って", "った")
        case "く": return ("いて", "いた")
        case "ぐ": return ("いで", "いだ")
        case "す": return ("して", "した")
        case "ぬ", "ぶ", "む": return ("んで", "んだ")
        default: return ("て", "た")
        }
    }

    private static func conjugateGodanVerb(word: String, reading: String) -> ConjugationTable {
        let stem = String(word.dropLast())
        let readingStem = String(reading.dropLast())
        let lastKana = reading.last!

        guard let rows = godanMap[lastKana] else {
            return ConjugationTable(sections: [])
        }

        let aRow = rows[0]
        let iRow = rows[1]
        let eRow = rows[3]
        let oRow = rows[4]

        // Special case: 行く
        let isIku = (word == "行く" || reading == "いく")
        let teForm = isIku ? (te: "って", ta: "った") : teSuffix(for: lastKana)

        // The word stem uses the kanji part; the reading stem uses kana.
        // For conjugations, we replace the last character of the word with the conjugated kana.

        // Helper to build form: stem + suffix
        func form(_ suffix: String) -> String {
            return stem + suffix
        }

        func readingForm(_ suffix: String) -> String {
            return readingStem + suffix
        }

        // Positive section
        let positive = ConjugationSection(title: "Positive", forms: [
            ConjugationForm(label: "Present:", value: word),
            ConjugationForm(label: "Past:", value: form(String(teForm.ta))),
            ConjugationForm(label: "-te:", value: form(String(teForm.te))),
            ConjugationForm(label: "-eba:", value: form(String(eRow) + "ば")),
            ConjugationForm(label: "-tara:", value: form(String(teForm.ta) + "ら")),
            ConjugationForm(label: "Potential:", value: form(String(eRow) + "る")),
            ConjugationForm(label: "Passive:", value: form(String(aRow) + "れる")),
            ConjugationForm(label: "Causative:", value: form(String(aRow) + "せる")),
            ConjugationForm(label: "Imperative:", value: form(String(eRow))),
            ConjugationForm(label: "Volitional:", value: form(String(oRow) + "う")),
        ])

        // Negative section
        let negative = ConjugationSection(title: "Negative", forms: [
            ConjugationForm(label: "Present:", value: form(String(aRow) + "ない")),
            ConjugationForm(label: "Past:", value: form(String(aRow) + "なかった")),
            ConjugationForm(label: "-te:", value: form(String(aRow) + "ないで")),
            ConjugationForm(label: "-eba:", value: form(String(aRow) + "なければ")),
            ConjugationForm(label: "-tara:", value: form(String(aRow) + "なかったら")),
            ConjugationForm(label: "Potential:", value: form(String(eRow) + "ない")),
            ConjugationForm(label: "Passive:", value: form(String(aRow) + "れない")),
            ConjugationForm(label: "Causative:", value: form(String(aRow) + "せない")),
            ConjugationForm(label: "Imperative:", value: form(String(aRow) + "ないで")),
        ])

        // Masu (polite positive) section
        let masu = ConjugationSection(title: "Masu", forms: [
            ConjugationForm(label: "Present:", value: form(String(iRow) + "ます")),
            ConjugationForm(label: "Past:", value: form(String(iRow) + "ました")),
            ConjugationForm(label: "-te:", value: form(String(iRow) + "まして")),
            ConjugationForm(label: "-eba:", value: form(String(iRow) + "ますれば")),
            ConjugationForm(label: "-tara:", value: form(String(iRow) + "ましたら")),
            ConjugationForm(label: "Potential:", value: form(String(eRow) + "ます")),
            ConjugationForm(label: "Passive:", value: form(String(aRow) + "れます")),
            ConjugationForm(label: "Causative:", value: form(String(aRow) + "せます")),
            ConjugationForm(label: "Imperative:", value: form(String(iRow) + "なさい")),
            ConjugationForm(label: "Volitional:", value: form(String(iRow) + "ましょう")),
        ])

        // Masu negative (polite negative) section
        let masuNeg = ConjugationSection(title: "Masu negative", forms: [
            ConjugationForm(label: "Present:", value: form(String(iRow) + "ません")),
            ConjugationForm(label: "Past:", value: form(String(iRow) + "ませんでした")),
            ConjugationForm(label: "-te:", value: form(String(iRow) + "ませんで")),
            ConjugationForm(label: "-eba:", value: form(String(iRow) + "ませんなら")),
            ConjugationForm(label: "-tara:", value: form(String(iRow) + "ませんでしたら")),
            ConjugationForm(label: "Potential:", value: form(String(eRow) + "ません")),
            ConjugationForm(label: "Passive:", value: form(String(aRow) + "れません")),
            ConjugationForm(label: "Causative:", value: form(String(aRow) + "せません")),
        ])

        return ConjugationTable(sections: [positive, negative, masu, masuNeg])
    }

    // MARK: - Ichidan Verb Conjugation

    private static func conjugateIchidanVerb(word: String, reading: String) -> ConjugationTable {
        let stem = String(word.dropLast())

        let positive = ConjugationSection(title: "Positive", forms: [
            ConjugationForm(label: "Present:", value: word),
            ConjugationForm(label: "Past:", value: stem + "た"),
            ConjugationForm(label: "-te:", value: stem + "て"),
            ConjugationForm(label: "-eba:", value: stem + "れば"),
            ConjugationForm(label: "-tara:", value: stem + "たら"),
            ConjugationForm(label: "Potential:", value: stem + "られる", alternateValue: stem + "れる"),
            ConjugationForm(label: "Passive:", value: stem + "られる"),
            ConjugationForm(label: "Causative:", value: stem + "させる"),
            ConjugationForm(label: "Imperative:", value: stem + "ろ", alternateValue: stem + "よ"),
            ConjugationForm(label: "Volitional:", value: stem + "よう"),
        ])

        let negative = ConjugationSection(title: "Negative", forms: [
            ConjugationForm(label: "Present:", value: stem + "ない"),
            ConjugationForm(label: "Past:", value: stem + "なかった"),
            ConjugationForm(label: "-te:", value: stem + "ないで"),
            ConjugationForm(label: "-eba:", value: stem + "なければ"),
            ConjugationForm(label: "-tara:", value: stem + "なかったら"),
            ConjugationForm(label: "Potential:", value: stem + "られない", alternateValue: stem + "れない"),
            ConjugationForm(label: "Passive:", value: stem + "られない"),
            ConjugationForm(label: "Causative:", value: stem + "させない"),
            ConjugationForm(label: "Imperative:", value: stem + "ないで"),
        ])

        let masu = ConjugationSection(title: "Masu", forms: [
            ConjugationForm(label: "Present:", value: stem + "ます"),
            ConjugationForm(label: "Past:", value: stem + "ました"),
            ConjugationForm(label: "-te:", value: stem + "まして"),
            ConjugationForm(label: "-eba:", value: stem + "ますれば"),
            ConjugationForm(label: "-tara:", value: stem + "ましたら"),
            ConjugationForm(label: "Potential:", value: stem + "られます", alternateValue: stem + "れます"),
            ConjugationForm(label: "Passive:", value: stem + "られます"),
            ConjugationForm(label: "Causative:", value: stem + "させます"),
            ConjugationForm(label: "Imperative:", value: stem + "なさい"),
            ConjugationForm(label: "Volitional:", value: stem + "ましょう"),
        ])

        let masuNeg = ConjugationSection(title: "Masu negative", forms: [
            ConjugationForm(label: "Present:", value: stem + "ません"),
            ConjugationForm(label: "Past:", value: stem + "ませんでした"),
            ConjugationForm(label: "-te:", value: stem + "ませんで"),
            ConjugationForm(label: "-eba:", value: stem + "ませんなら"),
            ConjugationForm(label: "-tara:", value: stem + "ませんでしたら"),
            ConjugationForm(label: "Potential:", value: stem + "られません", alternateValue: stem + "れません"),
            ConjugationForm(label: "Passive:", value: stem + "られません"),
            ConjugationForm(label: "Causative:", value: stem + "させません"),
        ])

        return ConjugationTable(sections: [positive, negative, masu, masuNeg])
    }

    // MARK: - Suru Verb Conjugation

    private static func conjugateSuruVerb(word: String, reading: String) -> ConjugationTable {
        let prefix = suruVerbPrefix(word: word, reading: reading)

        func form(_ suffix: String) -> String {
            prefix + suffix
        }

        let positive = ConjugationSection(title: "Positive", forms: [
            ConjugationForm(label: "Present:", value: form("する")),
            ConjugationForm(label: "Past:", value: form("した")),
            ConjugationForm(label: "-te:", value: form("して")),
            ConjugationForm(label: "-eba:", value: form("すれば")),
            ConjugationForm(label: "-tara:", value: form("したら")),
            ConjugationForm(label: "Potential:", value: form("できる")),
            ConjugationForm(label: "Passive:", value: form("される")),
            ConjugationForm(label: "Causative:", value: form("させる")),
            ConjugationForm(label: "Imperative:", value: form("しろ"), alternateValue: form("せよ")),
            ConjugationForm(label: "Volitional:", value: form("しよう")),
        ])

        let negative = ConjugationSection(title: "Negative", forms: [
            ConjugationForm(label: "Present:", value: form("しない")),
            ConjugationForm(label: "Past:", value: form("しなかった")),
            ConjugationForm(label: "-te:", value: form("しないで")),
            ConjugationForm(label: "-eba:", value: form("しなければ")),
            ConjugationForm(label: "-tara:", value: form("しなかったら")),
            ConjugationForm(label: "Potential:", value: form("できない")),
            ConjugationForm(label: "Passive:", value: form("されない")),
            ConjugationForm(label: "Causative:", value: form("させない")),
            ConjugationForm(label: "Imperative:", value: form("しないで")),
        ])

        let masu = ConjugationSection(title: "Masu", forms: [
            ConjugationForm(label: "Present:", value: form("します")),
            ConjugationForm(label: "Past:", value: form("しました")),
            ConjugationForm(label: "-te:", value: form("しまして")),
            ConjugationForm(label: "-eba:", value: form("しますれば")),
            ConjugationForm(label: "-tara:", value: form("しましたら")),
            ConjugationForm(label: "Potential:", value: form("できます")),
            ConjugationForm(label: "Passive:", value: form("されます")),
            ConjugationForm(label: "Causative:", value: form("させます")),
            ConjugationForm(label: "Imperative:", value: form("しなさい")),
            ConjugationForm(label: "Volitional:", value: form("しましょう")),
        ])

        let masuNeg = ConjugationSection(title: "Masu negative", forms: [
            ConjugationForm(label: "Present:", value: form("しません")),
            ConjugationForm(label: "Past:", value: form("しませんでした")),
            ConjugationForm(label: "-te:", value: form("しませんで")),
            ConjugationForm(label: "-eba:", value: form("しませんなら")),
            ConjugationForm(label: "-tara:", value: form("しませんでしたら")),
            ConjugationForm(label: "Potential:", value: form("できません")),
            ConjugationForm(label: "Passive:", value: form("されません")),
            ConjugationForm(label: "Causative:", value: form("させません")),
        ])

        return ConjugationTable(sections: [positive, negative, masu, masuNeg])
    }

    private static func suruVerbPrefix(word: String, reading: String) -> String {
        if word.hasSuffix("する"), word.count > 2 {
            return String(word.dropLast(2))
        }

        if word.hasSuffix("為る"), word.count > 2 {
            return String(word.dropLast(2))
        }

        let bareSuruWords = ["する", "為る"]
        if bareSuruWords.contains(word) || reading == "する" {
            return ""
        }

        return word
    }

    // MARK: - Kuru Verb Conjugation

    private static func conjugateKuruVerb(word: String, reading: String) -> ConjugationTable {
        // 来る has kanji stem 来 with reading changes: く→き/こ
        let kanjiStem = word.hasSuffix("る") ? String(word.dropLast()) : "来"

        let positive = ConjugationSection(title: "Positive", forms: [
            ConjugationForm(label: "Present:", value: kanjiStem + "る"),
            ConjugationForm(label: "Past:", value: kanjiStem + "た"),
            ConjugationForm(label: "-te:", value: kanjiStem + "て"),
            ConjugationForm(label: "-eba:", value: kanjiStem + "れば"),
            ConjugationForm(label: "-tara:", value: kanjiStem + "たら"),
            ConjugationForm(label: "Potential:", value: kanjiStem + "られる", alternateValue: kanjiStem + "れる"),
            ConjugationForm(label: "Passive:", value: kanjiStem + "られる"),
            ConjugationForm(label: "Causative:", value: kanjiStem + "させる"),
            ConjugationForm(label: "Imperative:", value: kanjiStem + "い"),
            ConjugationForm(label: "Volitional:", value: kanjiStem + "よう"),
        ])

        let negative = ConjugationSection(title: "Negative", forms: [
            ConjugationForm(label: "Present:", value: kanjiStem + "ない"),
            ConjugationForm(label: "Past:", value: kanjiStem + "なかった"),
            ConjugationForm(label: "-te:", value: kanjiStem + "ないで"),
            ConjugationForm(label: "-eba:", value: kanjiStem + "なければ"),
            ConjugationForm(label: "-tara:", value: kanjiStem + "なかったら"),
            ConjugationForm(label: "Potential:", value: kanjiStem + "られない", alternateValue: kanjiStem + "れない"),
            ConjugationForm(label: "Passive:", value: kanjiStem + "られない"),
            ConjugationForm(label: "Causative:", value: kanjiStem + "させない"),
            ConjugationForm(label: "Imperative:", value: kanjiStem + "ないで"),
        ])

        let masu = ConjugationSection(title: "Masu", forms: [
            ConjugationForm(label: "Present:", value: kanjiStem + "ます"),
            ConjugationForm(label: "Past:", value: kanjiStem + "ました"),
            ConjugationForm(label: "-te:", value: kanjiStem + "まして"),
            ConjugationForm(label: "-eba:", value: kanjiStem + "ますれば"),
            ConjugationForm(label: "-tara:", value: kanjiStem + "ましたら"),
            ConjugationForm(label: "Potential:", value: kanjiStem + "られます", alternateValue: kanjiStem + "れます"),
            ConjugationForm(label: "Passive:", value: kanjiStem + "られます"),
            ConjugationForm(label: "Causative:", value: kanjiStem + "させます"),
            ConjugationForm(label: "Imperative:", value: kanjiStem + "なさい"),
            ConjugationForm(label: "Volitional:", value: kanjiStem + "ましょう"),
        ])

        let masuNeg = ConjugationSection(title: "Masu negative", forms: [
            ConjugationForm(label: "Present:", value: kanjiStem + "ません"),
            ConjugationForm(label: "Past:", value: kanjiStem + "ませんでした"),
            ConjugationForm(label: "-te:", value: kanjiStem + "ませんで"),
            ConjugationForm(label: "-eba:", value: kanjiStem + "ませんなら"),
            ConjugationForm(label: "-tara:", value: kanjiStem + "ませんでしたら"),
            ConjugationForm(label: "Potential:", value: kanjiStem + "られません", alternateValue: kanjiStem + "れません"),
            ConjugationForm(label: "Passive:", value: kanjiStem + "られません"),
            ConjugationForm(label: "Causative:", value: kanjiStem + "させません"),
        ])

        return ConjugationTable(sections: [positive, negative, masu, masuNeg])
    }

    // MARK: - I-Adjective Conjugation

    private static func conjugateIAdjective(word: String) -> ConjugationTable {
        // Drop trailing い to get stem (e.g. 高い → 高)
        let stem = String(word.dropLast())

        let section = ConjugationSection(title: "Forms", forms: [
            ConjugationForm(label: "Present:", value: word),
            ConjugationForm(label: "Past:", value: stem + "かった"),
            ConjugationForm(label: "Negative:", value: stem + "くない"),
            ConjugationForm(label: "Past negative:", value: stem + "くなかった"),
            ConjugationForm(label: "-te:", value: stem + "くて"),
            ConjugationForm(label: "Adverb:", value: stem + "く"),
        ])

        return ConjugationTable(sections: [section])
    }

    // MARK: - Na-Adjective Conjugation

    private static func conjugateNaAdjective(word: String) -> ConjugationTable {
        let positive = ConjugationSection(title: "Positive", forms: [
            ConjugationForm(label: "Present:", value: word + "な", alternateValue: word + "だ"),
            ConjugationForm(label: "Past:", value: word + "だった"),
            ConjugationForm(label: "-te:", value: word + "で"),
            ConjugationForm(label: "-eba conditional:", value: word + "であれば"),
            ConjugationForm(label: "-tara conditional:", value: word + "だったら"),
            ConjugationForm(label: "Presumptive:", value: word + "だろう"),
        ])

        let negative = ConjugationSection(title: "Negative", forms: [
            ConjugationForm(label: "Present:", value: word + "ではない", alternateValue: word + "じゃない"),
            ConjugationForm(label: "Past:", value: word + "ではなかった", alternateValue: word + "じゃなかった"),
            ConjugationForm(label: "-te:", value: word + "ではなくて"),
            ConjugationForm(label: "-eba conditional:", value: word + "ではなければ"),
            ConjugationForm(label: "-tara conditional:", value: word + "ではなかったら"),
        ])

        return ConjugationTable(sections: [positive, negative])
    }
}
