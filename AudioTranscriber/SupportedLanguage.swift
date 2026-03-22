import Foundation

enum SupportedLanguage: String, CaseIterable, Identifiable {
    case english = "en-US"
    case spanish = "es-ES"
    case french = "fr-FR"
    case german = "de-DE"
    case portuguese = "pt-BR"
    case italian = "it-IT"
    case korean = "ko-KR"
    case chinese = "zh-CN"
    case thai = "th-TH"
    case vietnamese = "vi-VN"
    case indonesian = "id-ID"
    case hindi = "hi-IN"
    case arabic = "ar-SA"
    case russian = "ru-RU"
    case khmer = "km-KH"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .english: return "English"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        case .portuguese: return "Portuguese"
        case .italian: return "Italian"
        case .korean: return "Korean"
        case .chinese: return "Chinese"
        case .thai: return "Thai"
        case .vietnamese: return "Vietnamese"
        case .indonesian: return "Indonesian"
        case .hindi: return "Hindi"
        case .arabic: return "Arabic"
        case .russian: return "Russian"
        case .khmer: return "Khmer"
        }
    }

    var flag: String {
        switch self {
        case .english: return "🇺🇸"
        case .spanish: return "🇪🇸"
        case .french: return "🇫🇷"
        case .german: return "🇩🇪"
        case .portuguese: return "🇧🇷"
        case .italian: return "🇮🇹"
        case .korean: return "🇰🇷"
        case .chinese: return "🇨🇳"
        case .thai: return "🇹🇭"
        case .vietnamese: return "🇻🇳"
        case .indonesian: return "🇮🇩"
        case .hindi: return "🇮🇳"
        case .arabic: return "🇸🇦"
        case .russian: return "🇷🇺"
        case .khmer: return "🇰🇭"
        }
    }

    var shortCode: String {
        String(rawValue.prefix(2)).uppercased()
    }
}
