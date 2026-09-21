import Foundation
import StoreKit

@MainActor
final class StoreKitManager: ObservableObject {
    static let monthlyProductID = "kotoba.pro.monthly"
    static let yearlyProductID = "kotoba.pro.yearly"
    static let allProductIDs: [String] = [monthlyProductID, yearlyProductID]

    private static let subscribedKey = "isSubscribed"
    private static let debugOverrideKey = "debugProOverride"

    @Published private(set) var monthlyProduct: Product?
    @Published private(set) var yearlyProduct: Product?
    @Published private(set) var isEntitled: Bool = false
    @Published private(set) var isLoadingProducts: Bool = false
    @Published private(set) var purchaseInFlight: Bool = false
    @Published private(set) var yearlyTrialEligible = false
    @Published private(set) var productLoadError: String?
    @Published var lastErrorMessage: String?

    #if DEBUG
    @Published var debugOverride: Bool {
        didSet {
            UserDefaults.standard.set(debugOverride, forKey: Self.debugOverrideKey)
            syncFlag()
        }
    }
    #endif

    private var updatesTask: Task<Void, Never>?

    init() {
        #if DEBUG
        self.debugOverride = UserDefaults.standard.bool(forKey: Self.debugOverrideKey)
        #endif

        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(transactionResult: result, finishOnSuccess: true)
            }
        }

        Task { await loadProducts() }
        Task { await refreshEntitlements() }
    }

    deinit { updatesTask?.cancel() }

    // MARK: - Public

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        productLoadError = nil
        yearlyTrialEligible = false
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
            if let subscription = yearlyProduct?.subscription,
               subscription.introductoryOffer?.paymentMode == .freeTrial {
                yearlyTrialEligible = await subscription.isEligibleForIntroOffer
            }
            if monthlyProduct == nil || yearlyProduct == nil {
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
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.allProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil,
               !(transaction.isUpgraded) {
                entitled = true
            }
        }
        isEntitled = entitled
        syncFlag()
        if let subscription = yearlyProduct?.subscription,
           subscription.introductoryOffer?.paymentMode == .freeTrial {
            yearlyTrialEligible = await subscription.isEligibleForIntroOffer
        } else {
            yearlyTrialEligible = false
        }
    }

    // MARK: - Private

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

    private func syncFlag() {
        let effective: Bool = {
            #if DEBUG
            return isEntitled || debugOverride
            #else
            return isEntitled
            #endif
        }()
        UserDefaults.standard.set(effective, forKey: Self.subscribedKey)
    }
}
