import SwiftUI
import StoreKit

struct PaywallView: View {
    /// After onboarding: adds "Continue with Free" and starts on the plan with a free trial.
    var offersFreePlan = false

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var storeKit: StoreKitManager
    @State private var selectedPlan: Plan = .monthly
    @State private var showRestoreEmptyAlert = false
    @State private var purchaseErrorMessage: String?

    private enum Plan { case monthly, yearly }

    private var selectedProduct: Product? {
        switch selectedPlan {
        case .monthly: return storeKit.monthlyProduct
        case .yearly: return storeKit.yearlyProduct
        }
    }

    private var canPurchase: Bool {
        selectedProduct != nil && !storeKit.purchaseInFlight
    }

    private var hasAnyProduct: Bool {
        storeKit.monthlyProduct != nil || storeKit.yearlyProduct != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Kotoba Pro")
                        .kotobaFont(.rootTitle)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)

                    Text("Every learning tool in Kotoba, with no daily translation limit.")
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(features.enumerated()), id: \.element.title) { index, feature in
                        if index > 0 {
                            KotobaSeparator(leading: 34)
                        }
                        featureRow(feature)
                    }
                }

                plansSection

                VStack(alignment: .leading, spacing: 8) {
                    Text("Subscriptions renew automatically unless cancelled at least 24 hours before the current period ends. Unlimited translations still include protective limits against automated abuse.")
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Restore Purchases") {
                        Task { await runRestore() }
                    }
                    .buttonStyle(.kotobaTertiary)
                    .disabled(storeKit.purchaseInFlight)

                    FlowLayout(spacing: 16) {
                        Button {
                            Task { await SubscriptionLinks.showManageSubscriptions() }
                        } label: {
                            KotobaLinkLabel(title: "Manage subscription", icon: nil)
                        }
                        .accessibilityHint("Opens your App Store subscriptions")

                        Link(destination: SubscriptionLinks.termsOfUse) {
                            KotobaLinkLabel(title: "Terms of Use", icon: .externalLink)
                        }
                        .accessibilityHint("Opens in Safari")

                        Link(destination: SubscriptionLinks.privacyPolicy) {
                            KotobaLinkLabel(title: "Privacy Policy", icon: .externalLink)
                        }
                        .accessibilityHint("Opens in Safari")
                    }
                    .buttonStyle(.plain)
                }
            }
            .kotobaReadingWidth()
            .kotobaPageInsets()
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(KotobaTheme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Spacer()
                KotobaIconButton(icon: .close, label: "Close", size: 20) {
                    dismiss()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .background(KotobaTheme.canvas)
        }
        .onChange(of: storeKit.isEntitled) { entitled in
            if entitled { dismiss() }
        }
        .onChange(of: storeKit.isLoadingProducts) { isLoading in
            if !isLoading { selectAvailablePlanIfNeeded() }
        }
        .onChange(of: storeKit.introOfferEligible) { _ in
            selectTrialPlanIfOffered()
        }
        .task {
            if storeKit.monthlyProduct == nil || storeKit.yearlyProduct == nil {
                await storeKit.loadProducts()
            }
            selectAvailablePlanIfNeeded()
            selectTrialPlanIfOffered()
        }
        .alert("No purchase found", isPresented: $showRestoreEmptyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("We couldn't find an active subscription on this Apple ID.")
        }
        .alert(purchaseAlertTitle,
               isPresented: Binding(
                get: { purchaseErrorMessage != nil },
                set: { if !$0 { purchaseErrorMessage = nil } })) {
            Button("OK", role: .cancel) { purchaseErrorMessage = nil }
        } message: {
            Text(purchaseErrorMessage ?? "")
        }
    }

    // MARK: - Plans

    @ViewBuilder
    private var plansSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            KotobaSectionHeading("Choose a plan")

            if storeKit.isLoadingProducts && !hasAnyProduct {
                KotobaLoadingLine(text: "Loading plans…")
                    .frame(minHeight: 44, alignment: .leading)
            } else if hasAnyProduct {
                VStack(spacing: 8) {
                    planRow(plan: .yearly, product: storeKit.yearlyProduct, detail: yearlyDetail)
                    planRow(plan: .monthly, product: storeKit.monthlyProduct, detail: monthlyDetail)
                }
            }

            if let message = storeKit.productLoadError {
                KotobaCallout(icon: .warning, tone: .warning) {
                    Text(message)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if hasAnyProduct {
                        Button {
                            Task { await storeKit.loadProducts() }
                        } label: {
                            KotobaLinkLabel(title: "Retry loading plans", icon: .retry)
                        }
                        .buttonStyle(.plain)
                        .disabled(storeKit.isLoadingProducts)
                    }
                }
            }

            if selectedProduct != nil {
                Button {
                    Task { await runPurchase() }
                } label: {
                    HStack(spacing: 8) {
                        if storeKit.purchaseInFlight {
                            ProgressView()
                                .controlSize(.small)
                                .tint(KotobaTheme.textSecondary)
                        }
                        Text(continueLabel)
                    }
                }
                .buttonStyle(.kotobaPrimary)
                .disabled(!canPurchase)
                .padding(.top, 4)
            } else if !storeKit.isLoadingProducts {
                Button {
                    Task { await storeKit.loadProducts() }
                } label: {
                    Label("Retry loading plans", icon: .retry)
                }
                .buttonStyle(.kotobaPrimary)
                .padding(.top, 4)
            }

            if offersFreePlan {
                VStack(spacing: 2) {
                    Button("Continue with Free") { dismiss() }
                        .buttonStyle(.kotobaTertiary)
                        .disabled(storeKit.purchaseInFlight)
                    Text("\(FreeTranslationQuota.defaultLimit) translations a day. Upgrade anytime in Settings.")
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func planRow(plan: Plan, product: Product?, detail: String?) -> some View {
        let isSelected = selectedPlan == plan && product != nil
        let title = plan == .yearly ? "Yearly" : "Monthly"
        let priceText = product?.displayPrice ?? "Unavailable"
        let periodText = product.map { periodLabel(for: $0) } ?? ""

        return Button {
            selectedPlan = plan
        } label: {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(isSelected ? KotobaTheme.textPrimary : KotobaTheme.controlBorder, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                    if isSelected {
                        Circle()
                            .fill(KotobaTheme.textPrimary)
                            .frame(width: 10, height: 10)
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .kotobaFont(.listTitle, weight: .semibold)
                        .foregroundStyle(product == nil ? KotobaTheme.textSecondary : KotobaTheme.textPrimary)
                    if let detail {
                        Text(detail)
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(priceText)
                        .kotobaFont(.listTitle, weight: .semibold)
                        .foregroundStyle(product == nil ? KotobaTheme.textSecondary : KotobaTheme.textPrimary)
                    if !periodText.isEmpty {
                        Text(periodText)
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                    }
                }
            }
            .padding(14)
            .frame(minHeight: 56)
            .background(isSelected ? KotobaTheme.surfaceSelected : KotobaTheme.canvas,
                        in: RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous)
                    .strokeBorder(isSelected ? KotobaTheme.textPrimary : KotobaTheme.controlBorder,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(product == nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([title, product == nil ? "Unavailable" : "\(priceText) \(periodText)", detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(product == nil ? "" : "Selects this plan. Purchase with the button below.")
    }

    private func selectAvailablePlanIfNeeded() {
        guard selectedProduct == nil else { return }
        if storeKit.monthlyProduct != nil {
            selectedPlan = .monthly
        } else if storeKit.yearlyProduct != nil {
            selectedPlan = .yearly
        }
    }

    /// After onboarding the free trial leads, so the plan that carries it starts selected.
    private func selectTrialPlanIfOffered() {
        guard offersFreePlan else { return }
        if storeKit.freeTrial(for: storeKit.yearlyProduct) != nil {
            selectedPlan = .yearly
        } else if storeKit.freeTrial(for: storeKit.monthlyProduct) != nil {
            selectedPlan = .monthly
        }
    }

    // MARK: - Actions

    private func runPurchase() async {
        guard let product = selectedProduct else { return }
        let ok = await storeKit.purchase(product)
        if !ok, let msg = storeKit.lastErrorMessage {
            purchaseErrorMessage = msg
        }
    }

    private func runRestore() async {
        let ok = await storeKit.restore()
        if !ok {
            if let msg = storeKit.lastErrorMessage {
                purchaseErrorMessage = msg
            } else {
                showRestoreEmptyAlert = true
            }
        }
    }

    private var purchaseAlertTitle: String {
        guard let message = purchaseErrorMessage else { return "Purchase issue" }
        if message.localizedCaseInsensitiveContains("pending") { return "Purchase pending" }
        if message.localizedCaseInsensitiveContains("no active subscription") { return "No purchase found" }
        return "Purchase issue"
    }

    private var continueLabel: String {
        if storeKit.purchaseInFlight { return "Working…" }
        if storeKit.freeTrial(for: selectedProduct) != nil {
            return "Start free trial"
        }
        return selectedPlan == .yearly ? "Continue with Yearly" : "Continue with Monthly"
    }

    /// The yearly price expressed per month, from the loaded product in its own currency,
    /// or its free trial when StoreKit reports that this Apple ID is eligible for one.
    private var yearlyDetail: String? {
        guard let yearly = storeKit.yearlyProduct else { return nil }
        if let trial = storeKit.freeTrial(for: yearly) {
            return "\(trialDescription(trial.period)) free trial, then \(yearly.displayPrice) per year"
        }
        let perMonth = yearly.priceFormatStyle.format(yearly.price / 12)
        return "About \(perMonth) per month, billed yearly"
    }

    /// The monthly plan's free trial, when it has one this Apple ID is eligible for.
    private var monthlyDetail: String? {
        guard let monthly = storeKit.monthlyProduct,
              let trial = storeKit.freeTrial(for: monthly) else { return nil }
        return "\(trialDescription(trial.period)) free trial, then \(monthly.displayPrice) per month"
    }

    /// "7-day", "1-week", "1-month": the trial length from StoreKit's actual offer period.
    private func trialDescription(_ period: Product.SubscriptionPeriod) -> String {
        let unit: String
        switch period.unit {
        case .day: unit = "day"
        case .week: unit = "week"
        case .month: unit = "month"
        case .year: unit = "year"
        @unknown default: unit = "period"
        }
        return "\(period.value)-\(unit)"
    }

    // MARK: - Features

    private struct Feature {
        let icon: KotobaIcon
        let title: String
        let subtitle: String
    }

    private let features: [Feature] = [
        Feature(icon: .infinity, title: "Unlimited translations", subtitle: "No daily translation limit"),
        Feature(icon: .heart, title: "Save favorites and words", subtitle: "Build your personal phrase collection"),
        Feature(icon: .cards, title: "Flashcards", subtitle: "Review saved words with custom study cards"),
        Feature(icon: .sliders, title: "Custom context", subtitle: "Guide tone, setting, and phrasing"),
        Feature(icon: .conversation, title: "Reply coach", subtitle: "Practice natural follow-up replies"),
    ]

    private func featureRow(_ feature: Feature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            KotobaSymbol(feature.icon, size: 18)
                .foregroundStyle(KotobaTheme.textSecondary)
                .frame(minWidth: 20)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .kotobaFont(.listTitle)
                    .foregroundStyle(KotobaTheme.textPrimary)
                Text(feature.subtitle)
                    .kotobaFont(.listPreview)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func periodLabel(for product: Product) -> String {
        guard let unit = product.subscription?.subscriptionPeriod.unit else { return "" }
        switch unit {
        case .day: return "per day"
        case .week: return "per week"
        case .month: return "per month"
        case .year: return "per year"
        @unknown default: return ""
        }
    }
}

#if DEBUG
#Preview {
    PaywallView()
        .environmentObject(StoreKitManager())
        .preferredColorScheme(.dark)
}
#endif
