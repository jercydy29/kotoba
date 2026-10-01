import StoreKit
import StoreKitTest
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
