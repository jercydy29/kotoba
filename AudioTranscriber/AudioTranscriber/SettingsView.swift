import SwiftUI

enum FlashcardReadingLocation: String, CaseIterable, Identifiable {
    case front
    case back
    case both
    case hidden

    var id: String { rawValue }

    var label: String {
        switch self {
        case .front:
            return "Front"
        case .back:
            return "Back"
        case .both:
            return "Both"
        case .hidden:
            return "Hidden"
        }
    }
}

/// A non-interactive preview of the Translate button in the chosen style.
struct SubmitButtonPreview: View {
    let style: String

    var body: some View {
        Group {
            if style == "text" {
                Text("Translate")
                    .kotobaFont(.control, weight: .semibold)
                    .padding(.horizontal, 16)
            } else {
                KotobaSymbol(.arrowUp, size: 20)
                    .padding(.horizontal, 16)
            }
        }
        .foregroundStyle(KotobaTheme.onAction)
        .frame(minHeight: 44)
        .background(KotobaTheme.actionFill, in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A row that opens a destination, with its current value or an external-link cue.
private struct SettingsLinkRow: View {
    let label: String
    var value: String?
    var icon: KotobaIcon = .chevronRight
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text(label)
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: 8)
                    }
                    if let value {
                        Text(value)
                            .kotobaFont(.property)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                KotobaSymbol(icon, size: 16)
                    .foregroundStyle(KotobaTheme.textSecondary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
    }
}

private struct ProFeatureRow: View {
    let title: String
    let subtitle: String
    let icon: KotobaIcon
    let isUnlocked: Bool
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var statusTag: some View {
        KotobaTag(
            text: isUnlocked ? "Included" : "Pro",
            tone: isUnlocked ? .success : .neutral,
            icon: isUnlocked ? .check : .lock
        )
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                KotobaSymbol(icon, size: 18)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .frame(minWidth: 22)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textPrimary)
                    Text(subtitle)
                        .kotobaFont(.meta)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if dynamicTypeSize.isAccessibilitySize {
                        statusTag.padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !dynamicTypeSize.isAccessibilitySize {
                    statusTag
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(isUnlocked ? "" : "Shows Kotoba Pro")
    }
}

struct SettingsView: View {
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("isSubscribed") private var isSubscribed = false
    @AppStorage(KotobaOnboarding.aiConsentKey) private var hasAIConsent = false
    @State private var showWithdrawAgreementAlert = false
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @AppStorage("showFurigana") private var showFurigana = true
    @AppStorage("selectedLanguage") private var selectedLanguageRaw = SupportedLanguage.english.rawValue
    @AppStorage("submitButtonStyle") private var submitButtonStyle = "icon"
    @AppStorage("flashcardReadingLocation") private var flashcardReadingLocationRaw = FlashcardReadingLocation.front.rawValue
    @AppStorage("flashcardShowPartOfSpeech") private var flashcardShowPartOfSpeech = true
    @AppStorage("flashcardShowExample") private var flashcardShowExample = true
    @AppStorage("flashcardShowExampleTranslation") private var flashcardShowExampleTranslation = true
    @EnvironmentObject private var storeKit: StoreKitManager
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false
    @State private var showLanguagePicker = false
    @State private var showAcknowledgements = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var versionTapCount = 0
    @State private var lastVersionTap = Date.distantPast
    @State private var showsInkingOctopus = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var buildNumber: String? {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    }

    private var selectedLanguageName: String {
        SupportedLanguage(rawValue: selectedLanguageRaw)?.displayName ?? selectedLanguageRaw
    }

    private var flashcardReadingLabel: String {
        FlashcardReadingLocation(rawValue: flashcardReadingLocationRaw)?.label ?? FlashcardReadingLocation.front.label
    }

    var body: some View {
        NavigationView {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 32) {
                        KotobaPageHeader("Settings") {
                            Button("Done") { dismiss() }
                                .buttonStyle(.kotobaTertiary)
                        }

                        voiceSection
                        appearanceSection
                        translationSection
                        translateButtonSection
                        flashcardsSection
                        proSection
                        supportSection
                        aboutSection
                    }
                    .kotobaReadingWidth()
                    .kotobaPageInsets()
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
            .navigationBarHidden(true)
            .fullScreenCover(isPresented: $showPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showLanguagePicker) {
                LanguagePickerView(selectedLanguage: $selectedLanguageRaw)
            }
            .sheet(isPresented: $showAcknowledgements) {
                AcknowledgementsView()
            }
        }
        .navigationViewStyle(.stack)
        .kotobaFont(.body)
    }

    // MARK: - Sections

    private func section<Content: View>(
        _ title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            KotobaSectionHeading(title)
                .padding(.bottom, 4)
            content()
            if let footer {
                Text(footer)
                    .kotobaFont(.meta)
                    .foregroundStyle(KotobaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .kotobaFont(.body)
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 48)
    }

    private var voiceSection: some View {
        section("Voice input", footer: "The language used for speech recognition when you record, and the source language for typed phrases.") {
            SettingsLinkRow(label: "Voice input language", value: selectedLanguageName) {
                showLanguagePicker = true
            }
            .accessibilityLabel("Voice input language, \(selectedLanguageName)")
        }
    }

    private var appearanceSection: some View {
        section("Appearance") {
            KotobaSegmentedChoice(
                options: [("system", "System"), ("light", "Light"), ("dark", "Dark")],
                selection: $appTheme
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Theme")
        }
    }

    private var translationSection: some View {
        section("Translation display") {
            toggleRow("Show corrected English", isOn: $showCorrectedEnglish)
            KotobaSeparator()
            toggleRow("Show furigana", isOn: $showFurigana)
        }
    }

    private var translateButtonSection: some View {
        section("Translate button", footer: "Shown below the phrase field when you have text ready to translate.") {
            HStack(alignment: .center, spacing: 16) {
                KotobaSegmentedChoice(
                    options: [("icon", "Icon only"), ("text", "Text label")],
                    selection: $submitButtonStyle
                )
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Translate button style")

                SubmitButtonPreview(style: submitButtonStyle)
            }
        }
    }

    private var flashcardsSection: some View {
        section(
            "Flashcards",
            footer: isSubscribed ? "Choose what appears on each side of saved-word flashcards." : "Flashcard review is included with Kotoba Pro."
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text("How to read")
                        .kotobaFont(.body)
                        .foregroundStyle(KotobaTheme.textPrimary)
                    Spacer(minLength: 8)
                    Picker("How to read", selection: $flashcardReadingLocationRaw) {
                        ForEach(FlashcardReadingLocation.allCases) { location in
                            Text(location.label).tag(location.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityValue(flashcardReadingLabel)
                }
                .frame(minHeight: 48)
                KotobaSeparator()
                toggleRow("Part of speech", isOn: $flashcardShowPartOfSpeech)
                KotobaSeparator()
                toggleRow("Example sentence", isOn: $flashcardShowExample)
                KotobaSeparator()
                toggleRow("Example translation", isOn: $flashcardShowExampleTranslation)
                    .disabled(!flashcardShowExample)
                    .opacity(flashcardShowExample ? 1 : 0.6)
            }
            .disabled(!isSubscribed)
            .opacity(isSubscribed ? 1 : 0.6)
        }
    }

    private var proSection: some View {
        section("Kotoba Pro", footer: "Voice input, language selection, corrected English, vocabulary extraction, dictionary search, and furigana stay free.") {
            VStack(alignment: .leading, spacing: 0) {
                ProFeatureRow(
                    title: "Unlimited translations",
                    subtitle: "Keep translating after the free daily limit.",
                    icon: .infinity,
                    isUnlocked: isSubscribed
                ) {
                    if !isSubscribed { showPaywall = true }
                }
                KotobaSeparator()
                ProFeatureRow(
                    title: "Saved library",
                    subtitle: "Save translations and vocabulary words.",
                    icon: .heart,
                    isUnlocked: isSubscribed
                ) {
                    if !isSubscribed { showPaywall = true }
                }
                KotobaSeparator()
                ProFeatureRow(
                    title: "Flashcards",
                    subtitle: "Review saved words with custom study cards.",
                    icon: .cards,
                    isUnlocked: isSubscribed
                ) {
                    if !isSubscribed { showPaywall = true }
                }
                KotobaSeparator()
                ProFeatureRow(
                    title: "Custom context",
                    subtitle: "Guide tone, setting, and phrasing.",
                    icon: .sliders,
                    isUnlocked: isSubscribed
                ) {
                    if !isSubscribed { showPaywall = true }
                }
                KotobaSeparator()
                ProFeatureRow(
                    title: "Reply coach",
                    subtitle: "Generate and practice natural replies.",
                    icon: .conversation,
                    isUnlocked: isSubscribed
                ) {
                    if !isSubscribed { showPaywall = true }
                }

                if isSubscribed {
                    KotobaSeparator()
                    SettingsLinkRow(label: "Manage subscription", icon: .externalLink) {
                        Task { await SubscriptionLinks.showManageSubscriptions() }
                    }
                    .accessibilityHint("Opens your App Store subscriptions")
                } else {
                    Button("See Kotoba Pro plans") {
                        showPaywall = true
                    }
                    .buttonStyle(.kotobaSecondary)
                    .padding(.top, 12)
                }
            }
        }
    }

    private var supportSection: some View {
        section("Support") {
            SettingsLinkRow(label: "Contact us", icon: .mail) {
                if let url = URL(string: "mailto:ekimheng.apps@gmail.com") {
                    UIApplication.shared.open(url)
                }
            }
            .accessibilityHint("Writes an email to ekimheng.apps@gmail.com")
            if let reviewURL = SubscriptionLinks.writeReview {
                KotobaSeparator()
                SettingsLinkRow(label: "Rate on the App Store", icon: .star) {
                    UIApplication.shared.open(reviewURL)
                }
                .accessibilityHint("Opens Kotoba’s App Store review page")
            }
        }
    }

    private var aboutSection: some View {
        section("About") {
            KotobaPropertyRow(label: "Version", value: buildNumber.map { "\(appVersion) (\($0))" } ?? appVersion)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { registerVersionTap() })
            if showsInkingOctopus {
                KotobaMascot(pose: .ink, size: 96)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .transition(.opacity)
            }
            KotobaSeparator()
            SettingsLinkRow(label: "View intro again", icon: .sparkles) {
                // The intro is a full-screen cover on the root view, which can't appear while
                // this sheet is up, so close Settings first.
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    UserDefaults.standard.set(false, forKey: KotobaOnboarding.completedKey)
                }
            }
            if hasAIConsent {
                KotobaSeparator()
                SettingsLinkRow(label: "Withdraw translation agreement", icon: .close) {
                    showWithdrawAgreementAlert = true
                }
                .alert("Withdraw agreement?", isPresented: $showWithdrawAgreementAlert) {
                    Button("Withdraw", role: .destructive) { hasAIConsent = false }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Translation, suggested replies, and Reply Coach stop until you agree again. The dictionary, handwriting, and flashcards keep working.")
                }
            }
            KotobaSeparator()
            SettingsLinkRow(label: "Privacy Policy", icon: .externalLink) {
                UIApplication.shared.open(SubscriptionLinks.privacyPolicy)
            }
            .accessibilityHint("Opens in Safari")
            KotobaSeparator()
            SettingsLinkRow(label: "Terms of Use", icon: .externalLink) {
                UIApplication.shared.open(SubscriptionLinks.termsOfUse)
            }
            .accessibilityHint("Opens in Safari")
            KotobaSeparator()
            SettingsLinkRow(label: "Acknowledgements") {
                showAcknowledgements = true
            }
        }
    }

    /// Eight quick taps on Version (one per arm) make the octopus squirt ink for a moment.
    private func registerVersionTap() {
        let now = Date()
        versionTapCount = now.timeIntervalSince(lastVersionTap) < 1.5 ? versionTapCount + 1 : 1
        lastVersionTap = now
        guard versionTapCount >= 8, !showsInkingOctopus else { return }
        versionTapCount = 0
        withKotobaAnimation(KotobaMotion.fade(reduceMotion)) { showsInkingOctopus = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withKotobaAnimation(KotobaMotion.fade(reduceMotion)) { showsInkingOctopus = false }
        }
    }
}

/// Credits the dictionary data and open-source software Kotoba ships with, as their
/// licenses require.
private struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Credit: Identifiable {
        let title: String
        let text: String
        let link: URL
        var id: String { title }
    }

    private let dataCredits = [
        Credit(
            title: "JMdict and KANJIDIC2",
            text: "The dictionary uses the JMdict and KANJIDIC2 files. These files are the property of the Electronic Dictionary Research and Development Group and are used in conformance with the Group’s licence (Creative Commons Attribution-ShareAlike 4.0).",
            link: URL(string: "https://www.edrdg.org/edrdg/licence.html")!
        ),
        Credit(
            title: "KanjiVG",
            text: "Stroke order diagrams come from KanjiVG, copyright © Ulrich Apel, licensed under Creative Commons Attribution-ShareAlike 3.0.",
            link: URL(string: "https://kanjivg.tagaini.net")!
        ),
        Credit(
            title: "Tatoeba",
            text: "Example sentences come from the Tatoeba Project, licensed under Creative Commons Attribution 2.0 France.",
            link: URL(string: "https://tatoeba.org/en/terms_of_use")!
        ),
    ]

    private let softwareCredits = [
        Credit(
            title: "Inter",
            text: "Typeface by Rasmus Andersson, licensed under the SIL Open Font License 1.1.",
            link: URL(string: "https://rsms.me/inter/")!
        ),
        Credit(
            title: "Lucide",
            text: "Icons licensed under the ISC License.",
            link: URL(string: "https://lucide.dev/license")!
        ),
        Credit(
            title: "GRDB.swift",
            text: "SQLite toolkit by Gwendal Roué, licensed under the MIT License.",
            link: URL(string: "https://github.com/groue/GRDB.swift")!
        ),
        Credit(
            title: "Zstandard",
            text: "Compression library by Meta Platforms, licensed under the BSD License.",
            link: URL(string: "https://github.com/facebook/zstd")!
        ),
        Credit(
            title: "Google ML Kit",
            text: "Handwriting recognition by Google, used under the ML Kit Terms of Service.",
            link: URL(string: "https://developers.google.com/ml-kit/terms")!
        ),
    ]

    var body: some View {
        NavigationView {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 32) {
                        KotobaPageHeader("Acknowledgements") {
                            Button("Done") { dismiss() }
                                .buttonStyle(.kotobaTertiary)
                        }
                        creditSection("Dictionary data", credits: dataCredits)
                        creditSection("Software", credits: softwareCredits)
                    }
                    .kotobaReadingWidth()
                    .kotobaPageInsets()
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }

    private func creditSection(_ title: String, credits: [Credit]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            KotobaSectionHeading(title)
            ForEach(credits) { credit in
                VStack(alignment: .leading, spacing: 4) {
                    Text(credit.title)
                        .kotobaFont(.listTitle, weight: .semibold)
                        .foregroundStyle(KotobaTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(credit.text)
                        .kotobaFont(.listPreview)
                        .foregroundStyle(KotobaTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: credit.link) {
                        KotobaLinkLabel(title: "Website and license", icon: .externalLink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(credit.title) website and license")
                    .accessibilityHint("Opens in Safari")
                }
                .padding(.vertical, 4)
            }
        }
    }
}

#if DEBUG
#Preview {
    SettingsView()
        .environmentObject(StoreKitManager())
        .preferredColorScheme(.dark)
}
#endif
