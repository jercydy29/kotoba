import Foundation

// MARK: - Jisho API Response Models

struct JishoResponse: Codable {
    let meta: JishoMeta
    let data: [JishoEntry]
}

struct JishoMeta: Codable {
    let status: Int
}

struct JishoEntry: Codable {
    let slug: String
    let isCommon: Bool?
    let tags: [String]
    let jlpt: [String]
    let japanese: [JishoJapanese]
    let senses: [JishoSense]

    enum CodingKeys: String, CodingKey {
        case slug, tags, jlpt, japanese, senses
        case isCommon = "is_common"
    }
}

struct JishoJapanese: Codable {
    let word: String?
    let reading: String?
}

struct JishoSense: Codable {
    let englishDefinitions: [String]
    let partsOfSpeech: [String]
    let seeAlso: [String]
    let info: [String]

    enum CodingKeys: String, CodingKey {
        case info
        case englishDefinitions = "english_definitions"
        case partsOfSpeech = "parts_of_speech"
        case seeAlso = "see_also"
    }
}

// MARK: - App Model

struct JishoWord: Codable {
    let slug: String
    let word: String
    let reading: String
    let isCommon: Bool
    let jlptLevel: String?
    let senses: [Sense]
    let relatedWords: [String]

    struct Sense: Codable {
        let definitions: [String]
        let partsOfSpeech: [String]
    }
}

// MARK: - Error

enum JishoError: Error {
    case emptyQuery
    case notFound
    case networkError
    case cancelled
}

// MARK: - Service

actor JishoService {
    static let shared = JishoService()

    private let cacheKey = "jishoCacheV1"
    private let cacheOrderKey = "jishoCacheOrderV1"
    private let maxCacheSize = 200
    private var currentTask: Task<Result<JishoWord, JishoError>, Never>?

    func lookup(_ searchWord: String) async -> Result<JishoWord, JishoError> {
        currentTask?.cancel()

        let trimmed = searchWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyQuery) }

        if let cached = loadFromCache(trimmed) {
            return .success(cached)
        }

        let task = Task<Result<JishoWord, JishoError>, Never> {
            do {
                let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
                guard let url = URL(string: "https://jisho.org/api/v1/search/words?keyword=\(encoded)") else {
                    return .failure(.networkError)
                }
                let (data, _) = try await URLSession.shared.data(from: url)
                try Task.checkCancellation()
                let response = try JSONDecoder().decode(JishoResponse.self, from: data)

                guard response.meta.status == 200 else {
                    return .failure(.networkError)
                }
                guard let entry = response.data.first else {
                    return .failure(.notFound)
                }

                return .success(mapEntry(entry))
            } catch is CancellationError {
                return .failure(.cancelled)
            } catch {
                return .failure(.networkError)
            }
        }
        currentTask = task

        let result = await task.value

        if case .success(let word) = result {
            saveToCache(trimmed, word: word)
        }

        return result
    }

    private func mapEntry(_ entry: JishoEntry) -> JishoWord {
        let primary = entry.japanese.first
        let allSeeAlso = Array(Set(entry.senses.flatMap { $0.seeAlso }))

        return JishoWord(
            slug: entry.slug,
            word: primary?.word ?? primary?.reading ?? "",
            reading: primary?.reading ?? "",
            isCommon: entry.isCommon ?? false,
            jlptLevel: entry.jlpt.first?.replacingOccurrences(of: "jlpt-", with: "").uppercased(),
            senses: entry.senses.map { sense in
                JishoWord.Sense(
                    definitions: sense.englishDefinitions,
                    partsOfSpeech: sense.partsOfSpeech
                )
            },
            relatedWords: Array(allSeeAlso.prefix(4))
        )
    }

    // MARK: - Bounded Cache (FIFO eviction with ordered key tracking)

    private func loadFromCache(_ key: String) -> JishoWord? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let cache = try? JSONDecoder().decode([String: JishoWord].self, from: data) else {
            return nil
        }
        return cache[key]
    }

    private func saveToCache(_ key: String, word: JishoWord) {
        var cache: [String: JishoWord]
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let existing = try? JSONDecoder().decode([String: JishoWord].self, from: data) {
            cache = existing
        } else {
            cache = [:]
        }

        var order = UserDefaults.standard.stringArray(forKey: cacheOrderKey) ?? []

        // Remove existing key from order if re-adding
        order.removeAll { $0 == key }

        cache[key] = word
        order.append(key)

        // Evict oldest entries if over limit
        while order.count > maxCacheSize {
            let oldest = order.removeFirst()
            cache.removeValue(forKey: oldest)
        }

        if let encoded = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
        UserDefaults.standard.set(order, forKey: cacheOrderKey)
    }
}
