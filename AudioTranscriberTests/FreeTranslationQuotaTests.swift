import XCTest
@testable import AudioTranscriber

final class FreeTranslationQuotaTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()

        suiteName = "FreeTranslationQuotaTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)

        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        calendar = nil

        super.tearDown()
    }

    func testConsumeStopsAtLimitWithinSameDay() {
        let quota = makeQuota(limit: 2)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(quota.usesRemaining(on: today), 2)
        XCTAssertTrue(quota.consume(on: today))
        XCTAssertTrue(quota.consume(on: today))
        XCTAssertFalse(quota.consume(on: today))
        XCTAssertEqual(quota.count(on: today), 2)
        XCTAssertEqual(quota.usesRemaining(on: today), 0)
    }

    func testQuotaResetsOnNextCalendarDay() {
        let quota = makeQuota(limit: 2)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 23)
        let tomorrow = makeDate(year: 2026, month: 5, day: 19, hour: 0)

        XCTAssertTrue(quota.consume(on: today))
        XCTAssertTrue(quota.consume(on: today))
        XCTAssertFalse(quota.consume(on: today))

        XCTAssertEqual(quota.usesRemaining(on: tomorrow), 2)
        XCTAssertTrue(quota.consume(on: tomorrow))
        XCTAssertEqual(quota.count(on: tomorrow), 1)
    }

    func testOldCountWithoutDayMarkerStartsFresh() {
        let quota = makeQuota(limit: 5)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 12)
        defaults.set(5, forKey: "testTranslationCount")

        XCTAssertEqual(quota.usesRemaining(on: today), 5)
        XCTAssertEqual(defaults.integer(forKey: "testTranslationCount"), 0)
    }

    private func makeQuota(limit: Int) -> FreeTranslationQuota {
        FreeTranslationQuota(
            limit: limit,
            defaults: defaults,
            calendar: calendar,
            countKey: "testTranslationCount",
            dayKey: "testTranslationCountDay"
        )
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return calendar.date(from: components)!
    }
}

final class FeatureAccessGateTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()

        suiteName = "FeatureAccessGateTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)

        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        calendar = nil

        super.tearDown()
    }

    func testFreeUserTranslationGateConsumesUntilQuotaThenShowsPaywall() {
        let quota = makeQuota(limit: 2)
        let gate = FeatureAccessGate(isSubscribed: false)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(gate.consumeTranslationIfNeeded(consumeUsage: true, quota: quota, on: today), .allowed)
        XCTAssertEqual(quota.count(on: today), 1)

        XCTAssertEqual(gate.consumeTranslationIfNeeded(consumeUsage: true, quota: quota, on: today), .allowed)
        XCTAssertEqual(quota.count(on: today), 2)

        XCTAssertEqual(gate.consumeTranslationIfNeeded(consumeUsage: true, quota: quota, on: today), .paywall)
        XCTAssertEqual(quota.count(on: today), 2)
    }

    func testSubscribedTranslationGateBypassesQuota() {
        let quota = makeQuota(limit: 0)
        let gate = FeatureAccessGate(isSubscribed: true)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(gate.consumeTranslationIfNeeded(consumeUsage: true, quota: quota, on: today), .allowed)
        XCTAssertEqual(quota.count(on: today), 0)
    }

    func testNonConsumingTranslationGateDoesNotUseFreeQuota() {
        let quota = makeQuota(limit: 1)
        let gate = FeatureAccessGate(isSubscribed: false)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(gate.consumeTranslationIfNeeded(consumeUsage: false, quota: quota, on: today), .allowed)
        XCTAssertEqual(quota.count(on: today), 0)
    }

    func testProFeaturesRequireSubscription() {
        XCTAssertEqual(FeatureAccessGate(isSubscribed: false).proFeatureDecision(), .paywall)
        XCTAssertEqual(FeatureAccessGate(isSubscribed: true).proFeatureDecision(), .allowed)
    }

    func testCustomContextAllowsEmptyFreeInputButGatesNonEmptyInput() {
        let freeGate = FeatureAccessGate(isSubscribed: false)
        let subscribedGate = FeatureAccessGate(isSubscribed: true)

        XCTAssertEqual(freeGate.customContextDecision(for: ""), .allowed)
        XCTAssertEqual(freeGate.customContextDecision(for: "   \n"), .allowed)
        XCTAssertEqual(freeGate.customContextDecision(for: "translate like a coworker"), .paywall)
        XCTAssertEqual(subscribedGate.customContextDecision(for: "translate like a coworker"), .allowed)
    }

    private func makeQuota(limit: Int) -> FreeTranslationQuota {
        FreeTranslationQuota(
            limit: limit,
            defaults: defaults,
            calendar: calendar,
            countKey: "testGateTranslationCount",
            dayKey: "testGateTranslationCountDay"
        )
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        return calendar.date(from: components)!
    }
}

final class TranslationIdentityStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()

        suiteName = "TranslationIdentityStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil

        super.tearDown()
    }

    @MainActor
    func testRecentPhraseIdentityIncludesLanguageAndContext() {
        let store = RecentPhraseStore(defaults: defaults)

        store.add("gift", translatedText: "plain English", sourceLanguage: SupportedLanguage.english.rawValue)
        store.add("gift", translatedText: "plain German", sourceLanguage: SupportedLanguage.german.rawValue)
        store.add(
            "gift",
            translatedText: "easy English",
            sourceLanguage: SupportedLanguage.english.rawValue,
            contextTag: "Easy Japanese"
        )

        XCTAssertEqual(store.phrases.count, 2)

        let englishPhrase = store.phrases.first { $0.sourceLanguage == SupportedLanguage.english.rawValue }
        XCTAssertNotNil(englishPhrase)
        XCTAssertEqual(englishPhrase?.variants.count, 2)
        XCTAssertEqual(
            Set(englishPhrase?.variants.map(\.translatedText) ?? []),
            ["plain English", "easy English"]
        )
        XCTAssertEqual(englishPhrase?.currentContextTag, "Easy Japanese")
        XCTAssertEqual(englishPhrase?.translatedText, "easy English")

        let germanPhrase = store.phrases.first { $0.sourceLanguage == SupportedLanguage.german.rawValue }
        XCTAssertEqual(germanPhrase?.variants.count, 1)
        XCTAssertEqual(germanPhrase?.translatedText, "plain German")

        store.add(" gift ", translatedText: "updated English", sourceLanguage: SupportedLanguage.english.rawValue)

        XCTAssertEqual(store.phrases.count, 2)
        let updatedEnglish = store.phrases.first
        XCTAssertEqual(updatedEnglish?.sourceLanguage, SupportedLanguage.english.rawValue)
        XCTAssertEqual(updatedEnglish?.currentContextTag, "")
        XCTAssertEqual(updatedEnglish?.translatedText, "updated English")
        XCTAssertEqual(updatedEnglish?.variants.count, 2)
        XCTAssertTrue(updatedEnglish?.variants.contains { $0.translatedText == "easy English" } ?? false)
    }

    @MainActor
    func testRecentPhraseUpdateVariantIfExistsDoesNotCreateNewEntry() {
        let store = RecentPhraseStore(defaults: defaults)

        store.updateVariantIfExists(
            "ghost",
            translatedText: "phantom",
            sourceLanguage: SupportedLanguage.english.rawValue
        )
        XCTAssertTrue(store.phrases.isEmpty)

        store.add("ghost", translatedText: "phantom", sourceLanguage: SupportedLanguage.english.rawValue)
        XCTAssertEqual(store.phrases.count, 1)

        store.updateVariantIfExists(
            "ghost",
            translatedText: "spirit",
            sourceLanguage: SupportedLanguage.english.rawValue,
            contextTag: "Casual"
        )

        XCTAssertEqual(store.phrases.count, 1)
        let phrase = store.phrases.first
        XCTAssertEqual(phrase?.variants.count, 2)
        XCTAssertEqual(phrase?.currentContextTag, "Casual")
        XCTAssertEqual(phrase?.translatedText, "spirit")
    }

    @MainActor
    func testRecentPhraseUpdateVariantIfExistsDoesNotReorderList() {
        let store = RecentPhraseStore(defaults: defaults)

        store.add("first", translatedText: "uno", sourceLanguage: SupportedLanguage.english.rawValue)
        store.add("second", translatedText: "dos", sourceLanguage: SupportedLanguage.english.rawValue)
        store.add("third", translatedText: "tres", sourceLanguage: SupportedLanguage.english.rawValue)

        XCTAssertEqual(store.phrases.map(\.sourceText), ["third", "second", "first"])

        store.updateVariantIfExists(
            "first",
            translatedText: "ein",
            sourceLanguage: SupportedLanguage.english.rawValue,
            contextTag: "Formal"
        )

        XCTAssertEqual(store.phrases.map(\.sourceText), ["third", "second", "first"])
        let firstPhrase = store.phrases.last
        XCTAssertEqual(firstPhrase?.currentContextTag, "Formal")
        XCTAssertEqual(firstPhrase?.translatedText, "ein")
    }

    @MainActor
    func testFavoriteTranslationIdentityIncludesLanguageAndContext() {
        let store = FavoritesStore(defaults: defaults)

        store.saveTranslation(
            sourceText: "gift",
            translatedText: "plain English",
            sourceLanguage: SupportedLanguage.english.rawValue
        )
        store.saveTranslation(
            sourceText: "gift",
            translatedText: "plain German",
            sourceLanguage: SupportedLanguage.german.rawValue
        )
        store.saveTranslation(
            sourceText: "gift",
            translatedText: "easy English",
            sourceLanguage: SupportedLanguage.english.rawValue,
            contextTag: "Easy Japanese"
        )

        XCTAssertEqual(store.translations.count, 3)
        XCTAssertTrue(store.isTranslationSaved(sourceText: "gift", sourceLanguage: SupportedLanguage.english.rawValue))
        XCTAssertTrue(store.isTranslationSaved(sourceText: "gift", sourceLanguage: SupportedLanguage.german.rawValue))
        XCTAssertTrue(
            store.isTranslationSaved(
                sourceText: "gift",
                sourceLanguage: SupportedLanguage.english.rawValue,
                contextTag: "Easy Japanese"
            )
        )

        store.toggleTranslation(
            sourceText: "gift",
            translatedText: "plain German",
            sourceLanguage: SupportedLanguage.german.rawValue
        )

        XCTAssertEqual(store.translations.count, 2)
        XCTAssertFalse(store.isTranslationSaved(sourceText: "gift", sourceLanguage: SupportedLanguage.german.rawValue))
        XCTAssertTrue(store.isTranslationSaved(sourceText: "gift", sourceLanguage: SupportedLanguage.english.rawValue))
        XCTAssertTrue(
            store.isTranslationSaved(
                sourceText: "gift",
                sourceLanguage: SupportedLanguage.english.rawValue,
                contextTag: "Easy Japanese"
            )
        )
    }

    @MainActor
    func testLegacySavedTranslationsAndRecentsDefaultToEnglish() throws {
        let legacyTranslationsKey = "savedTranslations"
        let legacyRecentsKey = "recentPhrases"
        let encoder = JSONEncoder()

        defaults.set(
            try encoder.encode([
                LegacySavedTranslation(
                    id: UUID(),
                    sourceText: "hello",
                    translatedText: "こんにちは",
                    timestamp: Date(timeIntervalSince1970: 0)
                )
            ]),
            forKey: legacyTranslationsKey
        )
        defaults.set(
            try encoder.encode([
                LegacyRecentPhrase(
                    id: UUID(),
                    sourceText: "hello",
                    translatedText: "こんにちは",
                    contextTag: nil,
                    customContext: nil,
                    timestamp: Date(timeIntervalSince1970: 0)
                )
            ]),
            forKey: legacyRecentsKey
        )

        let favorites = FavoritesStore(defaults: defaults)
        let recents = RecentPhraseStore(defaults: defaults)

        XCTAssertEqual(favorites.translations.first?.sourceLanguage, SupportedLanguage.english.rawValue)
        XCTAssertEqual(recents.phrases.first?.sourceLanguage, SupportedLanguage.english.rawValue)
    }

    private struct LegacySavedTranslation: Codable {
        let id: UUID
        let sourceText: String
        let translatedText: String
        let timestamp: Date
    }

    private struct LegacyRecentPhrase: Codable {
        let id: UUID
        let sourceText: String
        let translatedText: String
        let contextTag: String?
        let customContext: String?
        let timestamp: Date
    }
}

final class TranslationResponseParserTests: XCTestCase {
    func testParsesStructuredTranslationJSON() {
        let response = """
        {"correctedEnglish":"What are you doing?","japanese":"何してるの？","reading":"nani shiteru no?","vocabulary":[{"word":"何","reading":"なに","meaning":"what"},{"word":"する","reading":"する","meaning":"to do"}]}
        """

        let sections = TranslationResponseParser.parseSections(from: response, enrichContent: false)

        XCTAssertEqual(sections.map(\.kind), [.correctedEnglish, .japanese, .reading, .vocabulary])
        XCTAssertEqual(sections.first { $0.kind == .correctedEnglish }?.content, "What are you doing?")
        XCTAssertEqual(sections.first { $0.kind == .japanese }?.content, "何してるの？")
        XCTAssertEqual(sections.first { $0.kind == .reading }?.content, "nani shiteru no?")
        XCTAssertEqual(sections.first { $0.kind == .vocabulary }?.vocabularyEntries.map(\.word), ["何", "する"])
        XCTAssertEqual(TranslationResponseParser.preview(from: response), "何してるの？")
    }

    func testKeepsLegacyMarkerParsingForSavedTranslations() {
        let response = """
        ✓ Corrected English:
        What are you doing?

        🇯🇵 Japanese:
        何してるの？

        📖 How to Read:
        nani shiteru no?

        📝 Vocabulary:
        何 (なに) — what
        する (する) — to do
        """

        let sections = TranslationResponseParser.parseSections(from: response, enrichContent: false)

        XCTAssertEqual(sections.map(\.kind), [.correctedEnglish, .japanese, .reading, .vocabulary])
        XCTAssertEqual(sections.first { $0.kind == .japanese }?.content, "何してるの？")
        XCTAssertEqual(sections.first { $0.kind == .vocabulary }?.vocabularyEntries.map(\.meaning), ["what", "to do"])
        XCTAssertEqual(TranslationResponseParser.content(.japanese, from: response), "何してるの？")
    }
}
