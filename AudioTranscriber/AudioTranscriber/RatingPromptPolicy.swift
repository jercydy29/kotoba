import Foundation

/// Decides when Kotoba asks for an App Store rating: once the user has had a few translations
/// succeed, and at most once per app version. A later version asks again only after two weeks
/// and as many new translations, following Apple's guidance to leave "a week or two" between
/// requests and ask again after more use. iOS also shows the alert no more than three times a
/// year. The owner chose three translations and these repeat rules on October 23, 2026, so a
/// free user is first asked while they still have free translations left that day.
struct RatingPromptPolicy {
    static let defaultThreshold = 3
    static let defaultMinimumIntervalBetweenRequests: TimeInterval = 14 * 24 * 60 * 60

    static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private let threshold: Int
    private let minimumIntervalBetweenRequests: TimeInterval
    private let defaults: UserDefaults
    private let countKey: String
    private let requestedVersionKey: String
    private let requestedDateKey: String
    private let countAtRequestKey: String

    init(
        threshold: Int = Self.defaultThreshold,
        minimumIntervalBetweenRequests: TimeInterval = Self.defaultMinimumIntervalBetweenRequests,
        defaults: UserDefaults = .standard,
        countKey: String = "ratingPromptSuccessfulTranslationCount",
        requestedVersionKey: String = "ratingPromptLastRequestedVersion",
        requestedDateKey: String = "ratingPromptLastRequestedDate",
        countAtRequestKey: String = "ratingPromptCountAtLastRequest"
    ) {
        self.threshold = max(threshold, 1)
        self.minimumIntervalBetweenRequests = max(minimumIntervalBetweenRequests, 0)
        self.defaults = defaults
        self.countKey = countKey
        self.requestedVersionKey = requestedVersionKey
        self.requestedDateKey = requestedDateKey
        self.countAtRequestKey = countAtRequestKey
    }

    /// Total across days and plans, unlike the free plan's daily count.
    var successfulTranslationCount: Int {
        max(defaults.integer(forKey: countKey), 0)
    }

    func recordSuccessfulTranslation() {
        defaults.set(successfulTranslationCount + 1, forKey: countKey)
    }

    func shouldRequestReview(appVersion: String, on date: Date = Date()) -> Bool {
        let count = successfulTranslationCount
        guard count >= threshold,
              defaults.string(forKey: requestedVersionKey) != appVersion else { return false }

        guard let lastRequestDate = defaults.object(forKey: requestedDateKey) as? Date else { return true }
        let countAtLastRequest = defaults.integer(forKey: countAtRequestKey)
        return date.timeIntervalSince(lastRequestDate) >= minimumIntervalBetweenRequests
            && count - countAtLastRequest >= threshold
    }

    func recordReviewRequest(appVersion: String, on date: Date = Date()) {
        defaults.set(appVersion, forKey: requestedVersionKey)
        defaults.set(date, forKey: requestedDateKey)
        defaults.set(successfulTranslationCount, forKey: countAtRequestKey)
    }
}
