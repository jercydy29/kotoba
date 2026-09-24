import SwiftUI
import StoreKit

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var storeKit: StoreKitManager
    @State private var selectedPlan: Plan = .yearly
    @State private var showRestoreEmptyAlert = false
    @State private var purchaseErrorMessage: String?
    @State private var showDictionarySheet = false

    private enum Plan { case monthly, yearly }

    private var cardMaterial: AnyShapeStyle { AppTheme.cardFill(for: colorScheme) }
    private var surfaceBorder: Color { AppTheme.surfaceBorder(for: colorScheme) }

    private var selectedProduct: Product? {
        switch selectedPlan {
        case .monthly: return storeKit.monthlyProduct
        case .yearly:  return storeKit.yearlyProduct
        }
    }

    private var canPurchase: Bool {
        selectedProduct != nil && !storeKit.purchaseInFlight
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            AppThemeBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    Spacer().frame(height: 12)

                    VStack(spacing: 8) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(AppTheme.heroFill(for: colorScheme))

                        Text("Kotoba Pro")
                            .font(.system(.largeTitle, design: .serif))
                            .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))

                        Text("Unlock the full experience")
                            .font(AppTypography.ui(size: 16, relativeTo: .body, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.bottom, 8)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(features, id: \.title) { feature in
                            if feature.title != features.first?.title {
                                Divider().opacity(0.3).padding(.horizontal, 16)
                            }
                            featureRow(icon: feature.icon, title: feature.title, subtitle: feature.subtitle)
                        }
                    }
                    .background(cardMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(surfaceBorder, lineWidth: 1)
                    }

                    if storeKit.isLoadingProducts && storeKit.monthlyProduct == nil && storeKit.yearlyProduct == nil {
                        ProgressView()
                            .padding(.vertical, 12)
                    } else if storeKit.monthlyProduct != nil || storeKit.yearlyProduct != nil {
                        VStack(spacing: 10) {
                            pricingOption(plan: .yearly,
                                          product: storeKit.yearlyProduct,
                                          detail: yearlyDetail,
                                          recommended: true)

                            pricingOption(plan: .monthly,
                                          product: storeKit.monthlyProduct,
                                          detail: nil,
                                          recommended: false)
                        }
                    }

                    if let message = storeKit.productLoadError {
                        Text(message)
                            .font(AppTypography.content(for: message, size: 13, relativeTo: .footnote))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    if selectedProduct != nil {
                        Button {
                            Task { await runPurchase() }
                        } label: {
                            HStack(spacing: 8) {
                                if storeKit.purchaseInFlight {
                                    ProgressView()
                                        .progressViewStyle(.circular)
                                        .tint(.white)
                                }
                                Text(continueLabel)
                                    .font(AppTypography.ui(size: 17, relativeTo: .headline, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                AppTheme.heroFill(for: colorScheme),
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                            .opacity(canPurchase ? 1 : 0.6)
                        }
                        .disabled(!canPurchase)
                        .padding(.top, 2)
                    } else if !storeKit.isLoadingProducts {
                        Button {
                            Task { await storeKit.loadProducts() }
                        } label: {
                            Text("Retry loading plans")
                                .font(AppTypography.ui(size: 17, relativeTo: .headline, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    AppTheme.heroFill(for: colorScheme),
                                    in: RoundedRectangle(cornerRadius: 14)
                                )
                        }
                    }

                    Text("Subscription auto-renews until cancelled. Manage in Settings › Apple ID.")
                        .font(AppTypography.ui(size: 11))
                        .foregroundColor(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)

                    Button {
                        Task { await runRestore() }
                    } label: {
                        Text("Restore Purchases")
                            .font(AppTypography.ui(size: 13, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.7))
                            .minimumTapTarget()
                    }
                    .disabled(storeKit.purchaseInFlight)

                    Spacer().frame(height: 8)
                }
                .padding(.horizontal, 20)
            }

            HStack {
                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .frame(width: 30, height: 30)
                        .iconSurface(colorScheme: colorScheme, shape: Circle())
                        .overlay {
                            Circle()
                                .strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
                        .minimumTapTarget()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
        .onChange(of: storeKit.isEntitled) { entitled in
            if entitled { dismiss() }
        }
        .task {
            if storeKit.monthlyProduct == nil || storeKit.yearlyProduct == nil {
                await storeKit.loadProducts()
            }
        }
        .alert("No purchase found", isPresented: $showRestoreEmptyAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("We couldn't find an active subscription on this Apple ID.")
        }
        .alert("Purchase issue",
               isPresented: Binding(
                get: { purchaseErrorMessage != nil },
                set: { if !$0 { purchaseErrorMessage = nil } })) {
            Button("OK", role: .cancel) { purchaseErrorMessage = nil }
        } message: {
            Text(purchaseErrorMessage ?? "")
        }
        .dictionaryAccess(isPresented: $showDictionarySheet)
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

    private var continueLabel: String {
        if storeKit.purchaseInFlight { return "Working…" }
        if selectedPlan == .yearly, storeKit.yearlyTrialEligible, let yearly = storeKit.yearlyProduct,
           yearly.subscription?.introductoryOffer?.paymentMode == .freeTrial {
            return "Start free trial"
        }
        return "Continue"
    }

    private var yearlyDetail: String? {
        if let yearly = storeKit.yearlyProduct {
            let perMonth = yearly.price / 12
            let formatted = yearly.priceFormatStyle.format(perMonth)
            if storeKit.yearlyTrialEligible, let trial = yearly.subscription?.introductoryOffer,
               trial.paymentMode == .freeTrial {
                let days = trial.period.value * trial.period.unit.dayMultiplier
                return "\(days)-day free trial · then \(formatted)/month"
            }
            return "Just \(formatted)/month"
        }
        return nil
    }

    // MARK: - Feature Data

    private struct Feature {
        let icon: String
        let title: String
        let subtitle: String
    }

    private let features: [Feature] = [
        Feature(icon: "infinity", title: "Unlimited translations", subtitle: "No daily translation limit"),
        Feature(icon: "heart", title: "Save favorites & words", subtitle: "Build your personal phrase collection"),
        Feature(icon: "rectangle.stack", title: "Flashcards", subtitle: "Review saved words with custom study cards"),
        Feature(icon: "slider.horizontal.3", title: "Custom context", subtitle: "Guide tone, setting, and phrasing"),
        Feature(icon: "bubble.left.and.bubble.right", title: "Reply coach", subtitle: "Practice natural follow-up replies"),
    ]

    // MARK: - Rows

    private func featureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(colorScheme == .dark ? AppTheme.highlight : .vermillion)
                .frame(width: 32, height: 32)
                .background(AppTheme.subtleAccentFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTypography.ui(size: 17, relativeTo: .headline, weight: .semibold))

                Text(subtitle)
                    .font(AppTypography.ui(size: 15, relativeTo: .subheadline, weight: .medium))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func pricingOption(plan: Plan,
                               product: Product?,
                               detail: String?,
                               recommended: Bool) -> some View {
        let isSelected = selectedPlan == plan
        let priceText = product?.displayPrice ?? "Unavailable"
        let periodText = product.map { periodLabel(for: $0) } ?? ""
        let labelText: String = {
            switch plan {
            case .monthly: return "Monthly"
            case .yearly:  return "Yearly"
            }
        }()

        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedPlan = plan
            }
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .strokeBorder(isSelected ? .brandPrimary : surfaceBorder, lineWidth: 2)
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .fill(AppTheme.heroFill(for: colorScheme))
                            .frame(width: 12, height: 12)
                            .opacity(isSelected ? 1 : 0)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(labelText)
                            .font(AppTypography.ui(size: 15, weight: .semibold))
                            .foregroundColor(.primary)

                        if recommended {
                            Text("BEST VALUE")
                                .font(AppTypography.ui(size: 9, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(AppTheme.heroFill(for: colorScheme), in: Capsule())
                        }
                    }

                    if let detail {
                        Text(detail)
                            .font(AppTypography.content(for: detail, size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(priceText)
                        .font(AppTypography.content(for: priceText, size: 18, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(periodText)
                        .font(AppTypography.ui(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
            .background(cardMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? .brandPrimary : surfaceBorder, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .disabled(product == nil)
    }

    private func periodLabel(for product: Product) -> String {
        guard let unit = product.subscription?.subscriptionPeriod.unit else { return "" }
        switch unit {
        case .day:   return "/day"
        case .week:  return "/week"
        case .month: return "/month"
        case .year:  return "/year"
        @unknown default: return ""
        }
    }
}

private extension Product.SubscriptionPeriod.Unit {
    var dayMultiplier: Int {
        switch self {
        case .day:   return 1
        case .week:  return 7
        case .month: return 30
        case .year:  return 365
        @unknown default: return 1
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
