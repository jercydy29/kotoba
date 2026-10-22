import XCTest
@testable import AudioTranscriber

@MainActor
final class LearningDataRecoveryTests: XCTestCase {
    func testUnreadableDeckDataSurvivesLoadAndSubsequentWrites() throws {
        let name = "LearningDataRecoveryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let original = Data("{unreadable custom decks}".utf8)
        defaults.set(original, forKey: "flashcardDecks")
        let store = FavoritesStore(defaults: defaults)
        XCTAssertNotNil(store.storageError)
        XCTAssertEqual(defaults.data(forKey: "flashcardDecks"), original)
        _ = store.createDeck(named: "New deck")
        store.saveWord(word: "猫", reading: "ねこ", meaning: "cat")
        XCTAssertEqual(defaults.data(forKey: "flashcardDecks"), original)
        XCTAssertNotNil(defaults.data(forKey: "savedWords"))
    }

    func testCSVImportRejectsOversizedFilesAndTooManyRows() {
        XCTAssertThrowsError(try FlashcardCSVParser.parseResult(
            String(repeating: "a", count: FlashcardCSVParser.maximumFileBytes + 1)
        ))
        XCTAssertThrowsError(try FlashcardCSVParser.parseResult(
            "word,meaning\n" + String(repeating: "猫,cat\n", count: FlashcardCSVParser.maximumRows + 1)
        ))
        XCTAssertNoThrow(try FlashcardCSVParser.parseResult("word,meaning\n猫,cat"))
    }
}

final class TranslationServerWarmupPolicyTests: XCTestCase {
    func testSuccessfulWarmupIsSkippedUntilRefreshIntervalExpires() {
        let start = Date(timeIntervalSince1970: 1_000)
        var policy = TranslationServerWarmupPolicy()

        XCTAssertTrue(policy.begin(at: start, refreshInterval: 300))
        policy.finish(success: true, at: start)

        XCTAssertFalse(policy.begin(at: start.addingTimeInterval(299), refreshInterval: 300))
        XCTAssertTrue(policy.begin(at: start.addingTimeInterval(300), refreshInterval: 300))
    }

    func testFailedWarmupCanRetryImmediately() {
        let start = Date(timeIntervalSince1970: 1_000)
        var policy = TranslationServerWarmupPolicy()

        XCTAssertTrue(policy.begin(at: start))
        policy.finish(success: false, at: start)

        XCTAssertTrue(policy.begin(at: start))
    }

    func testConcurrentWarmupIsDeduplicated() {
        let start = Date(timeIntervalSince1970: 1_000)
        var policy = TranslationServerWarmupPolicy()

        XCTAssertTrue(policy.begin(at: start))
        XCTAssertFalse(policy.begin(at: start.addingTimeInterval(1)))
    }
}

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

    func testSubscribedUserIsAllowedWithoutSpendingQuota() {
        let quota = makeQuota(limit: 0)
        let gate = FeatureAccessGate(isSubscribed: true)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(gate.translationDecision(quota: quota, on: today), .allowed)
        gate.recordSuccessfulTranslation(quota: quota, on: today)
        XCTAssertEqual(quota.count(on: today), 0)
    }

    func testDecisionDoesNotSpendQuotaUntilSuccess() {
        let gate = FeatureAccessGate(isSubscribed: false)
        let quota = makeQuota(limit: 1)
        let today = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(gate.translationDecision(quota: quota, on: today), .allowed)
        // A failed or cancelled request has no success callback.
        XCTAssertEqual(quota.count(on: today), 0)
        XCTAssertEqual(gate.translationDecision(quota: quota, on: today), .allowed)
        gate.recordSuccessfulTranslation(quota: quota, on: today)
        XCTAssertEqual(quota.count(on: today), 1)
        XCTAssertEqual(gate.translationDecision(quota: quota, on: today), .paywall)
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
    func testRecentPhraseKeepsToneAndCustomContextTogether() {
        let store = RecentPhraseStore(defaults: defaults)

        store.add(
            "How are you?",
            translatedText: "元気？",
            contextTag: "Casual",
            customContext: "Talking to a coworker"
        )

        XCTAssertEqual(store.phrases.first?.currentContextTag, "Casual")
        XCTAssertEqual(store.phrases.first?.currentCustomContext, "Talking to a coworker")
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

    func testStoredContextTagRestoresOnlyItsTone() {
        for tone in TranslationContextTag.tones {
            XCTAssertEqual(TranslationContextTag.tone(from: tone), tone)
        }
        XCTAssertEqual(TranslationContextTag.tone(from: nil), "")

        // Tags saved while scenarios existed drop the scenario.
        XCTAssertEqual(TranslationContextTag.tone(from: "Casual · Flirting"), "Casual")
        XCTAssertEqual(TranslationContextTag.tone(from: "Keigo formal · About someone"), "Keigo formal")
        XCTAssertEqual(TranslationContextTag.tone(from: "Venting"), "")
    }

    @MainActor
    func testPhrasesSavedWithRetiredScenarioMatchTheirTone() {
        // Build 1 stored favorites like this; Home now asks with the tone alone.
        let legacyFavorites = #"[{"sourceText":"I am sorry","translatedText":"ごめんね","sourceLanguage":"en-US","contextTag":"Casual · Venting"}]"#
        defaults.set(Data(legacyFavorites.utf8), forKey: "savedTranslations")
        let favorites = FavoritesStore(defaults: defaults)

        XCTAssertTrue(favorites.isTranslationSaved(sourceText: "I am sorry", contextTag: "Casual"))
        favorites.toggleTranslation(sourceText: "I am sorry", translatedText: "ごめんね", contextTag: "Casual")
        XCTAssertTrue(favorites.translations.isEmpty)

        let phrase = RecentPhrase(
            sourceText: "I am sorry",
            variants: [RecentTranslationVariant(contextTag: "Casual · Venting", translatedText: "ごめんね")],
            currentContextTag: "Casual · Venting"
        )
        let homeIdentity = TranslationIdentity(sourceText: "I am sorry", contextTag: "Casual")
        XCTAssertTrue(phrase.containsTranslation(matching: homeIdentity, translatedText: "ごめんね"))

        let neutralSelection = TranslationContextSelection(
            selectedContextTag: "",
            translationContext: "",
            appliedCustomContext: ""
        )
        var state = RecentPhraseContextRestorationState()
        state.beginRestoring(phrase, previousSelection: neutralSelection)
        XCTAssertEqual(
            state.takeSelectionForClearedEntry(identity: homeIdentity, translatedText: "ごめんね"),
            neutralSelection
        )
    }

    func testClearingRestoredRecentPhraseReturnsToPreviousContext() {
        let casualSelection = TranslationContextSelection(
            selectedContextTag: "Casual",
            translationContext: "",
            appliedCustomContext: ""
        )
        let phrase = RecentPhrase(
            sourceText: "What are you thinking?",
            variants: [
                RecentTranslationVariant(
                    contextTag: "Formal",
                    translatedText: "何を考えていますか？"
                ),
            ],
            currentContextTag: "Formal"
        )
        var state = RecentPhraseContextRestorationState()

        state.beginRestoring(phrase, previousSelection: casualSelection)

        let restored = state.takeSelectionForClearedEntry(
            identity: TranslationIdentity(
                sourceText: phrase.sourceText,
                sourceLanguage: phrase.sourceLanguage,
                contextTag: phrase.contextTag
            ),
            translatedText: phrase.translatedText
        )

        XCTAssertEqual(restored, casualSelection)
        XCTAssertNil(state.previousSelection)
        XCTAssertNil(state.activeIdentity)
    }

    func testManualContextChangeCancelsRecentContextRestoration() {
        let casualSelection = TranslationContextSelection(
            selectedContextTag: "Casual",
            translationContext: "",
            appliedCustomContext: ""
        )
        let phrase = RecentPhrase(
            sourceText: "What are you thinking?",
            variants: [
                RecentTranslationVariant(
                    contextTag: "Formal",
                    translatedText: "何を考えていますか？"
                ),
            ],
            currentContextTag: "Formal"
        )
        var state = RecentPhraseContextRestorationState()

        state.beginRestoring(phrase, previousSelection: casualSelection)
        state.invalidate()

        let restored = state.takeSelectionForClearedEntry(
            identity: TranslationIdentity(
                sourceText: phrase.sourceText,
                sourceLanguage: phrase.sourceLanguage,
                contextTag: phrase.contextTag
            ),
            translatedText: phrase.translatedText
        )

        XCTAssertNil(restored)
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
    func testRecentPhraseMatchesOnlyTheSameLanguageAndContext() {
        let store = RecentPhraseStore(defaults: defaults)

        store.add(
            " gift ",
            translatedText: "plain English",
            sourceLanguage: SupportedLanguage.english.rawValue
        )
        store.add(
            "gift",
            translatedText: "casual English",
            sourceLanguage: SupportedLanguage.english.rawValue,
            contextTag: "Casual"
        )

        guard let phrase = store.phrases.first else {
            return XCTFail("Expected a recent phrase")
        }

        XCTAssertTrue(
            phrase.containsTranslation(
                matching: TranslationIdentity(
                    sourceText: "gift",
                    sourceLanguage: SupportedLanguage.english.rawValue
                ),
                translatedText: " plain English "
            )
        )
        XCTAssertTrue(
            phrase.containsTranslation(
                matching: TranslationIdentity(
                    sourceText: " gift ",
                    sourceLanguage: SupportedLanguage.english.rawValue,
                    contextTag: "Casual"
                ),
                translatedText: "casual English"
            )
        )
        XCTAssertFalse(
            phrase.containsTranslation(
                matching: TranslationIdentity(
                    sourceText: "gift",
                    sourceLanguage: SupportedLanguage.german.rawValue,
                    contextTag: "Casual"
                ),
                translatedText: "casual English"
            )
        )
        XCTAssertFalse(
            phrase.containsTranslation(
                matching: TranslationIdentity(
                    sourceText: "gift",
                    sourceLanguage: SupportedLanguage.english.rawValue,
                    contextTag: "Formal"
                ),
                translatedText: "casual English"
            )
        )
        XCTAssertFalse(
            phrase.containsTranslation(
                matching: TranslationIdentity(
                    sourceText: "gift",
                    sourceLanguage: SupportedLanguage.english.rawValue,
                    contextTag: "Casual"
                ),
                translatedText: "different output"
            )
        )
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

    func testCombinesSplitObjectVerbVocabularyIntoDictionaryExpression() {
        let response = """
        {"correctedEnglish":"You're sweating a lot.","japanese":"めっちゃ汗かくね。","reading":"meccha ase kaku ne.","vocabulary":[{"word":"めっちゃ","reading":"めっちゃ","meaning":"really; a lot"},{"word":"汗","reading":"あせ","meaning":"sweat"},{"word":"かく","reading":"かく","meaning":"to sweat"}]}
        """

        let sections = TranslationResponseParser.parseSections(from: response)
        let vocabulary = sections.first { $0.kind == .vocabulary }?.vocabularyEntries

        XCTAssertEqual(vocabulary?.map(\.word), ["めっちゃ", "汗をかく"])
        XCTAssertEqual(vocabulary?.map(\.reading), ["", "あせをかく"])
        XCTAssertEqual(vocabulary?.map(\.meaning), ["really; a lot", "to sweat"])
    }

    func testPartialDictionaryPhraseKeepsOriginalFavoriteFields() {
        let response = """
        {"correctedEnglish":"You're so picky.","japanese":"こだわり強すぎ。","reading":"kodawari tsuyosugi.","vocabulary":[{"word":"こだわりが強い","reading":"こだわりがつよい","meaning":"to be very particular; to be picky"}]}
        """

        let sections = TranslationResponseParser.parseSections(from: response)
        let entry = sections.first { $0.kind == .vocabulary }?.vocabularyEntries.first

        XCTAssertEqual(entry?.word, "こだわりが強い")
        XCTAssertEqual(entry?.reading, "こだわりがつよい")
        XCTAssertEqual(entry?.meaning, "to be very particular; to be picky")
        XCTAssertEqual(entry?.favoriteWord, "こだわりが強い")
        XCTAssertEqual(entry?.favoriteReading, "こだわりがつよい")
        XCTAssertEqual(entry?.favoriteMeaning, "to be very particular; to be picky")
    }

    func testDoesNotCombineObjectAndVerbWithoutMatchingMeaning() {
        let response = """
        {"correctedEnglish":"Wipe off the sweat.","japanese":"汗を拭く。","reading":"ase o fuku.","vocabulary":[{"word":"汗","reading":"あせ","meaning":"sweat"},{"word":"拭く","reading":"ふく","meaning":"to wipe"}]}
        """

        let sections = TranslationResponseParser.parseSections(from: response)
        let vocabulary = sections.first { $0.kind == .vocabulary }?.vocabularyEntries

        XCTAssertEqual(vocabulary?.map(\.word), ["汗", "拭く"])
    }
}

final class FlashcardGradeStorageTests: XCTestCase {
    func testShuffleKeepsAnsweredCardsInPlaceAndMixesOnlyTheRest() {
        let ids = (0..<6).map { _ in UUID() }
        let grades = [ids[0]: true, ids[1]: false]

        for _ in 0..<50 {
            let order = FlashcardGradeStorage.orderKeepingAnswered(ids, grades: grades, avoidingFirst: ids[2])
            XCTAssertEqual(Array(order.prefix(2)), [ids[0], ids[1]], "Answered cards stay first and done")
            XCTAssertEqual(Set(order.dropFirst(2)), Set(ids[2...]), "Only unanswered cards are mixed")
            XCTAssertNotEqual(order[2], ids[2], "The card on screen does not come straight back")
        }
    }

    func testShuffleMixesTheRemainingCards() {
        let ids = (0..<8).map { _ in UUID() }
        let orders = Set((0..<30).map { _ in
            FlashcardGradeStorage.orderKeepingAnswered(ids, grades: [:], avoidingFirst: nil)
        })
        XCTAssertGreaterThan(orders.count, 1)
    }

    func testReviewingMissedCardsAsksOnlyThoseAndKeepsKnownOnesDone() {
        let ids = (0..<5).map { _ in UUID() }
        let finished = [ids[0]: true, ids[1]: false, ids[2]: true, ids[3]: false, ids[4]: true]
        let missed = Set(finished.filter { !$0.value }.keys)

        let kept = FlashcardGradeStorage.removingGrades(for: missed, from: finished)
        let order = FlashcardGradeStorage.orderKeepingAnswered(ids, grades: kept, avoidingFirst: nil)

        XCTAssertEqual(kept, [ids[0]: true, ids[2]: true, ids[4]: true])
        XCTAssertEqual(Array(order.prefix(3)), [ids[0], ids[2], ids[4]])
        XCTAssertEqual(Set(order.suffix(2)), missed)
        XCTAssertFalse(FlashcardGradeStorage.isDeckFinished(wordIDs: ids, grades: kept))
    }

    func testGradesSurviveFavoritesViewRecreation() {
        let firstID = UUID()
        let secondID = UUID()
        let originalGrades = [firstID: true, secondID: false]

        let restoredGrades = FlashcardGradeStorage.decode(
            FlashcardGradeStorage.encode(originalGrades)
        )

        XCTAssertEqual(restoredGrades, originalGrades)
    }

    func testReopeningAtSecondCardThenAddingWordCanFinishDeck() {
        let originalIDs = (0..<7).map { _ in UUID() }
        let addedID = UUID()
        var restoredGrades = FlashcardGradeStorage.decode(
            FlashcardGradeStorage.encode([originalIDs[0]: true])
        )
        let expandedDeckIDs = originalIDs + [addedID]

        XCTAssertFalse(
            FlashcardGradeStorage.isDeckFinished(
                wordIDs: expandedDeckIDs,
                grades: restoredGrades
            )
        )

        for id in expandedDeckIDs.dropFirst() {
            restoredGrades[id] = true
        }

        XCTAssertTrue(
            FlashcardGradeStorage.isDeckFinished(
                wordIDs: expandedDeckIDs,
                grades: restoredGrades
            )
        )
    }

    func testReconcileDropsGradesForRemovedWords() {
        let savedID = UUID()
        let removedID = UUID()

        let reconciled = FlashcardGradeStorage.reconcile(
            [savedID: true, removedID: false],
            validIDs: [savedID]
        )

        XCTAssertEqual(reconciled, [savedID: true])
    }

    func testStartingDeckAgainDoesNotClearAnotherDecksGrades() {
        let firstCardID = UUID()
        let secondCardID = UUID()
        let firstDeckIDs = Set([firstCardID, secondCardID])
        let otherDeckID = UUID()
        let grades = [
            firstCardID: true,
            secondCardID: false,
            otherDeckID: true
        ]

        let remaining = FlashcardGradeStorage.removingGrades(
            for: firstDeckIDs,
            from: grades
        )

        XCTAssertEqual(remaining, [otherDeckID: true])
    }
}

final class FlashcardProgressStorageTests: XCTestCase {
    func testEachDeckRestoresItsOwnCurrentIndex() {
        let suiteName = "FlashcardProgressStorageTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let firstDeckID = UUID()
        let secondDeckID = UUID()

        FlashcardProgressStorage.saveCurrentIndex(4, for: firstDeckID, defaults: defaults)
        FlashcardProgressStorage.saveCurrentIndex(1, for: secondDeckID, defaults: defaults)

        XCTAssertEqual(FlashcardProgressStorage.currentIndex(for: firstDeckID, defaults: defaults), 4)
        XCTAssertEqual(FlashcardProgressStorage.currentIndex(for: secondDeckID, defaults: defaults), 1)
    }
}

final class FlashcardCSVParserTests: XCTestCase {
    func testParsesHeaderAndQuotedCommas() throws {
        let csv = """
        word,reading,meaning,example,example_translation
        食べる,たべる,"to eat, consume",寿司を食べます。,I eat sushi.
        """

        let rows = try FlashcardCSVParser.parse(csv)

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].word, "食べる")
        XCTAssertEqual(rows[0].reading, "たべる")
        XCTAssertEqual(rows[0].meaning, "to eat, consume")
        XCTAssertEqual(rows[0].example, "寿司を食べます。")
        XCTAssertEqual(rows[0].exampleTranslation, "I eat sushi.")
    }

    func testParsesPositionalRowsWithoutHeader() throws {
        let rows = try FlashcardCSVParser.parse("猫,ねこ,cat\n犬,いぬ,dog")

        XCTAssertEqual(rows.map(\.word), ["猫", "犬"])
        XCTAssertEqual(rows.map(\.meaning), ["cat", "dog"])
    }

    func testExcludesJapaneseExamplesOverEightyCharacters() throws {
        let seventyNineCharacters = String(repeating: "日", count: 79)
        let eightyCharacters = String(repeating: "本", count: 80)
        let eightyOneCharacters = String(repeating: "語", count: 81)
        let csv = """
        word,meaning,example
        one,first,\(seventyNineCharacters)
        two,second,\(eightyCharacters)
        three,third,\(eightyOneCharacters)
        """

        let result = try FlashcardCSVParser.parseResult(csv)

        XCTAssertEqual(result.rows.map(\.word), ["one", "two"])
        XCTAssertEqual(result.rows[0].example, seventyNineCharacters)
        XCTAssertEqual(result.rows[1].example, eightyCharacters)
        XCTAssertEqual(result.excludedCardCount, 1)
    }

    func testExcludesEnglishTranslationsOverOneHundredSixtyCharacters() throws {
        let withinLimit = String(repeating: "a", count: 160)
        let overLimit = String(repeating: "b", count: 161)
        let csv = """
        word,meaning,example_translation
        one,first,\(withinLimit)
        two,second,\(overLimit)
        """

        let result = try FlashcardCSVParser.parseResult(csv)

        XCTAssertEqual(result.rows.map(\.word), ["one"])
        XCTAssertEqual(result.rows[0].exampleTranslation, withinLimit)
        XCTAssertEqual(result.excludedCardCount, 1)
    }

    func testCountsCardOnlyOnceWhenBothExamplesExceedLimits() throws {
        let result = try FlashcardCSVParser.parseResult(
            "word,meaning,example,example_translation\none,first,\(String(repeating: "日", count: 81)),\(String(repeating: "a", count: 161))"
        )

        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertEqual(result.excludedCardCount, 1)
    }

    func testCountsExtendedGraphemeClustersAsSingleCharacters() throws {
        let familyEmoji = "👨‍👩‍👧‍👦"
        let overlongExample = String(repeating: familyEmoji, count: 81)
        let result = try FlashcardCSVParser.parseResult(
            "word,meaning,example\none,first,\(overlongExample)"
        )

        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertEqual(result.excludedCardCount, 1)
    }
}

final class FlashcardDeckStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "FlashcardDeckStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    @MainActor
    func testSavedWordIsAddedToSavedWordsDeck() {
        let store = FavoritesStore(defaults: defaults)

        store.saveWord(word: "猫", reading: "ねこ", meaning: "cat")

        let deck = store.flashcardDecks.first { $0.id == FavoritesStore.savedWordsDeckID }
        XCTAssertEqual(deck?.cards.map(\.word), ["猫"])
    }

    @MainActor
    func testHandMadeCardsCanBeAddedEditedAndRemoved() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "My words"))
        let card = Flashcard(word: " 猫 ", reading: "ねこ", meaning: "cat", example: "猫が好き。")

        XCTAssertTrue(store.addCard(card, to: deck.id))
        XCTAssertFalse(store.addCard(Flashcard(word: "猫", reading: "ねこ", meaning: "kitty"), to: deck.id))
        XCTAssertFalse(store.addCard(Flashcard(word: "犬", meaning: " "), to: deck.id))

        var edited = try XCTUnwrap(store.flashcardDecks.first { $0.id == deck.id }?.cards.first)
        XCTAssertEqual(edited.word, "猫")
        edited.meaning = "feline"
        XCTAssertTrue(store.updateCard(edited, in: deck.id))
        XCTAssertEqual(store.flashcardDecks.first { $0.id == deck.id }?.cards.map(\.meaning), ["feline"])

        // Persisted, so a fresh store sees the same card.
        XCTAssertEqual(FavoritesStore(defaults: defaults).flashcardDecks.first { $0.id == deck.id }?.cards.count, 1)

        store.removeCard(id: edited.id, from: deck.id)
        XCTAssertEqual(store.flashcardDecks.first { $0.id == deck.id }?.cards.count, 0)
    }

    @MainActor
    func testSavedWordsDeckRejectsHandMadeCards() {
        let store = FavoritesStore(defaults: defaults)

        XCTAssertFalse(store.isEditableDeck(FavoritesStore.savedWordsDeckID))
        XCTAssertFalse(store.addCard(Flashcard(word: "猫", meaning: "cat"), to: FavoritesStore.savedWordsDeckID))
    }

    @MainActor
    func testRenameDeckKeepsCards() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "Draft"))
        store.addCard(Flashcard(word: "猫", meaning: "cat"), to: deck.id)

        store.renameDeck(deck, to: "  Animals ")

        let renamed = store.flashcardDecks.first { $0.id == deck.id }
        XCTAssertEqual(renamed?.name, "Animals")
        XCTAssertEqual(renamed?.cards.count, 1)
    }

    @MainActor
    func testImportCanSkipOrUpdateDuplicates() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "JLPT N5"))
        let original = FlashcardImportRow(
            word: "猫", reading: "ねこ", meaning: "cat", example: nil, exampleTranslation: nil
        )
        let changed = FlashcardImportRow(
            word: "猫", reading: "ねこ", meaning: "feline", example: nil, exampleTranslation: nil
        )

        XCTAssertEqual(store.importCards([original], into: deck.id, duplicatePolicy: .skip).added, 1)
        XCTAssertEqual(store.importCards([changed], into: deck.id, duplicatePolicy: .skip).skipped, 1)
        XCTAssertEqual(store.importCards([changed], into: deck.id, duplicatePolicy: .update).updated, 1)
        XCTAssertEqual(store.flashcardDecks.first { $0.id == deck.id }?.cards.first?.meaning, "feline")
    }

    @MainActor
    func testImportUpdateKeepsFieldsTheFileDoesNotSupply() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "Animals"))
        store.addCard(Flashcard(
            word: "犬", reading: "いぬ", meaning: "dog, hound",
            example: "犬が好きです。", exampleTranslation: "I like dogs."
        ), to: deck.id)
        store.addCard(Flashcard(
            word: "猫", reading: "ねこ", meaning: "cat",
            example: "猫が寝ています。", exampleTranslation: "The cat is sleeping."
        ), to: deck.id)
        store.addCard(Flashcard(word: "鳥", reading: "とり", meaning: "bird"), to: deck.id)
        let parseResult = try FlashcardCSVParser.parseResult(
            "Word,Reading,Meaning\n犬,いぬ,doggy (updated)\n猫,ねこ,cat\n鳥,とり,bird"
        )

        let outcome = store.importCards(parseResult.rows, into: deck.id, duplicatePolicy: .update)

        XCTAssertEqual(outcome, FlashcardImportResult(added: 0, updated: 1, skipped: 2))
        let cards = try XCTUnwrap(store.flashcardDecks.first { $0.id == deck.id }?.cards)
        let dog = try XCTUnwrap(cards.first { $0.word == "犬" })
        XCTAssertEqual(dog.meaning, "doggy (updated)")
        XCTAssertEqual(dog.example, "犬が好きです。")
        XCTAssertEqual(dog.exampleTranslation, "I like dogs.")
        XCTAssertEqual(cards.first { $0.word == "猫" }?.example, "猫が寝ています。")
    }

    @MainActor
    func testImportUpdateReplacesExamplesTheFileSupplies() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "Animals"))
        store.addCard(Flashcard(
            word: "犬", reading: "いぬ", meaning: "dog",
            example: "犬が好きです。", exampleTranslation: "I like dogs."
        ), to: deck.id)
        // The example cell is filled; the translation cell is empty and keeps the current value.
        let row = FlashcardImportRow(
            word: "犬", reading: "いぬ", meaning: "dog", example: "犬を飼っています。", exampleTranslation: nil
        )

        XCTAssertEqual(store.importCards([row], into: deck.id, duplicatePolicy: .update).updated, 1)
        let dog = try XCTUnwrap(store.flashcardDecks.first { $0.id == deck.id }?.cards.first)
        XCTAssertEqual(dog.example, "犬を飼っています。")
        XCTAssertEqual(dog.exampleTranslation, "I like dogs.")
        XCTAssertEqual(store.importCards([row], into: deck.id, duplicatePolicy: .update).skipped, 1)
    }

    @MainActor
    func testImportStoresEligibleCSVExamplesWithoutChangingTheirContent() throws {
        let store = FavoritesStore(defaults: defaults)
        let deck = try XCTUnwrap(store.createDeck(named: "Imported"))
        let japanese = String(repeating: "日", count: 80)
        let english = String(repeating: "word ", count: 32).trimmingCharacters(in: .whitespaces)
        let parseResult = try FlashcardCSVParser.parseResult(
            "word,meaning,example,example_translation\n猫,cat,\(japanese),\(english)\n犬,dog,\(String(repeating: "本", count: 81)),valid"
        )

        XCTAssertEqual(parseResult.excludedCardCount, 1)
        XCTAssertEqual(store.importCards(parseResult.rows, into: deck.id, duplicatePolicy: .skip).added, 1)
        let importedCard = try XCTUnwrap(
            store.flashcardDecks.first { $0.id == deck.id }?.cards.first
        )
        XCTAssertEqual(importedCard.example, japanese)
        XCTAssertEqual(importedCard.exampleTranslation, english)
    }
}


final class FlashcardImportFormatTests: XCTestCase {
    private func table(_ text: String) throws -> FlashcardImportTable {
        try FlashcardImportReader.table(fromText: text, suggestedDeckName: nil)
    }

    private func rows(_ text: String) throws -> [FlashcardImportRow] {
        let table = try table(text)
        return table.result(for: table.suggestedMapping).rows
    }

    func testQuizletTabExportKeepsCommasInsideDefinitions() throws {
        let table = try table("食べる\tto eat, to consume\n猫\tcat\n")
        let rows = table.result(for: table.suggestedMapping).rows

        XCTAssertEqual(table.source, .quizlet)
        XCTAssertEqual(rows.map(\.word), ["食べる", "猫"])
        XCTAssertEqual(rows.map(\.meaning), ["to eat, to consume", "cat"])
    }

    func testQuizletEnglishTermsStillPutJapaneseOnTheFront() throws {
        let rows = try rows("to eat\t食べる\ncat\t猫")

        XCTAssertEqual(rows.map(\.word), ["食べる", "猫"])
        XCTAssertEqual(rows.map(\.meaning), ["to eat", "cat"])
    }

    func testQuizletCommaSeparatorRejoinsUnquotedDefinitions() throws {
        let rows = try rows("食べる,to eat, to consume\n猫,cat")

        XCTAssertEqual(rows.map(\.meaning), ["to eat, to consume", "cat"])
    }

    func testQuizletCustomDashSeparator() throws {
        let rows = try rows("食べる - to eat, to consume\n猫 - cat\n犬 - dog")

        XCTAssertEqual(rows.map(\.word), ["食べる", "猫", "犬"])
        XCTAssertEqual(rows.map(\.meaning), ["to eat, to consume", "cat", "dog"])
    }

    func testQuizletStrayQuoteDoesNotSwallowFollowingCards() throws {
        let rows = try rows("言う\tto say \"hello\"\n猫\tcat")

        XCTAssertEqual(rows.map(\.word), ["言う", "猫"])
        XCTAssertEqual(rows.first?.meaning, "to say \"hello\"")
    }

    func testAnkiTextExportReadsHeaderHTMLAndFurigana() throws {
        let table = try table("#separator:tab\n#html:true\n#columns:Front\tBack\n 食[た]べる\tto eat<br>to consume\n<b>猫</b>\tcat &amp; kitty\n")
        let rows = table.result(for: table.suggestedMapping).rows

        XCTAssertEqual(table.source, .ankiText)
        XCTAssertEqual(rows.map(\.word), ["食べる", "猫"])
        XCTAssertEqual(rows.first?.reading, "たべる")
        XCTAssertEqual(rows.map(\.meaning), ["to eat\nto consume", "cat & kitty"])
    }

    func testAnkiTextExportSkipsBookkeepingColumns() throws {
        let rows = try rows("#separator:tab\n#html:false\n#guid column:1\n#notetype column:2\n#deck column:3\nf8Kq\tBasic\tJapanese\t猫\tcat\n")

        XCTAssertEqual(rows.map(\.word), ["猫"])
        XCTAssertEqual(rows.map(\.meaning), ["cat"])
    }

    func testSpreadsheetHeadersFromJapaneseCoreDecks() throws {
        let table = try table("Vocabulary-Kanji,Vocabulary-Furigana,Vocabulary-English,Vocabulary-Audio\n日本語,日本語[にほんご],Japanese,[sound:a.mp3]\n")
        let rows = table.result(for: table.suggestedMapping).rows

        XCTAssertEqual(table.source, .spreadsheet)
        XCTAssertNil(table.suggestedMapping.example)
        XCTAssertEqual(rows.first?.word, "日本語")
        XCTAssertEqual(rows.first?.reading, "にほんご")
        XCTAssertEqual(rows.first?.meaning, "Japanese")
    }

    func testShiftJISSpreadsheetFromJapaneseExcel() throws {
        let data = try XCTUnwrap("単語,意味\n猫,cat\n".data(using: .shiftJIS))
        let text = try FlashcardImportReader.decodeText(data)
        let table = try FlashcardImportReader.table(fromText: text, suggestedDeckName: nil)

        XCTAssertEqual(table.result(for: table.suggestedMapping).rows.map(\.meaning), ["cat"])
    }

    func testUserCanRemapColumns() throws {
        let table = try table("猫\tcat\tねこ")
        var mapping = table.suggestedMapping
        mapping.reading = nil

        XCTAssertEqual(table.result(for: table.suggestedMapping).rows.first?.reading, "ねこ")
        XCTAssertEqual(table.result(for: mapping).rows.first?.reading, "")
    }

    func testLegacyAnkiPackageReadsModelFieldNames() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.legacyPackage))
        let table = try AnkiPackageReader.table(from: data, suggestedDeckName: "Legacy")
        let rows = table.result(for: table.suggestedMapping).rows

        XCTAssertEqual(table.source, .ankiPackage)
        XCTAssertEqual(table.columns, ["Front", "Back"])
        XCTAssertEqual(rows.map(\.word), ["犬", "本"])
        XCTAssertEqual(rows.map(\.meaning), ["dog", "book (noun)"])
    }

    func testModernAnkiPackageDecompressesAndMergesNoteTypes() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.modernPackage))
        let table = try AnkiPackageReader.table(from: data, suggestedDeckName: "Modern")
        let rows = table.result(for: table.suggestedMapping).rows

        XCTAssertEqual(table.columns.first, "Expression / Front")
        XCTAssertEqual(rows.map(\.word), ["日本語", "食べる", "猫"])
        XCTAssertEqual(rows.map(\.reading), ["にほんご", "たべる", ""])
        XCTAssertEqual(rows.map(\.meaning), ["Japanese language\n(the language)", "to eat, to consume", "cat & kitty"])
        XCTAssertEqual(rows.first?.example, "日本語を勉強する。")
        XCTAssertEqual(rows.first?.exampleTranslation, "I study Japanese.")
    }

    func testDamagedPackageIsRejected() {
        XCTAssertThrowsError(try AnkiPackageReader.table(from: Data("not a zip".utf8), suggestedDeckName: nil))
    }

    func testPackageWithEmptyCompressedDataIsRejected() {
        // A deflated collection that claims 100 bytes but stores none.
        let name = Array("collection.anki2".utf8)
        var zip = Data()
        zip.appendLittleEndian(UInt32(0x0403_4B50))
        zip.append(Data(count: 4))
        zip.appendLittleEndian(UInt16(8))
        zip.append(Data(count: 8))
        zip.appendLittleEndian(UInt32(0))
        zip.appendLittleEndian(UInt32(100))
        zip.appendLittleEndian(UInt16(name.count))
        zip.appendLittleEndian(UInt16(0))
        zip.append(contentsOf: name)

        let directoryOffset = zip.count
        zip.appendLittleEndian(UInt32(0x0201_4B50))
        zip.append(Data(count: 6))
        zip.appendLittleEndian(UInt16(8))
        zip.append(Data(count: 8))
        zip.appendLittleEndian(UInt32(0))
        zip.appendLittleEndian(UInt32(100))
        zip.appendLittleEndian(UInt16(name.count))
        zip.append(Data(count: 12))
        zip.appendLittleEndian(UInt32(0))
        zip.append(contentsOf: name)
        let directorySize = zip.count - directoryOffset

        zip.appendLittleEndian(UInt32(0x0605_4B50))
        zip.append(Data(count: 4))
        zip.appendLittleEndian(UInt16(1))
        zip.appendLittleEndian(UInt16(1))
        zip.appendLittleEndian(UInt32(directorySize))
        zip.appendLittleEndian(UInt32(directoryOffset))
        zip.appendLittleEndian(UInt16(0))

        XCTAssertThrowsError(try AnkiPackageReader.table(from: zip, suggestedDeckName: nil))
    }

    func testPackageWithOutOfRangeZip64OffsetIsRejected() {
        // A Zip64 locator whose offset is near Int.max, so adding to it would overflow.
        var zip = Data()
        zip.appendLittleEndian(UInt32(0x0706_4B50))
        zip.appendLittleEndian(UInt32(0))
        zip.appendLittleEndian(UInt64(Int64.max - 1))
        zip.appendLittleEndian(UInt32(1))
        zip.appendLittleEndian(UInt32(0x0605_4B50))
        zip.append(Data(count: 6))
        zip.appendLittleEndian(UInt16(0xFFFF))
        zip.appendLittleEndian(UInt32(0))
        zip.appendLittleEndian(UInt32(0xFFFF_FFFF))
        zip.appendLittleEndian(UInt16(0))

        XCTAssertThrowsError(try AnkiPackageReader.table(from: zip, suggestedDeckName: nil))
    }

    private static let legacyPackage = "UEsDBBQAAAAIAO8ER12X+/KtLgIAAABAAAAQAAAAY29sbGVjdGlvbi5hbmtpMu3YT2vTYBwH8CdtxooauzChhx32kMNYsTi7zelmKW5SQdxF3UXEQ5qkITR5npE8HZbSQ8tO+goEwaOXHTz4djwJ+jZ8klXWP0+ZIGOX76fN0/b78Hvyy5NT+vrlYSA82uJxZAu6RZaIppEnlBJC9NHxV37qt0Yup5N7n74ZabGhk9vfjY+GfmkNAAAAAADAlRno+cVSqaQNfGE3Q8+xYzfJBv3pq8b+UYMe7R8cNmgW0fXApQETnu/F9DgOIjvu0rbXrVA2NsG4oKwThhXqKlMez6bl4Voua+P0btaGzL0kG/ITbWTR/Db8jpwR3nsxdrpI2UTEFekNmukkTFEhbD+ZXrsVujNZIkNFuZN0orlnbIXp4ooNtIU9uX55+FxbLC0va6fd8/vFQ/nOTd4rHs7fIicW/7odNHHmt3wiM0XDoqtI1Rsaqq7Y4aw1taOjE8oWvXBmt13Pac+GilUU96+cPptrxYDINwAAAAAAAAD8r8EdrUgKhYImD3O4YJrmzV6/Z1W3tjd3dh8+2KluV3etPdqzAld+TMQVajE78mRsHdhJ4FgySP92kcHb3tiU005neJwt0K/Qi7lnMWfiYvJ+/12/38te6fN/rviVFH/KAQAAAAAAAACu017uFjEXCgXjjSEHf1N79CX340XNDU7qvz6f1TbSL6tNzttrrJkcP64F9XXGO6xc2wjqK9qodiWrrZ7X/v5wtupyP33+J0vXfXkAAAAAAAAAcJX+AFBLAwQUAAAACADvBEddQ7+mowQAAAACAAAABQAAAG1lZGlhq64FAFBLAQIUAxQAAAAIAO8ER12X+/KtLgIAAABAAAAQAAAAAAAAAAAAAACkgQAAAABjb2xsZWN0aW9uLmFua2kyUEsBAhQDFAAAAAgA7wRHXUO/pqMEAAAAAgAAAAUAAAAAAAAAAAAAAIABXAIAAG1lZGlhUEsFBgAAAAACAAIAcQAAAIMCAAAAAA=="
    private static let modernPackage = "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"
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
