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

    func testFreeUserRoutesToMiniOnOverflowCreditsAfterPremiumSpent() {
        let quota = makeQuota(limit: 1)
        let overflow = makeOverflow(creditsPerAd: 2, adCap: 5)
        let gate = FeatureAccessGate(isSubscribed: false)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        // Premium quota spends first on the standard model.
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .standard)
        // Premium exhausted, no credits yet -> offer an ad.
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .needsReward)

        // Watching an ad grants credits, which then route to the mini model.
        XCTAssertEqual(overflow.grantAdReward(on: today), 2)
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .mini)
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .mini)
        // Credits used up -> ad offer again.
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .needsReward)
    }

    func testFreeUserHitsPaywallWhenAdCapReachedWithNoCredits() {
        let quota = makeQuota(limit: 0)
        let overflow = makeOverflow(creditsPerAd: 1, adCap: 2)
        let gate = FeatureAccessGate(isSubscribed: false)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        // Burn both allowed ads and their single credits.
        for _ in 0..<2 {
            XCTAssertEqual(overflow.grantAdReward(on: today), 1)
            XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .mini)
        }

        // Ad cap reached and no credits left -> paywall, and further ads grant nothing.
        XCTAssertEqual(overflow.grantAdReward(on: today), 0)
        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .paywall)
    }

    func testOverflowResetsOnNextCalendarDay() {
        let overflow = makeOverflow(creditsPerAd: 3, adCap: 1)
        let day1 = makeDate(year: 2026, month: 5, day: 18, hour: 23)
        let day2 = makeDate(year: 2026, month: 5, day: 19, hour: 1)

        XCTAssertEqual(overflow.grantAdReward(on: day1), 3)
        XCTAssertEqual(overflow.grantAdReward(on: day1), 0) // cap hit
        XCTAssertEqual(overflow.creditsRemaining(on: day1), 3)

        // New day clears credits and the ad count.
        XCTAssertEqual(overflow.creditsRemaining(on: day2), 0)
        XCTAssertTrue(overflow.canWatchAd(on: day2))
        XCTAssertEqual(overflow.grantAdReward(on: day2), 3)
    }

    func testSubscribedUserAlwaysRoutesStandardWithoutConsuming() {
        let quota = makeQuota(limit: 0)
        let overflow = makeOverflow(creditsPerAd: 3, adCap: 5)
        let gate = FeatureAccessGate(isSubscribed: true)
        let today = makeDate(year: 2026, month: 5, day: 18, hour: 9)

        XCTAssertEqual(gate.consumeForTranslation(quota: quota, overflow: overflow, on: today), .standard)
        XCTAssertEqual(overflow.creditsRemaining(on: today), 0)
        XCTAssertTrue(overflow.canWatchAd(on: today)) // no ad spent
    }

    func testSelectionDoesNotSpendCreditsUntilSuccess() {
        let gate = FeatureAccessGate(isSubscribed: false)
        let quota = makeQuota(limit: 1)
        let overflow = makeOverflow(creditsPerAd: 1, adCap: 1)
        let today = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(gate.routeForTranslation(quota: quota, overflow: overflow, on: today), .standard)
        // A failed or cancelled request has no success callback.
        XCTAssertEqual(quota.count(on: today), 0)
        XCTAssertEqual(gate.routeForTranslation(quota: quota, overflow: overflow, on: today), .standard)
        gate.recordSuccessfulTranslation(route: .standard, quota: quota, overflow: overflow, on: today)
        XCTAssertEqual(quota.count(on: today), 1)
        overflow.grantAdReward(on: today)
        XCTAssertEqual(gate.routeForTranslation(quota: quota, overflow: overflow, on: today), .mini)
        XCTAssertEqual(overflow.creditsRemaining(on: today), 1)
        gate.recordSuccessfulTranslation(route: .mini, quota: quota, overflow: overflow, on: today)
        XCTAssertEqual(overflow.creditsRemaining(on: today), 0)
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

    private func makeOverflow(creditsPerAd: Int, adCap: Int) -> RewardedOverflow {
        RewardedOverflow(
            creditsPerAd: creditsPerAd,
            adCap: adCap,
            defaults: defaults,
            calendar: calendar,
            creditsKey: "testOverflowCredits",
            adsWatchedKey: "testOverflowAdsWatched",
            dayKey: "testOverflowDay"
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
