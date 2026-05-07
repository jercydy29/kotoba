import SwiftUI

struct PaywallView: View {
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var cardMaterial: AnyShapeStyle {
        AppTheme.cardFill(for: colorScheme)
    }

    private var surfaceBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            AppThemeBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    Spacer().frame(height: 32)

                    // App icon and headline
                    VStack(spacing: 12) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(AppTheme.heroFill(for: colorScheme))

                        Text("Kotoba Pro")
                            .font(.system(size: 24, weight: .bold, design: .rounded))

                        Text("Unlock the full experience")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.bottom, 8)

                    // Features card
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(features, id: \.title) { feature in
                            if feature.title != features.first?.title {
                                Divider().opacity(0.3).padding(.horizontal, 16)
                            }
                            featureRow(icon: feature.icon, title: feature.title, subtitle: feature.subtitle)
                        }
                    }
                    .background(cardMaterial, in: RoundedRectangle(cornerRadius: 16))

                    // Pricing card
                    VStack(spacing: 16) {
                        // Yearly option
                        pricingOption(
                            label: "Yearly",
                            price: "$19.99",
                            period: "/year",
                            detail: "Just $1.67/month",
                            recommended: true
                        ) {
                            isSubscribed = true
                            dismiss()
                        }

                        // Monthly option
                        pricingOption(
                            label: "Monthly",
                            price: "$2.99",
                            period: "/month",
                            detail: nil,
                            recommended: false
                        ) {
                            isSubscribed = true
                            dismiss()
                        }
                    }

                    // CTA button
                    Button {
                        isSubscribed = true
                        dismiss()
                    } label: {
                        Text("Continue")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                AppTheme.heroFill(for: colorScheme),
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                    }
                    .padding(.top, 4)

                    // Restore purchases
                    Button {
                        isSubscribed = true
                        dismiss()
                    } label: {
                        Text("Restore Purchases")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary.opacity(0.6))
                            .minimumTapTarget()
                    }

                    Spacer().frame(height: 20)
                }
                .padding(.horizontal, 20)
            }

            // Dismiss button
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
            .padding(.trailing, 20)
            .padding(.top, 16)
        }
    }

    // MARK: - Feature Data

    private struct Feature {
        let icon: String
        let title: String
        let subtitle: String
    }

    private let features: [Feature] = [
        Feature(icon: "infinity", title: "Unlimited translations", subtitle: "No daily limits or restrictions"),
        Feature(icon: "heart", title: "Save favorites & words", subtitle: "Build your personal phrase collection"),
        Feature(icon: "rectangle.stack", title: "Flashcards", subtitle: "Review saved words with custom study cards"),
        Feature(icon: "text.badge.checkmark", title: "Corrected English", subtitle: "See grammar improvements on your input"),
        Feature(icon: "text.quote", title: "Freeform context", subtitle: "Guide tone and situation in your own words"),
        Feature(icon: "bubble.left.and.bubble.right", title: "Reply coach", subtitle: "Practice natural follow-up replies"),
    ]

    // MARK: - Feature Row

    private func featureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.vermillion)
                .frame(width: 32, height: 32)
                .background(AppTheme.subtleAccentFill(for: colorScheme), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Pricing Option

    @State private var selectedPlan: String = "yearly"

    private func pricingOption(label: String, price: String, period: String, detail: String?, recommended: Bool, action: @escaping () -> Void) -> some View {
        let planId = label.lowercased()
        let isSelected = selectedPlan == planId

        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedPlan = planId
            }
        } label: {
            HStack(spacing: 12) {
                // Radio indicator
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
                        Text(label)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)

                        if recommended {
                            Text("BEST VALUE")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(AppTheme.heroFill(for: colorScheme), in: Capsule())
                        }
                    }

                    if let detail {
                        Text(detail)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(price)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.primary)
                    Text(period)
                        .font(.system(size: 12, weight: .medium))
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
    }
}

#Preview {
    PaywallView()
        .preferredColorScheme(.dark)
}
