import SwiftUI

struct PaywallView: View {
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPlan: Plan = .yearly

    enum Plan {
        case monthly, yearly
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Background
            Color(red: 0.07, green: 0.05, blue: 0.04)
                .ignoresSafeArea()

            // Top glow
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [Color.vermillion.opacity(0.2), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 200
                    )
                )
                .frame(height: 200)
                .offset(y: -80)
                .ignoresSafeArea()

            // X button
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(width: 32, height: 32)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .padding(.trailing, 20)
                .padding(.top, 16)
            }
            .zIndex(1)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer()
                        .frame(height: 50)

                    // Header
                    VStack(spacing: 6) {
                        HStack(spacing: 0) {
                            Text("Kotoba")
                                .font(.system(size: 28, weight: .heavy, design: .rounded))
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [Color(red: 0.94, green: 0.38, blue: 0.24), .vermillion],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            Text(" Pro")
                                .font(.system(size: 28, weight: .heavy, design: .rounded))
                                .foregroundColor(.white.opacity(0.9))
                        }

                        Text("Unlock the full learning experience")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .padding(.bottom, 24)

                    // Feature list
                    VStack(spacing: 0) {
                        featureRow("Vocabulary extraction", isLast: false)
                        featureRow("Corrected English", isLast: false)
                        featureRow("Save favorites & words", isLast: false)
                        featureRow("All 14 input languages", isLast: false)
                        featureRow("Unlimited translations", isLast: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.white.opacity(0.03))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.white.opacity(0.06), lineWidth: 1)
                            )
                    )
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)

                    // Pricing
                    HStack(spacing: 10) {
                        pricingCard(
                            plan: .monthly,
                            label: "MONTHLY",
                            price: "$2.99",
                            period: "/month",
                            badge: nil
                        )

                        pricingCard(
                            plan: .yearly,
                            label: "YEARLY",
                            price: "$19.99",
                            period: "/year",
                            badge: "SAVE 40%"
                        )
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)

                    // Subscribe button
                    Button {
                        isSubscribed = true
                        dismiss()
                    } label: {
                        Text("Subscribe")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.94, green: 0.38, blue: 0.24), .deepVermillion],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
                            .shadow(color: .vermillion.opacity(0.3), radius: 20, y: 4)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)

                    // Secondary actions
                    HStack(spacing: 24) {
                        Button {
                            isSubscribed = true
                            dismiss()
                        } label: {
                            Text("Restore Purchases")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.3))
                        }

                        Button {
                            dismiss()
                        } label: {
                            Text("Maybe Later")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.white.opacity(0.3))
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func featureRow(_ text: String, isLast: Bool) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.vermillion.opacity(0.12))
                .frame(width: 20, height: 20)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.vermillion)
                )

            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)

            Spacer()
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            if !isLast {
                Divider()
                    .background(Color.white.opacity(0.05))
            }
        }
    }

    private func pricingCard(plan: Plan, label: String, price: String, period: String, badge: String?) -> some View {
        let isSelected = selectedPlan == plan

        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedPlan = plan
            }
        } label: {
            VStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundColor(.white.opacity(0.4))

                Text(price)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.white)

                Text(period)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.35))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isSelected ? Color.vermillion.opacity(0.06) : .clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(
                                isSelected ? Color.vermillion : Color.white.opacity(0.1),
                                lineWidth: 1.5
                            )
                    )
            )
            .overlay(alignment: .top) {
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.5)
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.94, green: 0.38, blue: 0.24), .deepVermillion],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                        .offset(y: -9)
                }
            }
        }
    }
}

#Preview {
    Color.black
        .sheet(isPresented: .constant(true)) {
            PaywallView()
        }
        .preferredColorScheme(.dark)
}
