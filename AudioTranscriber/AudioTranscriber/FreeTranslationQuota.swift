import Foundation

struct FreeTranslationQuota {
    static let defaultLimit = 5
    static var quotaCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    struct State: Equatable {
        let count: Int
        let limit: Int
        let dayIdentifier: String

        var usesRemaining: Int {
            max(limit - count, 0)
        }
    }

    private let limit: Int
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let countKey: String
    private let dayKey: String

    init(
        limit: Int = Self.defaultLimit,
        defaults: UserDefaults = .standard,
        calendar: Calendar = FreeTranslationQuota.quotaCalendar,
        countKey: String = "translationCount",
        dayKey: String = "translationCountDay"
    ) {
        self.limit = max(limit, 0)
        self.defaults = defaults
        self.calendar = calendar
        self.countKey = countKey
        self.dayKey = dayKey
    }

    @discardableResult
    func refresh(on date: Date = Date()) -> State {
        let today = dayIdentifier(for: date)

        if defaults.string(forKey: dayKey) != today {
            defaults.set(0, forKey: countKey)
            defaults.set(today, forKey: dayKey)
        }

        return State(
            count: max(defaults.integer(forKey: countKey), 0),
            limit: limit,
            dayIdentifier: today
        )
    }

    func count(on date: Date = Date()) -> Int {
        refresh(on: date).count
    }

    func usesRemaining(on date: Date = Date()) -> Int {
        refresh(on: date).usesRemaining
    }

    @discardableResult
    func consume(on date: Date = Date()) -> Bool {
        let state = refresh(on: date)
        guard state.count < limit else { return false }

        defaults.set(state.count + 1, forKey: countKey)
        return true
    }

    private func dayIdentifier(for date: Date) -> String {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        let era = components.era ?? 0
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return "\(era)-\(year)-\(month)-\(day)"
    }
}

/// Ad-rewarded overflow credits for free users. Once the daily premium quota
/// (`FreeTranslationQuota`) is spent, a free user can watch a rewarded ad to
/// earn a few extra translations that run on the cheaper mini model. Credits and
/// the ad count both reset each calendar day, and a daily ad cap bounds the cost
/// downside. Stored client-side, mirroring the existing quota's trust model.
struct RewardedOverflow {
    static let creditsPerAd = 3
    static let dailyAdCap = 5

    struct State: Equatable {
        let credits: Int
        let adsWatched: Int
        let adCap: Int
        let dayIdentifier: String

        var adsRemaining: Int { max(adCap - adsWatched, 0) }
        var canWatchAd: Bool { adsRemaining > 0 }
    }

    private let creditsPerAd: Int
    private let adCap: Int
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let creditsKey: String
    private let adsWatchedKey: String
    private let dayKey: String

    init(
        creditsPerAd: Int = Self.creditsPerAd,
        adCap: Int = Self.dailyAdCap,
        defaults: UserDefaults = .standard,
        calendar: Calendar = FreeTranslationQuota.quotaCalendar,
        creditsKey: String = "overflowCredits",
        adsWatchedKey: String = "overflowAdsWatched",
        dayKey: String = "overflowDay"
    ) {
        self.creditsPerAd = max(creditsPerAd, 0)
        self.adCap = max(adCap, 0)
        self.defaults = defaults
        self.calendar = calendar
        self.creditsKey = creditsKey
        self.adsWatchedKey = adsWatchedKey
        self.dayKey = dayKey
    }

    @discardableResult
    func refresh(on date: Date = Date()) -> State {
        let today = dayIdentifier(for: date)

        if defaults.string(forKey: dayKey) != today {
            defaults.set(0, forKey: creditsKey)
            defaults.set(0, forKey: adsWatchedKey)
            defaults.set(today, forKey: dayKey)
        }

        return State(
            credits: max(defaults.integer(forKey: creditsKey), 0),
            adsWatched: max(defaults.integer(forKey: adsWatchedKey), 0),
            adCap: adCap,
            dayIdentifier: today
        )
    }

    func creditsRemaining(on date: Date = Date()) -> Int {
        refresh(on: date).credits
    }

    func canWatchAd(on date: Date = Date()) -> Bool {
        refresh(on: date).canWatchAd
    }

    /// Spend one overflow credit. Returns false when none remain.
    @discardableResult
    func consumeCredit(on date: Date = Date()) -> Bool {
        let state = refresh(on: date)
        guard state.credits > 0 else { return false }

        defaults.set(state.credits - 1, forKey: creditsKey)
        return true
    }

    /// Record one watched ad and grant its credits. Returns the number of
    /// credits granted, or 0 when the daily ad cap is already reached.
    @discardableResult
    func grantAdReward(on date: Date = Date()) -> Int {
        let state = refresh(on: date)
        guard state.adsWatched < adCap else { return 0 }

        defaults.set(state.adsWatched + 1, forKey: adsWatchedKey)
        defaults.set(state.credits + creditsPerAd, forKey: creditsKey)
        return creditsPerAd
    }

    private func dayIdentifier(for date: Date) -> String {
        let components = calendar.dateComponents([.era, .year, .month, .day], from: date)
        let era = components.era ?? 0
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return "\(era)-\(year)-\(month)-\(day)"
    }
}

struct FeatureAccessGate {
    enum Decision: Equatable {
        case allowed
        case paywall
    }

    /// Which quota tier a free user's next translation should use, or what to
    /// offer when they're out of translations. Both tiers use the same server
    /// model; the tier only selects the rate limit.
    enum TranslationRoute: Equatable {
        case standard    // Pro user or daily premium quota
        case mini        // ad-rewarded overflow credit
        case needsReward // premium spent, but the user may watch an ad for more
        case paywall     // out of premium and overflow, ad cap reached
    }

    let isSubscribed: Bool

    func proFeatureDecision() -> Decision {
        isSubscribed ? .allowed : .paywall
    }

    func customContextDecision(for context: String) -> Decision {
        let trimmedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
        return isSubscribed || trimmedContext.isEmpty ? .allowed : .paywall
    }

    @discardableResult
    func consumeTranslationIfNeeded(
        consumeUsage: Bool,
        quota: FreeTranslationQuota,
        on date: Date = Date()
    ) -> Decision {
        guard consumeUsage, !isSubscribed else { return .allowed }
        return quota.consume(on: date) ? .allowed : .paywall
    }

    /// Select a tier without charging. Charge only after a complete response.
    func routeForTranslation(
        quota: FreeTranslationQuota,
        overflow: RewardedOverflow,
        on date: Date = Date()
    ) -> TranslationRoute {
        if isSubscribed || quota.usesRemaining(on: date) > 0 { return .standard }
        if overflow.creditsRemaining(on: date) > 0 { return .mini }
        return overflow.canWatchAd(on: date) ? .needsReward : .paywall
    }

    func recordSuccessfulTranslation(
        route: TranslationRoute,
        quota: FreeTranslationQuota,
        overflow: RewardedOverflow,
        on date: Date = Date()
    ) {
        guard !isSubscribed else { return }
        switch route {
        case .standard: quota.consume(on: date)
        case .mini: overflow.consumeCredit(on: date)
        case .needsReward, .paywall: break
        }
    }

    /// Pick the model tier for a free user's next translation and consume the
    /// matching bucket. Tries the daily premium quota first (standard model),
    /// then ad-rewarded overflow credits (mini model). When neither is
    /// available it consumes nothing and reports whether the user may still
    /// watch an ad (`needsReward`) or must upgrade (`paywall`). Pro users always
    /// route to `standard` without consuming anything.
    @discardableResult
    func consumeForTranslation(
        quota: FreeTranslationQuota,
        overflow: RewardedOverflow,
        on date: Date = Date()
    ) -> TranslationRoute {
        if isSubscribed { return .standard }
        if quota.consume(on: date) { return .standard }
        if overflow.consumeCredit(on: date) { return .mini }
        if overflow.canWatchAd(on: date) { return .needsReward }
        return .paywall
    }
}
