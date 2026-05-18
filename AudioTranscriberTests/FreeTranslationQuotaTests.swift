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
