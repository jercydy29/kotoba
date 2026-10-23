import XCTest
@testable import AudioTranscriber

final class RatingPromptPolicyTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()

        suiteName = "RatingPromptPolicyTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil

        super.tearDown()
    }

    func testDefaultsAreThreeTranslationsAndTwoWeeks() {
        XCTAssertEqual(RatingPromptPolicy.defaultThreshold, 3)
        XCTAssertEqual(RatingPromptPolicy.defaultMinimumIntervalBetweenRequests, 14 * day)
    }

    func testReviewIsNotRequestedBeforeThirdSuccessfulTranslation() {
        let policy = RatingPromptPolicy(defaults: defaults)

        XCTAssertFalse(policy.shouldRequestReview(appVersion: "1.0.1"))
        policy.recordSuccessfulTranslation()
        policy.recordSuccessfulTranslation()
        XCTAssertFalse(policy.shouldRequestReview(appVersion: "1.0.1"))

        policy.recordSuccessfulTranslation()
        XCTAssertTrue(policy.shouldRequestReview(appVersion: "1.0.1"))
    }

    func testReviewIsRequestedAtMostOncePerVersion() {
        let policy = RatingPromptPolicy(defaults: defaults)
        (0..<3).forEach { _ in policy.recordSuccessfulTranslation() }

        policy.recordReviewRequest(appVersion: "1.0.1")
        (0..<10).forEach { _ in policy.recordSuccessfulTranslation() }

        XCTAssertFalse(policy.shouldRequestReview(appVersion: "1.0.1"))
    }

    func testNewVersionAsksAgainAfterTwoWeeksAndThreeMoreTranslations() {
        let policy = RatingPromptPolicy(defaults: defaults)
        let firstRequest = Date(timeIntervalSince1970: 1_000_000)
        (0..<3).forEach { _ in policy.recordSuccessfulTranslation() }
        policy.recordReviewRequest(appVersion: "1.0.1", on: firstRequest)
        (0..<3).forEach { _ in policy.recordSuccessfulTranslation() }

        XCTAssertTrue(policy.shouldRequestReview(appVersion: "1.0.2", on: firstRequest.addingTimeInterval(14 * day)))
    }

    func testNewVersionWaitsTwoWeeksAfterLastRequest() {
        let policy = RatingPromptPolicy(defaults: defaults)
        let firstRequest = Date(timeIntervalSince1970: 1_000_000)
        (0..<3).forEach { _ in policy.recordSuccessfulTranslation() }
        policy.recordReviewRequest(appVersion: "1.0.1", on: firstRequest)
        (0..<10).forEach { _ in policy.recordSuccessfulTranslation() }

        XCTAssertFalse(policy.shouldRequestReview(appVersion: "1.0.2", on: firstRequest.addingTimeInterval(13 * day)))
        XCTAssertTrue(policy.shouldRequestReview(appVersion: "1.0.2", on: firstRequest.addingTimeInterval(14 * day)))
    }

    func testNewVersionWaitsForThreeTranslationsSinceLastRequest() {
        let policy = RatingPromptPolicy(defaults: defaults)
        let firstRequest = Date(timeIntervalSince1970: 1_000_000)
        let later = firstRequest.addingTimeInterval(30 * day)
        (0..<3).forEach { _ in policy.recordSuccessfulTranslation() }
        policy.recordReviewRequest(appVersion: "1.0.1", on: firstRequest)

        policy.recordSuccessfulTranslation()
        policy.recordSuccessfulTranslation()
        XCTAssertFalse(policy.shouldRequestReview(appVersion: "1.0.2", on: later))

        policy.recordSuccessfulTranslation()
        XCTAssertTrue(policy.shouldRequestReview(appVersion: "1.0.2", on: later))
    }

    func testCountAndLastRequestPersistAcrossInstances() {
        let firstRequest = Date(timeIntervalSince1970: 1_000_000)
        let first = RatingPromptPolicy(defaults: defaults)
        (0..<3).forEach { _ in first.recordSuccessfulTranslation() }
        first.recordReviewRequest(appVersion: "1.0.1", on: firstRequest)

        let relaunched = RatingPromptPolicy(defaults: defaults)
        (0..<3).forEach { _ in relaunched.recordSuccessfulTranslation() }

        XCTAssertEqual(relaunched.successfulTranslationCount, 6)
        XCTAssertFalse(relaunched.shouldRequestReview(appVersion: "1.0.1", on: firstRequest.addingTimeInterval(30 * day)))
        XCTAssertFalse(relaunched.shouldRequestReview(appVersion: "1.0.2", on: firstRequest.addingTimeInterval(13 * day)))
    }

    func testCountIsIndependentOfFreeDailyQuota() {
        let policy = RatingPromptPolicy(defaults: defaults)
        let quota = FreeTranslationQuota(defaults: defaults)
        let gate = FeatureAccessGate(isSubscribed: false)
        let dayOne = Date(timeIntervalSince1970: 0)
        let dayTwo = dayOne.addingTimeInterval(24 * 60 * 60)

        gate.recordSuccessfulTranslation(quota: quota, on: dayOne)
        policy.recordSuccessfulTranslation()
        gate.recordSuccessfulTranslation(quota: quota, on: dayOne)
        policy.recordSuccessfulTranslation()
        gate.recordSuccessfulTranslation(quota: quota, on: dayTwo)
        policy.recordSuccessfulTranslation()

        XCTAssertEqual(quota.count(on: dayTwo), 1)
        XCTAssertTrue(policy.shouldRequestReview(appVersion: "1.0.1"))
    }
}
