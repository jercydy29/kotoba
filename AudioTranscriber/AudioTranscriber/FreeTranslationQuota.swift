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

struct FeatureAccessGate {
    enum Decision: Equatable {
        case allowed
        case paywall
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

    /// Check the free quota without charging. Charge only after a complete response.
    func translationDecision(
        quota: FreeTranslationQuota,
        on date: Date = Date()
    ) -> Decision {
        isSubscribed || quota.usesRemaining(on: date) > 0 ? .allowed : .paywall
    }

    func recordSuccessfulTranslation(
        quota: FreeTranslationQuota,
        on date: Date = Date()
    ) {
        guard !isSubscribed else { return }
        quota.consume(on: date)
    }
}
