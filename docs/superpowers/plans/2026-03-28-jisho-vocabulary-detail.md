# Jisho Vocabulary Detail Popup — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tapping a vocabulary word fetches its details from Jisho and shows a rich popup with definitions, JLPT level, related words, and a Jisho link.

**Architecture:** New `JishoService` actor handles API calls and bounded caching with ordered eviction. New `WordDetailView` sheet displays the results. `ContentView` adds a tap gesture on vocabulary rows to trigger the flow.

**Tech Stack:** Swift, SwiftUI, URLSession, Codable, UserDefaults

**Spec:** `docs/superpowers/specs/2026-03-28-jisho-vocabulary-detail-design.md`

**Important:** New `.swift` files must be added to the Xcode project via `project.pbxproj`. Each task that creates a file includes a step to register it.

---

## File Structure

| File | Action | Responsibility |
|------|--------|---------------|
| `AudioTranscriber/JishoService.swift` | Create | API client, response models, bounded cache |
| `AudioTranscriber/WordDetailView.swift` | Create | Detail popup sheet UI |
| `AudioTranscriber/ContentView.swift` | Modify | Tap gesture on vocab rows, sheet presentation |

---

### Task 1: JishoService — Models & API Client

**Files:**
- Create: `AudioTranscriber/JishoService.swift`

- [ ] **Step 1: Create the full JishoService.swift file**

Create `AudioTranscriber/JishoService.swift` with all models, service, and cache:

```swift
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
```

- [ ] **Step 2: Add JishoService.swift to the Xcode project**

Run a script to add the new file to `project.pbxproj`, or open Xcode and add it manually. Alternatively, use `ruby` with `xcodeproj` gem or add the file reference by modifying `project.pbxproj` directly.

Simplest approach — use the existing project structure as a template: find how `TranslationService.swift` is referenced in `project.pbxproj` and add `JishoService.swift` the same way with new UUIDs.

- [ ] **Step 3: Verify it compiles**

Run: `xcodebuild -project AudioTranscriber.xcodeproj -scheme AudioTranscriber -sdk iphoneos -configuration Release archive CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES 2>&1 | tail -5`
Expected: `** ARCHIVE SUCCEEDED **`

- [ ] **Step 4: Commit**

```bash
git add AudioTranscriber/JishoService.swift AudioTranscriber.xcodeproj/project.pbxproj
git commit -m "feat: add JishoService with API client and bounded cache"
```

---

### Task 2: WordDetailView — Popup Sheet UI

**Files:**
- Create: `AudioTranscriber/WordDetailView.swift`

- [ ] **Step 1: Create the full WordDetailView.swift file**

```swift
import SwiftUI

struct WordDetailView: View {
    let initialWord: String
    let initialReading: String

    @StateObject private var favorites = FavoritesStore.shared
    @State private var jishoWord: JishoWord?
    @State private var viewState: ViewState = .loading
    @State private var currentSearchWord: String = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    enum ViewState {
        case loading
        case loaded
        case notFound
        case error
    }

    var body: some View {
        NavigationView {
            Group {
                switch viewState {
                case .loading:
                    loadingView
                case .loaded:
                    if let word = jishoWord {
                        detailContent(word)
                    }
                case .notFound:
                    notFoundView
                case .error:
                    errorView
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            currentSearchWord = initialWord
            fetchWord(initialWord)
        }
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)
            Text("Looking up \(currentSearchWord)...")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var notFoundView: some View {
        VStack(spacing: 12) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Word not found in Jisho")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
            Text(currentSearchWord)
                .font(.system(size: 14))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 40))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Couldn't reach Jisho")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.secondary)
            Button("Retry") {
                fetchWord(currentSearchWord)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.vermillion, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Detail Content

    private func detailContent(_ word: JishoWord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection(word)
                Divider().opacity(0.2)
                definitionsSection(word)

                if !word.relatedWords.isEmpty {
                    Divider().opacity(0.2)
                    relatedWordsSection(word)
                }

                Divider().opacity(0.2)
                footerSection(word)
            }
            .padding(20)
        }
    }

    // MARK: - Header

    private func headerSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(word.word)
                    .font(.system(size: 28, weight: .bold))

                if !word.reading.isEmpty && word.reading != word.word {
                    Text(word.reading)
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    let meaning = word.senses.first?.definitions.first ?? ""
                    favorites.toggleWord(word: word.word, reading: word.reading, meaning: meaning)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: favorites.isWordSaved(word: word.word, reading: word.reading) ? "heart.fill" : "heart")
                        .font(.system(size: 20))
                        .foregroundColor(favorites.isWordSaved(word: word.word, reading: word.reading) ? .vermillion : .secondary.opacity(0.5))
                }
            }

            HStack(spacing: 8) {
                if let jlpt = word.jlptLevel {
                    tagBadge(jlpt, color: .vermillion)
                }

                if let pos = word.senses.first?.partsOfSpeech.first {
                    tagBadge(pos, color: .secondary)
                }

                if word.isCommon {
                    tagBadge("Common", color: .jade)
                }
            }
        }
    }

    private func tagBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Definitions

    private func definitionsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Definitions")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)

            ForEach(Array(word.senses.enumerated()), id: \.offset) { index, sense in
                VStack(alignment: .leading, spacing: 4) {
                    if !sense.partsOfSpeech.isEmpty {
                        Text(sense.partsOfSpeech.joined(separator: ", "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.7))
                    }

                    Text("\(circledNumber(index + 1))  \(sense.definitions.joined(separator: "; "))")
                        .font(.system(size: 15))
                        .foregroundColor(.primary)
                }
            }
        }
    }

    private func circledNumber(_ n: Int) -> String {
        let circled = ["①","②","③","④","⑤","⑥","⑦","⑧","⑨","⑩"]
        return n <= circled.count ? circled[n - 1] : "\(n)."
    }

    // MARK: - Related Words

    private func relatedWordsSection(_ word: JishoWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Related Words")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.secondary)

            FlowLayout(spacing: 8) {
                ForEach(word.relatedWords, id: \.self) { related in
                    Button {
                        currentSearchWord = related
                        fetchWord(related)
                    } label: {
                        Text(related)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.vermillion)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.vermillion.opacity(0.1), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Footer

    private func footerSection(_ word: JishoWord) -> some View {
        let slug = word.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word.slug
        return HStack {
            Spacer()
            if let url = URL(string: "https://jisho.org/word/\(slug)") {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Text("Open in Jisho")
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(.vermillion)
                }
            }
            Spacer()
        }
    }

    // MARK: - Fetch

    private func fetchWord(_ searchWord: String) {
        viewState = .loading
        jishoWord = nil
        Task {
            let result = await JishoService.shared.lookup(searchWord)
            await MainActor.run {
                switch result {
                case .success(let word):
                    jishoWord = word
                    viewState = .loaded
                case .failure(let error):
                    switch error {
                    case .notFound:
                        viewState = .notFound
                    case .cancelled:
                        break
                    default:
                        viewState = .error
                    }
                }
            }
        }
    }
}
```

- [ ] **Step 2: Add WordDetailView.swift to the Xcode project**

Same approach as Task 1 Step 2 — add the file reference to `project.pbxproj`.

- [ ] **Step 3: Verify it compiles**

Run: `xcodebuild -project AudioTranscriber.xcodeproj -scheme AudioTranscriber -sdk iphoneos -configuration Release archive CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES 2>&1 | tail -5`
Expected: `** ARCHIVE SUCCEEDED **`

- [ ] **Step 4: Commit**

```bash
git add AudioTranscriber/WordDetailView.swift AudioTranscriber.xcodeproj/project.pbxproj
git commit -m "feat: add WordDetailView popup for Jisho vocabulary details"
```

---

### Task 3: Wire Up Vocabulary Row Tap in ContentView

**Files:**
- Modify: `AudioTranscriber/ContentView.swift`

- [ ] **Step 1: Add state variables for word detail sheet**

Add after the existing `@State private var showPaywall = false` line (~line 40):

```swift
@State private var selectedVocabWord: String?
@State private var selectedVocabReading: String?
@State private var showWordDetail = false
```

- [ ] **Step 2: Add tap gesture to vocabularyRow**

In the `vocabularyRow` function (~line 600), wrap the word/reading/meaning text views in their own `HStack` with a tap gesture, keeping the heart button separate. The full replacement for the function's return value:

```swift
return HStack(alignment: .firstTextBaseline, spacing: 0) {
    // Tappable word area
    HStack(alignment: .firstTextBaseline, spacing: 0) {
        Text(parsed.word)
            .font(.custom("FiraCode-Bold", size: 16))
            .foregroundColor(.primary)

        if !parsed.reading.isEmpty {
            Text("  \(parsed.reading)")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
        }

        Spacer()

        if !parsed.meaning.isEmpty {
            Text(parsed.meaning)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.vermillion.opacity(0.8))
                .multilineTextAlignment(.trailing)
        }
    }
    .contentShape(Rectangle())
    .onTapGesture {
        selectedVocabWord = parsed.word
        selectedVocabReading = parsed.reading
        showWordDetail = true
    }

    // Heart button — preserve existing code exactly
    Button {
        guard isSubscribed else {
            showPaywall = true
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
            favorites.toggleWord(word: parsed.word, reading: parsed.reading, meaning: parsed.meaning)
            heartScale[heartKey] = 1.3
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                heartScale[heartKey] = 1.0
            }
        }
    } label: {
        Image(systemName: favorites.isWordSaved(word: parsed.word, reading: parsed.reading) ? "heart.fill" : "heart")
            .font(.system(size: 12))
            .foregroundColor(favorites.isWordSaved(word: parsed.word, reading: parsed.reading) ? .vermillion : .secondary.opacity(0.5))
            .scaleEffect(heartScale[heartKey] ?? 1.0)
    }
    .padding(.leading, 8)
}
```

- [ ] **Step 3: Add sheet modifier for WordDetailView**

Add after the existing `.fullScreenCover(isPresented: $showPaywall)` modifier (~line 123):

```swift
.sheet(isPresented: $showWordDetail) {
    if let word = selectedVocabWord, let reading = selectedVocabReading {
        WordDetailView(initialWord: word, initialReading: reading)
    }
}
```

- [ ] **Step 4: Verify it compiles**

Run: `xcodebuild -project AudioTranscriber.xcodeproj -scheme AudioTranscriber -sdk iphoneos -configuration Release archive CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES 2>&1 | tail -5`
Expected: `** ARCHIVE SUCCEEDED **`

- [ ] **Step 5: Build and export IPA**

```bash
xcodebuild -exportArchive -archivePath build/AudioTranscriber.xcarchive -exportOptionsPlist build/ExportOptions.plist -exportPath build/IPA
```
Expected: `** EXPORT SUCCEEDED **`

- [ ] **Step 6: Commit**

```bash
git add AudioTranscriber/ContentView.swift
git commit -m "feat: add tap-to-lookup on vocabulary words with Jisho detail sheet"
```
