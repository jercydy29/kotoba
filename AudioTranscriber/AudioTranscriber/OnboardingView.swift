import SwiftUI

/// First-launch state and the user's permission to send text to the AI provider.
enum KotobaOnboarding {
    static let completedKey = "hasCompletedOnboarding"
    /// Set when the user allows Kotoba to send their text to DeepSeek. Translation asks
    /// again (see `ContentView`) until this is true.
    static let aiConsentKey = "aiProcessingConsent"
    /// Set when Kotoba Pro has been offered after onboarding, so it's offered only once.
    static let introPaywallSeenKey = "hasSeenIntroPaywall"
}

/// The first-launch cover: onboarding, then Kotoba Pro once for people who aren't subscribed.
/// Closing the paywall closes the cover, which is what marks onboarding complete.
struct OnboardingFlow: View {
    /// Called when the user agrees on the last page, before Pro is offered.
    let onAgreement: (Bool) -> Void
    /// Called when the flow ends without the paywall.
    let onFinish: () -> Void

    @EnvironmentObject private var storeKit: StoreKitManager
    @AppStorage(KotobaOnboarding.introPaywallSeenKey) private var hasSeenIntroPaywall = false
    @State private var showsPaywall = false

    var body: some View {
        ZStack {
            if showsPaywall {
                PaywallView(offersFreePlan: true)
                    .transition(.opacity)
            } else {
                OnboardingView { allowsAI in
                    onAgreement(allowsAI)
                    if hasSeenIntroPaywall || storeKit.isEntitled {
                        onFinish()
                    } else {
                        hasSeenIntroPaywall = true
                        withKotobaAnimation(KotobaMotion.move(KotobaMotion.reduceMotion)) { showsPaywall = true }
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

/// Four short pages shown once on first launch, laid out like the landing page: a framed,
/// tinted artwork, an uppercase label, a title, and a message. The octopus
/// is the mascot's first-launch moment; every loop stops with Reduce Motion, and the last
/// page asks for AI permission.
struct OnboardingView: View {
    /// Called when onboarding ends; `true` when the user allowed AI processing.
    let onFinish: (Bool) -> Void

    @State private var page = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let pageCount = 4

    var body: some View {
        // Skip and the agreement line are hidden rather than removed, so the header and the
        // controls keep one height and every page starts in the same place.
        let isLastPage = page == pageCount - 1
        VStack(spacing: 0) {
            HStack {
                OnboardingCounter(count: pageCount, current: page)
                Spacer()
                Button("Skip") { go(to: pageCount - 1) }
                    .buttonStyle(OnboardingSkipButtonStyle())
                    .opacity(isLastPage ? 0 : 1)
                    .disabled(isLastPage)
                    .accessibilityHidden(isLastPage)
            }
            .frame(minHeight: 44)
            .kotobaPageInsets()

            TabView(selection: $page) {
                OnboardingWelcomePage(isActive: page == 0).tag(0)
                OnboardingTranslatePage(isActive: page == 1).tag(1)
                OnboardingLearnPage(isActive: page == 2).tag(2)
                OnboardingReadyPage(isActive: page == 3).tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 14) {
                Button(isLastPage ? "Start" : "Continue") {
                    // On the last page, continuing is the agreement, as the line below says.
                    if isLastPage { onFinish(true) } else { go(to: page + 1) }
                }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                // At accessibility text sizes the line is too tall to hold empty on every
                // page, so there the pages keep that room for their own text.
                if isLastPage || !dynamicTypeSize.isAccessibilitySize {
                    AgreementFootnote()
                        .opacity(isLastPage ? 1 : 0)
                        .allowsHitTesting(isLastPage)
                        .accessibilityHidden(!isLastPage)
                }
            }
            .kotobaPageInsets()
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(OnboardingStyle.canvas.ignoresSafeArea())
    }

    private func go(to newPage: Int) {
        withKotobaAnimation(KotobaMotion.move(KotobaMotion.reduceMotion)) { page = newPage }
    }
}

// MARK: - Pages

private struct OnboardingWelcomePage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBlinking = false

    var body: some View {
        OnboardingPageLayout(
            number: 1,
            label: "Welcome",
            tint: OnboardingStyle.peach,
            title: "Welcome to Kotoba",
            message: "Your pocket helper for real-life Japanese. Say what you mean the way people really talk, and pick up new words along the way."
        ) { size in
            ZStack {
                Image(isBlinking ? "octopus-wave-blink" : "octopus-wave")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .onboardingBob(isActive: isActive, distance: 6)
                OnboardingSparkle(size: size * 0.14, delay: 0, isActive: isActive)
                    .offset(x: -size * 0.40, y: -size * 0.30)
                OnboardingSparkle(size: size * 0.10, delay: 0.7, isActive: isActive)
                    .offset(x: size * 0.42, y: -size * 0.36)
                OnboardingSparkle(size: size * 0.08, delay: 1.3, isActive: isActive)
                    .offset(x: size * 0.40, y: size * 0.26)
            }
            .frame(width: size, height: size)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            isBlinking = false
            guard isActive, !reduceMotion else { return }
            while !Task.isCancelled {
                guard await OnboardingMotionKey.pause(2_800_000_000) else { return }
                isBlinking = true
                guard await OnboardingMotionKey.pause(150_000_000) else { return }
                isBlinking = false
            }
        }
    }
}

private struct OnboardingTranslatePage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exampleIndex = 0
    /// How many characters of the Japanese are typed; the rest stay invisible in place.
    @State private var typedCount = Int.max

    // The Japanese breaks between phrases, since the bubble is too narrow for one line.
    private static let examples: [(english: String, japanese: String)] = [
        ("Where is the station?", "駅は\nどこですか？"),
        ("One coffee, please.", "コーヒーを\n一つください。"),
        ("Can I pay by card?", "カードで\n払えますか？"),
    ]

    var body: some View {
        let example = Self.examples[exampleIndex]
        OnboardingPageLayout(
            number: 2,
            label: "Translate",
            tint: OnboardingStyle.sky,
            title: "Say it naturally",
            message: "Type or speak in your language. Kotoba gives you the Japanese people actually say, in the tone you pick: casual, polite, keigo, or Osaka-ben."
        ) { size in
            // The octopus turns the gray English bubble into the Japanese one it says; the
            // bubble centers and text areas are measured from the art.
            ZStack {
                Image("octopus-translate")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                Text(example.english)
                    .kotobaFont(.control, weight: .semibold)
                    .foregroundStyle(OnboardingInk.primary)
                    .frame(width: size * 0.36, height: size * 0.13)
                    .offset(x: size * 0.249, y: -size * 0.311)
                Text(Self.typing(example.japanese, count: typedCount))
                    .kotobaFont(.listTitle, weight: .semibold)
                    .foregroundStyle(OnboardingInk.primary)
                    .frame(width: size * 0.36, height: size * 0.13)
                    .offset(x: size * 0.249, y: -size * 0.035)
            }
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            // Part of the picture, so its text stops growing at the largest standard size to
            // keep fitting the bubbles; the message below says the same at any size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: size, height: size)
            .onboardingBob(isActive: isActive, distance: 4)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            exampleIndex = 0
            typedCount = .max
            guard isActive, !reduceMotion else { return }
            while !Task.isCancelled {
                for count in 0...Self.examples[exampleIndex].japanese.count {
                    typedCount = count
                    guard await OnboardingMotionKey.pause(90_000_000) else { return }
                }
                guard await OnboardingMotionKey.pause(1_800_000_000) else { return }
                typedCount = 0
                exampleIndex = (exampleIndex + 1) % Self.examples.count
            }
        }
    }

    /// The whole sentence with its untyped characters clear, so the text is laid out (and
    /// shrunk to fit) once and doesn't move while it types.
    private static func typing(_ sentence: String, count: Int) -> AttributedString {
        var text = AttributedString(sentence)
        let typedEnd = text.characters.index(text.startIndex, offsetBy: min(count, sentence.count))
        text[typedEnd...].foregroundColor = .clear
        return text
    }
}

private struct OnboardingLearnPage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wordIndex = 0
    @State private var isWordShown = true
    @State private var isAnswerShown = false

    private static let words: [(word: String, reading: String, meaning: String)] = [
        ("寿司", "すし", "sushi"),
        ("美味しい", "おいしい", "tasty"),
        ("ありがとう", "ありがとう", "thank you"),
    ]

    var body: some View {
        let entry = Self.words[wordIndex]
        OnboardingPageLayout(
            number: 3,
            label: "Learn",
            tint: OnboardingStyle.mint,
            title: "Learn as you go",
            message: "Every translation comes with readings and key words. Save them as flashcards and practice later."
        ) { size in
            // The octopus holds up a flashcard's front and back, one in each raised tentacle;
            // the card centers, clear areas, and tilts are measured from the art.
            ZStack {
                Image("octopus-two-cards")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                Text(entry.word)
                    .kotobaFont(.learning, weight: .semibold)
                    .foregroundStyle(OnboardingInk.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(width: size * 0.21, height: size * 0.17)
                    .rotationEffect(.degrees(-3))
                    .offset(x: -size * 0.309, y: -size * 0.232)
                    .opacity(isWordShown ? 1 : 0)
                VStack(spacing: 2) {
                    Text(entry.reading)
                        .kotobaFont(.property, weight: .semibold)
                        .foregroundStyle(OnboardingInk.primary)
                    Text(entry.meaning)
                        .kotobaFont(.meta)
                        .foregroundStyle(OnboardingInk.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: size * 0.21, height: size * 0.17)
                .rotationEffect(.degrees(2))
                .offset(x: size * 0.309, y: -size * 0.232)
                .opacity(isAnswerShown ? 1 : 0)
            }
            // Part of the picture, so its text stops growing at the largest standard size to
            // keep fitting the cards; the message below says the same at any size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: size, height: size)
            .onboardingBob(isActive: isActive, distance: 4)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            // Each word shows its front, then its back fades in, like turning the card over.
            withKotobaAnimation(nil) {
                wordIndex = 0
                isWordShown = true
                isAnswerShown = reduceMotion
            }
            guard isActive, !reduceMotion else { return }
            while !Task.isCancelled {
                guard await OnboardingMotionKey.pause(900_000_000) else { return }
                withAnimation(.easeOut(duration: 0.25)) { isAnswerShown = true }
                guard await OnboardingMotionKey.pause(2_200_000_000) else { return }
                withAnimation(.easeIn(duration: 0.2)) {
                    isWordShown = false
                    isAnswerShown = false
                }
                guard await OnboardingMotionKey.pause(250_000_000) else { return }
                wordIndex = (wordIndex + 1) % Self.words.count
                withAnimation(.easeOut(duration: 0.25)) { isWordShown = true }
            }
        }
    }
}

private struct OnboardingReadyPage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hop: CGFloat = 0

    var body: some View {
        OnboardingPageLayout(
            number: 4,
            label: "Ready",
            tint: OnboardingStyle.butter,
            title: "You're ready",
            message: "Type or speak your first sentence to try it. Words you save will wait for you in your flashcards."
        ) { size in
            // Drawn at the waving octopus's size and height, so it lines up with page one.
            Image("octopus-cheer")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .offset(y: -hop * size * 0.04)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            // Two quick happy hops, then a rest.
            withKotobaAnimation(nil) { hop = 0 }
            guard isActive, !reduceMotion else { return }
            while !Task.isCancelled {
                guard await OnboardingMotionKey.pause(1_200_000_000) else { return }
                for _ in 0..<2 {
                    withAnimation(.easeOut(duration: 0.16)) { hop = 1 }
                    guard await OnboardingMotionKey.pause(160_000_000) else { return }
                    withAnimation(.easeIn(duration: 0.16)) { hop = 0 }
                    guard await OnboardingMotionKey.pause(200_000_000) else { return }
                }
            }
        }
    }
}

// MARK: - AI agreement

/// "By continuing, you agree to our Privacy Policy & Terms of Use." The Privacy Policy names
/// the AI provider and where it processes text, as App Review 5.1.2(i) and Japan's APPI
/// (Article 28) require before any text is sent.
struct AgreementFootnote: View {
    var body: some View {
        // The two links start their own line, and non-breaking spaces keep each link's name
        // whole, so a lone "of Use." never wraps onto a line by itself.
        Text(.init("By continuing, you agree to our\n[Privacy\u{00A0}Policy](\(SubscriptionLinks.privacyPolicy.absoluteString)) & [Terms\u{00A0}of\u{00A0}Use](\(SubscriptionLinks.termsOfUse.absoluteString))."))
            .kotobaFont(.meta)
            .foregroundStyle(KotobaTheme.textSecondary)
            .tint(KotobaTheme.textPrimary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

/// Shown before a translation, reply, or coach request after the user withdrew their
/// agreement in Settings.
struct AIAgreementSheet: View {
    let onAgree: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Turn translation back on?")
                .kotobaFont(.detailTitle)
                .foregroundStyle(KotobaTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Translation, suggested replies, and Reply Coach send your text to our server to create the Japanese.")
                .kotobaFont(.body)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 16)
            Button("Continue", action: onAgree)
                .buttonStyle(.kotobaPrimary)
            AgreementFootnote()
            Button("Cancel", action: onCancel)
                .buttonStyle(.kotobaTertiary)
                .frame(maxWidth: .infinity)
        }
        .padding(.top, 24)
        .padding(.bottom, 8)
        .kotobaPageInsets()
        .background(KotobaTheme.canvas.ignoresSafeArea())
        .presentationDetents([.medium])
    }
}

// MARK: - Shared pieces

/// Text drawn on the art's cards and bubbles. They stay light in Dark Mode, so the ink is fixed.
private enum OnboardingInk {
    static let primary = Color(red: 0.16, green: 0.14, blue: 0.13)
    static let secondary = Color(red: 0.40, green: 0.39, blue: 0.37)
}

/// The landing page's palette for onboarding: an off-white page and flat artwork tints.
/// The tints are artwork backgrounds, so they stay the same in Dark Mode, like the art.
private enum OnboardingStyle {
    static let canvas = Color(uiColor: UIColor(light: 0xFAFAFA, dark: 0x191919))
    static let peach = Color(red: 1.0, green: 0.776, blue: 0.659)      // #FFC6A8
    static let sky = Color(red: 0.722, green: 0.827, blue: 0.984)      // #B8D3FB
    static let mint = Color(red: 0.725, green: 0.890, blue: 0.792)     // #B9E3CA
    static let butter = Color(red: 1.0, green: 0.890, blue: 0.604)     // #FFE39A
    /// Kotoba red. White text on it measures 5.9:1 in both appearances.
    static let brand = Color(red: 0.702, green: 0.227, blue: 0.212)    // #B33A36
    static let brandPressed = Color(red: 0.557, green: 0.165, blue: 0.153) // #8E2A27
    static let artRadius: CGFloat = 10
}

/// A framed, tinted artwork on top, then an uppercase label, a title, and a message,
/// like an entry on the landing page. The frame gets the same slot on
/// every page, so the art and title don't move between pages.
private struct OnboardingPageLayout<Art: View>: View {
    let number: Int
    let label: String
    let tint: Color
    let title: String
    let message: String
    var link: (label: String, url: URL)? = nil
    @ViewBuilder let art: (CGFloat) -> Art
    /// The divider in the label grows with the label's text.
    @ScaledMetric(relativeTo: .footnote) private var dividerHeight: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let frameHeight = min(proxy.size.width * 0.74, proxy.size.height * 0.5, 400)
            let artSize = frameHeight * 0.86
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        RoundedRectangle(cornerRadius: OnboardingStyle.artRadius, style: .continuous)
                            .fill(tint)
                            .shadow(color: .black.opacity(0.1), radius: 10, y: 8)
                        art(artSize)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: frameHeight)
                    .accessibilityHidden(true)

                    HStack(spacing: 10) {
                        Text(String(format: "%02d", number))
                            .monospacedDigit()
                        Rectangle()
                            .fill(KotobaTheme.textPrimary)
                            .frame(width: 1, height: dividerHeight)
                        Text(label)
                    }
                    .kotobaFont(.label)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .padding(.top, 24)
                    .accessibilityHidden(true)

                    Text(title)
                        .kotobaFont(.rootTitle)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 8)
                    Text(message)
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    if let link {
                        Link(link.label, destination: link.url)
                            .kotobaFont(.control)
                            .foregroundStyle(KotobaTheme.link)
                            .minimumTapTarget()
                            .padding(.top, 8)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 12)
                .frame(minHeight: proxy.size.height, alignment: .top)
                .kotobaPageInsets()
                .kotobaReadingWidth()
            }
        }
    }
}

/// "01 / 04": the page position as a small uppercase label, in place of page dots.
private struct OnboardingCounter: View {
    let count: Int
    let current: Int

    var body: some View {
        Text("\(String(format: "%02d", current + 1)) / \(String(format: "%02d", count))")
            .monospacedDigit()
            .kotobaFont(.label)
            .foregroundStyle(KotobaTheme.textPrimary)
            .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

/// The landing page's button: Kotoba red with white uppercase text.
private struct OnboardingPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kotobaFont(.control, weight: .semibold)
            .textCase(.uppercase)
            .tracking(0.6)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? OnboardingStyle.brandPressed : OnboardingStyle.brand,
                        in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .animation(.easeOut(duration: configuration.isPressed ? 0.09 : (reduceMotion ? 0.1 : 0.14)), value: configuration.isPressed)
    }
}

/// Skip as a small uppercase text link with a full 44 pt target.
private struct OnboardingSkipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kotobaFont(.label)
            .underline(configuration.isPressed)
            .foregroundStyle(KotobaTheme.textPrimary)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
    }
}

private struct OnboardingSparkle: View {
    let size: CGFloat
    let delay: Double
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBright = false

    var body: some View {
        Image("sparkle")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .scaleEffect(isBright || reduceMotion ? 1 : 0.6)
            .opacity(isBright || reduceMotion ? 1 : 0.35)
            .accessibilityHidden(true)
            .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
                withKotobaAnimation(nil) { isBright = false }
                guard isActive, !reduceMotion else { return }
                guard await OnboardingMotionKey.pause(UInt64(delay * 1_000_000_000)) else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { isBright = true }
            }
    }
}

/// Identity for the motion tasks: they restart when the page becomes active or inactive and
/// when Reduce Motion changes, so every loop stops as soon as it should.
private struct OnboardingMotionKey: Equatable {
    let isActive: Bool
    let reduceMotion: Bool

    /// Sleeps, returning `false` if the task was cancelled so the loop can stop at once.
    static func pause(_ nanoseconds: UInt64) async -> Bool {
        do {
            try await Task.sleep(nanoseconds: nanoseconds)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}

private struct OnboardingBob: ViewModifier {
    let isActive: Bool
    let distance: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    func body(content: Content) -> some View {
        content
            .offset(y: isUp ? -distance : 0)
            .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
                withKotobaAnimation(nil) { isUp = false }
                guard isActive, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { isUp = true }
            }
    }
}

private extension View {
    /// A slow up-and-down float while the page is on screen; still with Reduce Motion.
    func onboardingBob(isActive: Bool, distance: CGFloat) -> some View {
        modifier(OnboardingBob(isActive: isActive, distance: distance))
    }
}
