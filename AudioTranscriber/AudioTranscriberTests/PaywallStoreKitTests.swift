import StoreKit
import StoreKitTest
import UIKit
import XCTest
@testable import AudioTranscriber

/// Purchase states behind the paywall, exercised with the local `Kotoba.storekit`
/// configuration through StoreKit Testing. No App Store purchase is made.
@MainActor
final class PaywallStoreKitTests: XCTestCase {
    private var session: SKTestSession!
    private var savedSubscribedFlag: Any?

    override func setUp() async throws {
        let configuration = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("AudioTranscriber/Kotoba.storekit")
        session = try SKTestSession(contentsOf: configuration)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        savedSubscribedFlag = UserDefaults.standard.object(forKey: "isSubscribed")
    }

    override func tearDown() async throws {
        session.clearTransactions()
        session.askToBuyEnabled = false
        session.failTransactionsEnabled = false
        session.timeRate = .realTime
        if let savedSubscribedFlag {
            UserDefaults.standard.set(savedSubscribedFlag, forKey: "isSubscribed")
        } else {
            UserDefaults.standard.removeObject(forKey: "isSubscribed")
        }
    }

    func testLoadsBothPlansWithLocalizedPricesAndVerifiedTrialEligibility() async throws {
        let manager = StoreKitManager()
        await waitForProducts(manager)

        let monthly = try XCTUnwrap(manager.monthlyProduct)
        let yearly = try XCTUnwrap(manager.yearlyProduct)
        XCTAssertEqual(monthly.displayPrice, "$6.99")
        XCTAssertEqual(yearly.displayPrice, "$39.99")
        XCTAssertEqual(monthly.subscription?.introductoryOffer?.paymentMode, .freeTrial)
        XCTAssertNil(yearly.subscription?.introductoryOffer)
        XCTAssertTrue(manager.introOfferEligible)
        XCTAssertNotNil(manager.freeTrial(for: monthly))
        XCTAssertNil(manager.freeTrial(for: yearly))
        XCTAssertNil(manager.productLoadError)
    }

    func testCompletedPurchaseGrantsVerifiedEntitlement() async throws {
        let manager = StoreKitManager()
        await waitForProducts(manager)
        let monthly = try XCTUnwrap(manager.monthlyProduct)

        let purchased = await manager.purchase(monthly)

        XCTAssertTrue(purchased)
        XCTAssertTrue(manager.isEntitled)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: "isSubscribed"))
        XCTAssertFalse(manager.purchaseInFlight)
    }

    func testAskToBuyReportsPendingApprovalWithoutEntitlement() async throws {
        session.askToBuyEnabled = true
        let manager = StoreKitManager()
        await waitForProducts(manager)
        let yearly = try XCTUnwrap(manager.yearlyProduct)

        let purchased = await manager.purchase(yearly)

        XCTAssertFalse(purchased)
        XCTAssertFalse(manager.isEntitled)
        XCTAssertEqual(manager.lastErrorMessage, "Purchase is pending approval.")
    }

    func testFailedTransactionReportsFailureWithoutEntitlement() async throws {
        session.failTransactionsEnabled = true
        let manager = StoreKitManager()
        await waitForProducts(manager)
        let monthly = try XCTUnwrap(manager.monthlyProduct)

        let purchased = await manager.purchase(monthly)

        XCTAssertFalse(purchased)
        XCTAssertFalse(manager.isEntitled)
        XCTAssertNotNil(manager.lastErrorMessage)
        XCTAssertFalse(manager.purchaseInFlight)
    }

    func testSubscriptionEndingWhileTheAppIsOpenDropsPro() async throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("Ten-second renewals need iOS 16.4") }
        // Every subscription period lasts ten seconds, and this one won't renew.
        session.timeRate = .oneRenewalEveryTenSeconds
        let manager = StoreKitManager()
        await waitForProducts(manager)
        let yearly = try XCTUnwrap(manager.yearlyProduct)
        let purchased = await manager.purchase(yearly)
        XCTAssertTrue(purchased)
        var transactionID: UInt64?
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result { transactionID = transaction.id }
        }
        try session.disableAutoRenewForTransaction(identifier: UInt(try XCTUnwrap(transactionID)))
        let proofWhileActive = await AppAttestClient.currentSubscription()
        XCTAssertNotNil(proofWhileActive)

        // Nothing else happens: no relaunch, no return to the app, no server reply.
        await waitUntil(seconds: 25) { !manager.isEntitled }

        XCTAssertFalse(manager.isEntitled)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "isSubscribed"))
        let proofAfterEnd = await AppAttestClient.currentSubscription()
        XCTAssertNil(proofAfterEnd)
    }

    func testServerFindingNoSubscriptionRechecksPro() async throws {
        let manager = try await purchasedYearlyThenCleared()

        StoreKitManager.noteServerError(detail: "free_quota_exhausted")
        await waitUntil(seconds: 5) { !manager.isEntitled }

        XCTAssertFalse(manager.isEntitled)
    }

    func testReturningToTheAppRechecksPro() async throws {
        let manager = try await purchasedYearlyThenCleared()

        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await waitUntil(seconds: 5) { !manager.isEntitled }

        XCTAssertFalse(manager.isEntitled)
    }

    func testOnlyFreeUserServerErrorsAskForARecheck() {
        let recheck = XCTNSNotificationExpectation(name: StoreKitManager.serverFoundNoSubscription)
        StoreKitManager.noteServerError(detail: "subscription_inactive")
        wait(for: [recheck], timeout: 1)

        let noRecheck = XCTNSNotificationExpectation(name: StoreKitManager.serverFoundNoSubscription)
        noRecheck.isInverted = true
        StoreKitManager.noteServerError(detail: "rate_limited")
        StoreKitManager.noteServerError(detail: nil)
        wait(for: [noRecheck], timeout: 0.5)
    }

    /// A Pro manager whose purchase is then removed without a transaction update, so it still
    /// shows Pro until something makes it recheck.
    private func purchasedYearlyThenCleared() async throws -> StoreKitManager {
        let manager = StoreKitManager()
        await waitForProducts(manager)
        let yearly = try XCTUnwrap(manager.yearlyProduct)
        // The StoreKit test session occasionally fails a purchase right after the previous
        // test cleared its transactions; one retry keeps that from failing the test.
        var purchased = await manager.purchase(yearly)
        if !purchased { purchased = await manager.purchase(yearly) }
        XCTAssertTrue(purchased)
        session.clearTransactions()
        try? await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(manager.isEntitled, "Expected Pro to stay until a recheck")
        return manager
    }

    private func waitUntil(seconds: Int, _ condition: () -> Bool) async {
        for _ in 0..<(seconds * 10) where !condition() {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// `StoreKitManager` starts loading in `init`; wait for that load (or a retry) to finish.
    private func waitForProducts(_ manager: StoreKitManager) async {
        for _ in 0..<100 {
            if !manager.isLoadingProducts {
                if manager.monthlyProduct != nil && manager.yearlyProduct != nil { return }
                await manager.loadProducts()
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }
}

/// Buying Pro clears limit messages that only applied to the free plan, and nothing else.
@MainActor
final class PlanLimitMessageTests: XCTestCase {
    private let quotaMessage = "Your five free translations are used for today."

    func testBuyingProClearsTheFreeTranslationLimitMessage() {
        let translation = TranslationService()
        translation.showServerError(quotaMessage, detail: "free_quota_exhausted")

        translation.clearPlanLimitError()

        XCTAssertNil(translation.errorMessage)
    }

    func testBuyingProClearsSuggestionAndCoachLimitMessages() {
        let suggestions = SuggestReplyService()
        suggestions.showServerError("Daily suggestion limit reached. Please try again tomorrow.", detail: "rate_limited")
        let coach = ReplyCoachService()
        coach.showServerError("This subscription is no longer active.", detail: "subscription_inactive")

        suggestions.clearPlanLimitError()
        coach.clearPlanLimitError()

        XCTAssertNil(suggestions.errorMessage)
        XCTAssertNil(coach.errorMessage)
    }

    func testBuyingProKeepsOtherErrors() {
        let translation = TranslationService()
        translation.showServerError("Text exceeds 500 character limit", detail: nil)
        translation.clearPlanLimitError()
        XCTAssertEqual(translation.errorMessage, "Text exceeds 500 character limit")

        // A newer error that replaced the limit message stays too.
        translation.showServerError(quotaMessage, detail: "free_quota_exhausted")
        translation.errorMessage = "No response from server."
        translation.clearPlanLimitError()
        XCTAssertEqual(translation.errorMessage, "No response from server.")
    }
}
