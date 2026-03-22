import SwiftUI

struct PaywallView: View {
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.dismiss) private var dismiss

    private let cream = Color(red: 0.91, green: 0.878, blue: 0.831)
    private let bg = Color(red: 0.102, green: 0.094, blue: 0.086)
    private let noisePoints: [(CGFloat, CGFloat)] = (0..<800).map { _ in
        (CGFloat.random(in: 0...1), CGFloat.random(in: 0...1))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            bg.ignoresSafeArea()

            // Paper texture overlay
            Canvas { context, size in
                for point in noisePoints {
                    let x = point.0 * size.width
                    let y = point.1 * size.height
                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)),
                        with: .color(.white.opacity(0.015))
                    )
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer().frame(height: 48)

                    // Ink brush accent
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.769, green: 0.212, blue: 0.122), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 40, height: 3)
                        .cornerRadius(1.5)
                        .padding(.bottom, 28)

                    // KOTOBA label
                    Text("KOTOBA")
                        .font(.system(size: 11, weight: .medium))
                        .tracking(4)
                        .foregroundColor(cream.opacity(0.35))
                        .padding(.bottom, 10)

                    // Headline
                    (Text("Unlock the\n")
                        .font(.custom("Georgia", size: 28))
                        .foregroundColor(cream)
                     + Text("full")
                        .font(.custom("Georgia-Italic", size: 28))
                        .foregroundColor(.vermillion)
                     + Text(" experience")
                        .font(.custom("Georgia", size: 28))
                        .foregroundColor(cream))
                        .lineSpacing(4)
                        .padding(.bottom, 8)

                    // Subtitle
                    Text("Five features. One subscription.\nNo distractions.")
                        .font(.custom("Georgia", size: 13))
                        .foregroundColor(cream.opacity(0.3))
                        .lineSpacing(4)
                        .padding(.bottom, 36)

                    // Feature list
                    VStack(alignment: .leading, spacing: 0) {
                        featureRow("Vocabulary extraction")
                        featureRow("Corrected English")
                        featureRow("Save favorites & words")
                        featureRow("All 14 input languages")
                        featureRow("Unlimited translations")
                    }
                    .padding(.bottom, 36)

                    // Divider
                    Rectangle()
                        .fill(cream.opacity(0.07))
                        .frame(height: 1)
                        .padding(.bottom, 24)

                    // Yearly price hero
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("$19.99")
                            .font(.custom("Georgia", size: 32))
                            .foregroundColor(cream.opacity(0.95))
                        Text("/year")
                            .font(.custom("Georgia", size: 13))
                            .foregroundColor(cream.opacity(0.3))
                    }
                    .padding(.bottom, 4)

                    Text("Just $1.67/month")
                        .font(.custom("Georgia", size: 13))
                        .foregroundColor(cream.opacity(0.35))
                        .padding(.bottom, 24)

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
                                Color.vermillion,
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                    }
                    .padding(.bottom, 12)

                    // Monthly alternative
                    HStack {
                        Spacer()
                        Button {
                            isSubscribed = true
                            dismiss()
                        } label: {
                            (Text("or ")
                                .foregroundColor(cream.opacity(0.3))
                             + Text("$2.99/month")
                                .foregroundColor(cream.opacity(0.45))
                                .underline())
                                .font(.custom("Georgia", size: 13))
                        }
                        Spacer()
                    }
                    .padding(.bottom, 20)

                    // Restore purchases
                    HStack {
                        Spacer()
                        Button {
                            isSubscribed = true
                            dismiss()
                        } label: {
                            Text("Restore Purchases")
                                .font(.system(size: 11, weight: .regular))
                                .foregroundColor(cream.opacity(0.2))
                        }
                        Spacer()
                    }
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, 28)
            }

            // X dismiss button
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .padding(.trailing, 20)
            .padding(.top, 16)
        }
    }

    private func featureRow(_ text: String) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(Color.vermillion)
                .frame(width: 7, height: 7)

            Text(text)
                .font(.custom("Georgia", size: 15))
                .foregroundColor(cream.opacity(0.85))

            Spacer()
        }
        .padding(.vertical, 9)
    }
}

#Preview {
    PaywallView()
        .preferredColorScheme(.dark)
}
