import SwiftUI

/// First-launch state and the user's permission to send text to the AI provider.
enum KotobaOnboarding {
    static let completedKey = "hasCompletedOnboarding"
    /// Set when the user allows Kotoba to send their text to DeepSeek. Translation asks
    /// again (see `ContentView`) until this is true.
    static let aiConsentKey = "aiProcessingConsent"
}

/// Four short pages shown once on first launch. The octopus is the mascot's first-launch
/// moment; every loop stops with Reduce Motion, and the last page asks for AI permission.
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
                Spacer()
                Button("Skip") { go(to: pageCount - 1) }
                    .buttonStyle(.kotobaTertiary)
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

            VStack(spacing: 16) {
                OnboardingPageDots(count: pageCount, current: page)

                Button(isLastPage ? "Start" : "Continue") {
                    // On the last page, continuing is the agreement, as the line below says.
                    if isLastPage { onFinish(true) } else { go(to: page + 1) }
                }
                .buttonStyle(.kotobaPrimary)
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
            .padding(.bottom, 16)
        }
        .background(KotobaTheme.canvas.ignoresSafeArea())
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
            title: "Welcome to Kotoba",
            message: "Say what you mean in natural Japanese, and learn the words as you go."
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
    @State private var typed = OnboardingTranslatePage.examples[0]

    private static let examples = ["ファイル送ってくれる？", "お寿司は好きですか？", "マジでごめん。"]

    var body: some View {
        OnboardingPageLayout(
            title: "Say it naturally",
            message: "Type or speak in your language. Kotoba gives you the Japanese people actually say, in the tone you pick: casual, polite, keigo, or Osaka-ben."
        ) { size in
            ZStack {
                Image("octopus-chat")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                // The empty bubble fills roughly the top 40% of the art.
                Text(typed)
                    .kotobaFont(.learning)
                    .foregroundStyle(Color(red: 0.16, green: 0.14, blue: 0.13))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: size * 0.56, height: size * 0.2)
                    .offset(x: size * 0.005, y: -size * 0.255)
                    .accessibilityHidden(true)
            }
            .frame(width: size, height: size)
            .onboardingBob(isActive: isActive, distance: 4)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            typed = Self.examples[0]
            guard isActive, !reduceMotion else { return }
            var index = 0
            while !Task.isCancelled {
                let sentence = Array(Self.examples[index])
                for count in 0...sentence.count {
                    typed = String(sentence.prefix(count))
                    guard await OnboardingMotionKey.pause(90_000_000) else { return }
                }
                guard await OnboardingMotionKey.pause(1_800_000_000) else { return }
                index = (index + 1) % Self.examples.count
            }
        }
    }
}

private struct OnboardingLearnPage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleWords = 0

    private static let words: [(word: String, reading: String, meaning: String)] = [
        ("送る", "おくる", "to send"),
        ("ファイル", "ファイル", "file"),
        ("くれる", "くれる", "to do for me"),
    ]

    var body: some View {
        OnboardingPageLayout(
            title: "Learn as you go",
            message: "Every translation comes with readings and key words. Save them as flashcards and practice later."
        ) { size in
            // The octopus gets what the word chips leave of the art square, so this page's
            // title starts where the other pages' titles do.
            VStack(spacing: 8) {
                Image("octopus-study")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .onboardingBob(isActive: isActive, distance: 4)
                    // The picture's empty lower margin may run behind the chips.
                    .padding(.bottom, -size * 0.08)
                // Part of the picture, so it stops growing at the largest standard text size
                // to keep fitting the square; the message below says the same at any size.
                HStack(spacing: 8) { wordChips }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .frame(height: size)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            guard isActive else { return }
            if reduceMotion {
                visibleWords = Self.words.count
                return
            }
            withKotobaAnimation(nil) { visibleWords = 0 }
            for index in 1...Self.words.count {
                guard await OnboardingMotionKey.pause(350_000_000) else { return }
                withAnimation(.easeOut(duration: 0.25)) { visibleWords = index }
            }
        }
    }

    private var wordChips: some View {
        ForEach(Array(Self.words.enumerated()), id: \.offset) { index, entry in
            OnboardingWordChip(word: entry.word, reading: entry.reading, meaning: entry.meaning)
                .opacity(index < visibleWords ? 1 : 0)
                .offset(y: index < visibleWords || reduceMotion ? 0 : 8)
        }
    }
}

private struct OnboardingReadyPage: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var planeProgress: CGFloat = 0

    var body: some View {
        OnboardingPageLayout(
            title: "You're ready",
            message: "Say it naturally, and learn as you go."
        ) { size in
            ZStack {
                // This pose is drawn smaller and lower in its image than the waving one;
                // enlarging it gives the octopus the first page's size and height.
                Image("octopus-send")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size * 1.075, height: size * 1.075)
                // Leaves the raised arm and flies up and to the right, fading out.
                Image("paper-plane")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size * 0.42, height: size * 0.42)
                    .scaleEffect(1 - planeProgress * 0.35)
                    .opacity(reduceMotion ? 1 : Double(1 - max(0, planeProgress - 0.6) / 0.4))
                    .offset(
                        x: size * (0.34 + planeProgress * 0.45),
                        y: size * (-0.26 - planeProgress * 0.42)
                    )
            }
            .frame(width: size, height: size)
        }
        .task(id: OnboardingMotionKey(isActive: isActive, reduceMotion: reduceMotion)) {
            withKotobaAnimation(nil) { planeProgress = 0 }
            guard isActive, !reduceMotion else { return }
            while !Task.isCancelled {
                guard await OnboardingMotionKey.pause(700_000_000) else { return }
                withAnimation(.easeIn(duration: 1.2)) { planeProgress = 1 }
                guard await OnboardingMotionKey.pause(1_500_000_000) else { return }
                withKotobaAnimation(nil) { planeProgress = 0 }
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
        Text(.init("By continuing, you agree to our [Privacy Policy](\(SubscriptionLinks.privacyPolicy.absoluteString)) & [Terms of Use](\(SubscriptionLinks.termsOfUse.absoluteString))."))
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

/// Art on top, then a title and message. The art shrinks to leave room for large text. Every
/// page's art gets the same fixed slot, so the art and title don't move between pages.
private struct OnboardingPageLayout<Art: View>: View {
    let title: String
    let message: String
    var link: (label: String, url: URL)? = nil
    @ViewBuilder let art: (CGFloat) -> Art

    var body: some View {
        GeometryReader { proxy in
            let artSize = min(proxy.size.width * 0.7, proxy.size.height * 0.46, 300)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    art(artSize)
                        .frame(maxWidth: .infinity)
                        .frame(height: artSize)
                        .padding(.bottom, 20)
                        .accessibilityHidden(true)
                    Text(title)
                        .kotobaFont(.rootTitle)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let link {
                        Link(link.label, destination: link.url)
                            .kotobaFont(.control)
                            .foregroundStyle(KotobaTheme.link)
                            .minimumTapTarget()
                    }
                }
                .frame(minHeight: proxy.size.height, alignment: .top)
                .kotobaPageInsets()
                .kotobaReadingWidth()
            }
        }
    }
}

private struct OnboardingWordChip: View {
    let word: String
    let reading: String
    let meaning: String

    var body: some View {
        VStack(spacing: 2) {
            Text(reading)
                .kotobaFont(.ruby)
                .foregroundStyle(KotobaTheme.textSecondary)
            Text(word)
                .kotobaFont(.listTitle)
                .foregroundStyle(KotobaTheme.textPrimary)
            Text(meaning)
                .kotobaFont(.meta)
                .foregroundStyle(KotobaTheme.textQuiet)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius)
                .fill(KotobaTheme.surfaceSubtle)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius)
                .stroke(KotobaTheme.separator, lineWidth: 1)
        )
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

private struct OnboardingPageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? KotobaTheme.textPrimary : KotobaTheme.separator)
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
        }
        .animation(KotobaMotion.quick(KotobaMotion.reduceMotion), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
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
