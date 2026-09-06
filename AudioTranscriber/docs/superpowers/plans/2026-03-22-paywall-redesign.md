# Paywall Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rewrite PaywallView.swift from the current generic dark-themed paywall to a Wabi-Sabi serif aesthetic with yearly-forward pricing.

**Architecture:** Single-file rewrite of `PaywallView.swift`. No new files, no new dependencies. The `Plan` enum and `selectedPlan` state are removed — the CTA always triggers yearly purchase, and a separate text link triggers monthly directly.

**Tech Stack:** SwiftUI, `.font(.custom("Georgia", size:))` for serif typography.

**Spec:** `docs/superpowers/specs/2026-03-22-paywall-redesign-design.md`
**Mockup:** `.superpowers/brainstorm/30650-1774163465/final-paywall.html`

---

### Task 1: Rewrite PaywallView body and helpers

**Files:**
- Modify: `AudioTranscriber/PaywallView.swift`

**Color reference (from spec):**
- Background: `Color(red: 0.102, green: 0.094, blue: 0.086)` — #1a1816
- Cream text: `Color(red: 0.91, green: 0.878, blue: 0.831)` — #e8e0d4
- Vermillion accent: `Color.vermillion` (#e8432a, already defined in project)

- [ ] **Step 1: Replace the entire PaywallView struct**

Remove the `Plan` enum, `selectedPlan` state, `pricingCard` helper, and existing `featureRow` helper. Replace the entire `body` and helpers with the new design:

```swift
import SwiftUI

struct PaywallView: View {
    @AppStorage("isSubscribed") private var isSubscribed = false
    @Environment(\.dismiss) private var dismiss

    private let cream = Color(red: 0.91, green: 0.878, blue: 0.831)
    private let bg = Color(red: 0.102, green: 0.094, blue: 0.086)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            bg.ignoresSafeArea()

            // Paper texture overlay
            Canvas { context, size in
                for _ in 0..<800 {
                    let x = CGFloat.random(in: 0...size.width)
                    let y = CGFloat.random(in: 0...size.height)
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
```

- [ ] **Step 2: Build and verify in Xcode preview**

Run: `xcodebuild build -project AudioTranscriber.xcodeproj -scheme AudioTranscriber -destination 'platform=iOS Simulator,name=iPhone 16' -quiet 2>&1 | tail -5`

Expected: BUILD SUCCEEDED

- [ ] **Step 3: Commit**

```bash
git add AudioTranscriber/PaywallView.swift
git commit -m "feat: redesign paywall with wabi-sabi serif aesthetic"
```
