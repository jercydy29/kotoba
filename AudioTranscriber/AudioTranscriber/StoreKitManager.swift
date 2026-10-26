import Foundation
import StoreKit
import UIKit

@MainActor
final class StoreKitManager: ObservableObject {
    static let monthlyProductID = "kotoba.pro.monthly"
    static let yearlyProductID = "kotoba.pro.yearly"
    static let allProductIDs: [String] = [monthlyProductID, yearlyProductID]

    private static let subscribedKey = "isSubscribed"

    /// Posted when the server finds no active subscription on a request, so the app rechecks
    /// its own instead of showing Pro until the next launch.
    nonisolated static let serverFoundNoSubscription = Notification.Name("KotobaServerFoundNoSubscription")

    /// Server error details whose messages depend on the plan, so buying Pro clears them.
    nonisolated static func isPlanLimitError(detail: Any?) -> Bool {
        guard let detail = detail as? String else { return false }
        return ["free_quota_exhausted", "subscription_inactive", "rate_limited"].contains(detail)
    }

    /// Server error details that mean the request was treated as a free user's.
    nonisolated static func noteServerError(detail: Any?) {
        guard let detail = detail as? String,
              ["free_quota_exhausted", "subscription_inactive"].contains(detail) else { return }
        NotificationCenter.default.post(name: serverFoundNoSubscription, object: nil)
    }

    @Published private(set) var monthlyProduct: Product?
    @Published private(set) var yearlyProduct: Product?
    @Published private(set) var isEntitled: Bool = false
    @Published private(set) var isLoadingProducts: Bool = false
    @Published private(set) var purchaseInFlight: Bool = false
    /// Whether this Apple ID can still use the group's introductory offer (one per subscription group).
    @Published private(set) var introOfferEligible = false
    @Published private(set) var productLoadError: String?
    @Published var lastErrorMessage: String?

    private var updatesTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init() {
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(transactionResult: result, finishOnSuccess: true)
            }
        }

        // An ending subscription produces no transaction update, so recheck whenever the app
        // returns and whenever the server treats a request as free.
        for name in [UIApplication.didBecomeActiveNotification, Self.serverFoundNoSubscription] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refreshEntitlements() }
            })
        }

        Task { await loadProducts() }
        Task { await refreshEntitlements() }
    }

    deinit {
        updatesTask?.cancel()
        expiryTask?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Public

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        productLoadError = nil
        introOfferEligible = false
        defer { isLoadingProducts = false }
        do {
            let products = try await Product.products(for: Self.allProductIDs)
            monthlyProduct = nil
            yearlyProduct = nil
            for product in products {
                switch product.id {
                case Self.monthlyProductID: monthlyProduct = product
                case Self.yearlyProductID: yearlyProduct = product
                default: break
                }
            }
            await refreshIntroOfferEligibility()
            if monthlyProduct == nil && yearlyProduct == nil {
                productLoadError = "Plans aren't available right now. Please try again."
            } else if monthlyProduct == nil || yearlyProduct == nil {
                productLoadError = "Some subscription options are unavailable. Please try again."
            }
        } catch {
            productLoadError = "Could not load subscription options. Check your connection."
        }
    }

    func purchase(_ product: Product) async -> Bool {
        purchaseInFlight = true
        defer { purchaseInFlight = false }
        lastErrorMessage = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                return await handle(transactionResult: verification, finishOnSuccess: true)
            case .userCancelled:
                return false
            case .pending:
                lastErrorMessage = "Purchase is pending approval."
                return false
            @unknown default:
                return false
            }
        } catch {
            lastErrorMessage = "Purchase failed. Please try again."
            return false
        }
    }

    func restore() async -> Bool {
        purchaseInFlight = true
        defer { purchaseInFlight = false }
        lastErrorMessage = nil
        do {
            try await AppStore.sync()
        } catch {
            lastErrorMessage = "Restore failed. Please try again."
            return false
        }
        await refreshEntitlements()
        if !isEntitled {
            lastErrorMessage = "No active subscription found."
        }
        return isEntitled
    }

    func refreshEntitlements() async {
        var entitled = false
        var latestExpiry: Date?
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.allProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil,
               !(transaction.isUpgraded) {
                entitled = true
                if let expiry = transaction.expirationDate {
                    latestExpiry = max(latestExpiry ?? expiry, expiry)
                }
            }
        }
        #if DEBUG
        // Shows Pro in simulators, which cannot buy it; the server still treats requests as free.
        // Turn on by writing it to the app container's plist, not the global domain:
        // `xcrun simctl spawn booted defaults write "$(xcrun simctl get_app_container booted com.jercydy.kotoba data)/Library/Preferences/com.jercydy.kotoba.plist" KotobaDebugForcePro -bool YES`.
        if UserDefaults.standard.bool(forKey: "KotobaDebugForcePro") { entitled = true }
        #endif
        isEntitled = entitled
        syncFlag()
        scheduleRefresh(after: latestExpiry)
        await refreshIntroOfferEligibility()
    }

    /// The free trial this Apple ID can start on `product`, if App Store Connect gives it one.
    /// Which plan carries the trial is configured in App Store Connect, not here.
    func freeTrial(for product: Product?) -> Product.SubscriptionOffer? {
        guard introOfferEligible,
              let offer = product?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return offer
    }

    // MARK: - Private

    private func refreshIntroOfferEligibility() async {
        let products = [monthlyProduct, yearlyProduct].compactMap { $0 }
        guard let subscription = products.first(where: { $0.subscription?.introductoryOffer?.paymentMode == .freeTrial })?.subscription else {
            introOfferEligible = false
            return
        }
        introOfferEligible = await subscription.isEligibleForIntroOffer
    }

    @discardableResult
    private func handle(transactionResult: VerificationResult<Transaction>, finishOnSuccess: Bool) async -> Bool {
        switch transactionResult {
        case .verified(let transaction):
            if finishOnSuccess { await transaction.finish() }
            await refreshEntitlements()
            return isEntitled
        case .unverified:
            lastErrorMessage = "Could not verify your purchase."
            return false
        }
    }

    /// Rechecks just after the subscription is due to end while the app is open. A renewal
    /// arrives through `Transaction.updates`; an expiry only shows up on the next check.
    private func scheduleRefresh(after expiry: Date?) {
        expiryTask?.cancel()
        // A past expiry that is still entitled (billing grace) waits for the other triggers.
        guard let expiry, expiry > Date() else { return }
        let nanoseconds = UInt64((expiry.timeIntervalSinceNow + 2) * 1_000_000_000)
        expiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            await self?.refreshEntitlements()
        }
    }

    private func syncFlag() {
        UserDefaults.standard.set(isEntitled, forKey: Self.subscribedKey)
    }
}

// MARK: - Subscription links

/// Legal and account destinations shown wherever Kotoba Pro is sold or managed.
enum SubscriptionLinks {
    /// Apple's standard licensed application end user license agreement.
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyPolicy = URL(string: "https://kotobajapanese.com/privacy")!
    private static let appStoreSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!

    /// Kotoba's numeric Apple ID from App Store Connect (App Information › Apple ID).
    /// The rating row stays hidden until it is set, so no placeholder ships.
    static let appStoreID: String? = "6817398004"
    static var writeReview: URL? {
        appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)?action=write-review") }
    }

    /// Apple's in-app subscription management sheet, or the App Store's subscriptions
    /// page when the sheet cannot be shown.
    @MainActor
    static func showManageSubscriptions() async {
        let scene = UIApplication.shared.connectedScenes
            .first { $0.activationState == .foregroundActive } as? UIWindowScene
        if let scene {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                return
            } catch {}
        }
        await UIApplication.shared.open(appStoreSubscriptions)
    }
}
