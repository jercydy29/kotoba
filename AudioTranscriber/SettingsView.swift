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

#if DEBUG
enum TranslationModelOption: String, CaseIterable, Identifiable {
    case gpt54Mini = "gpt-5.4-mini"
    case gpt54 = "gpt-5.4"
    case gpt55 = "gpt-5.5"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gpt54Mini:
            return "GPT-5.4 mini"
        case .gpt54:
            return "GPT-5.4"
        case .gpt55:
            return "GPT-5.5"
        }
    }
}
#endif

struct SubmitButtonPreview: View {
    let style: String
    let colorScheme: ColorScheme

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [Color.brandPrimary, Color.brandSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        Group {
            if style == "text" {
                Text("Translate")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(gradient))
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.35), lineWidth: 1)
                    )
                    .shadow(color: Color.brandPrimary.opacity(colorScheme == .dark ? 0.55 : 0.35), radius: 6, x: 0, y: 2)
            } else {
                ZStack {
                    Circle()
                        .fill(gradient)
                        .frame(width: 36, height: 36)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.35), lineWidth: 1)
                        )
                        .shadow(color: Color.brandPrimary.opacity(colorScheme == .dark ? 0.55 : 0.35), radius: 6, x: 0, y: 2)

                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: style)
    }
}

private struct LinkRow: View {
    let label: String
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
            }
        }
    }
}

private struct ProFeatureRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let isUnlocked: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
                    .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: isUnlocked ? "checkmark.circle.fill" : "lock.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isUnlocked ? AppTheme.success : AppTheme.secondaryIconColor(for: colorScheme))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsView: View {
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("isSubscribed") private var isSubscribed = false
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @AppStorage("showFurigana") private var showFurigana = true
    @AppStorage("selectedLanguage") private var selectedLanguageRaw = SupportedLanguage.english.rawValue
    @AppStorage("submitButtonStyle") private var submitButtonStyle = "icon"
    @AppStorage("flashcardReadingLocation") private var flashcardReadingLocationRaw = FlashcardReadingLocation.front.rawValue
    @AppStorage("flashcardShowPartOfSpeech") private var flashcardShowPartOfSpeech = true
    @AppStorage("flashcardShowExample") private var flashcardShowExample = true
    @AppStorage("flashcardShowExampleTranslation") private var flashcardShowExampleTranslation = true
    #if DEBUG
    @AppStorage("debugTranslationModel") private var debugTranslationModel = TranslationModelOption.gpt54Mini.rawValue
    #endif
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showRateAlert = false
    @State private var showPaywall = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private func sectionHeader(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .foregroundStyle(AppTheme.secondaryIconColor(for: colorScheme))
    }

    private var rowBackground: some View {
        Rectangle().fill(AppTheme.cardFill(for: colorScheme))
    }

    private var customHeader: some View {
        ZStack {
            Text("Settings")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))

            HStack {
                Spacer()
                Button(action: { dismiss() }) {
                    Text("Done")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .iconSurface(
                            colorScheme: colorScheme,
                            shape: Capsule(),
                            tint: AppTheme.iconGlassTint(for: colorScheme),
                            interactive: false
                        )
                        .overlay {
                            Capsule().strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 44)
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppThemeBackground()

                VStack(spacing: 0) {
                    customHeader
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                Form {
                    // MARK: - App Header
                    Section {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(AppTheme.heroFill(for: colorScheme))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Kotoba")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                Text("Speech to Japanese Translation")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                    }

                    // MARK: - Voice Input
                    Section {
                        Picker("Voice Input Language", selection: $selectedLanguageRaw) {
                            ForEach(SupportedLanguage.allCases) { language in
                                Text("\(language.flag) \(language.displayName)")
                                    .tag(language.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .transaction { $0.animation = nil }
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Voice Input", systemImage: "mic.fill")
                    } footer: {
                        Text("The language used for speech recognition when recording.")
                    }

                    // MARK: - Appearance
                    Section {
                        Picker("Theme", selection: $appTheme) {
                            Text("System").tag("system")
                            Text("Light").tag("light")
                            Text("Dark").tag("dark")
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Appearance", systemImage: "paintbrush.fill")
                    }

                    // MARK: - Translation Display
                    Section {
                        Toggle("Show Corrected English", isOn: $showCorrectedEnglish)
                            .listRowBackground(rowBackground)

                        Toggle("Show Furigana", isOn: $showFurigana)
                            .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Translation Display", systemImage: "textformat")
                    }

                    // MARK: - Translate Button
                    Section {
                        Picker("Style", selection: $submitButtonStyle) {
                            Text("Icon only").tag("icon")
                            Text("Text label").tag("text")
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(rowBackground)

                        HStack {
                            Text("Preview")
                                .foregroundStyle(.secondary)
                            Spacer()
                            SubmitButtonPreview(style: submitButtonStyle, colorScheme: colorScheme)
                        }
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Translate Button", systemImage: "paperplane.fill")
                    } footer: {
                        Text("Shown below the transcription field when you have text ready to translate.")
                    }

                    // MARK: - Flashcards
                    Section {
                        Picker("How to Read", selection: $flashcardReadingLocationRaw) {
                            ForEach(FlashcardReadingLocation.allCases) { location in
                                Text(location.label).tag(location.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .listRowBackground(rowBackground)

                        Toggle("Part of Speech", isOn: $flashcardShowPartOfSpeech)
                            .listRowBackground(rowBackground)

                        Toggle("Example Sentence", isOn: $flashcardShowExample)
                            .listRowBackground(rowBackground)

                        Toggle("Example Translation", isOn: $flashcardShowExampleTranslation)
                            .disabled(!flashcardShowExample)
                            .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Flashcards", systemImage: "rectangle.stack.fill")
                    } footer: {
                        Text(isSubscribed ? "Choose what appears on each side of saved-word flashcards." : "Flashcard review is included with Kotoba Pro.")
                    }
                    .disabled(!isSubscribed)

                    // MARK: - Kotoba Pro
                    Section {
                        ProFeatureRow(
                            title: "Unlimited translations",
                            subtitle: "Keep translating after the free daily limit.",
                            systemImage: "infinity",
                            isUnlocked: isSubscribed
                        ) {
                            if !isSubscribed { showPaywall = true }
                        }
                        .listRowBackground(rowBackground)

                        ProFeatureRow(
                            title: "Saved library",
                            subtitle: "Save translations and vocabulary words.",
                            systemImage: "heart.fill",
                            isUnlocked: isSubscribed
                        ) {
                            if !isSubscribed { showPaywall = true }
                        }
                        .listRowBackground(rowBackground)

                        ProFeatureRow(
                            title: "Flashcards",
                            subtitle: "Review saved words with custom study cards.",
                            systemImage: "rectangle.stack.fill",
                            isUnlocked: isSubscribed
                        ) {
                            if !isSubscribed { showPaywall = true }
                        }
                        .listRowBackground(rowBackground)

                        ProFeatureRow(
                            title: "Custom context",
                            subtitle: "Guide tone, setting, and phrasing.",
                            systemImage: "slider.horizontal.3",
                            isUnlocked: isSubscribed
                        ) {
                            if !isSubscribed { showPaywall = true }
                        }
                        .listRowBackground(rowBackground)

                        ProFeatureRow(
                            title: "Reply coach",
                            subtitle: "Generate and practice natural replies.",
                            systemImage: "bubble.left.and.bubble.right.fill",
                            isUnlocked: isSubscribed
                        ) {
                            if !isSubscribed { showPaywall = true }
                        }
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Kotoba Pro", systemImage: "sparkles")
                    } footer: {
                        Text("Voice input, language selection, corrected English, vocabulary extraction, dictionary search, and furigana stay free.")
                    }

                    #if DEBUG
                    // MARK: - Developer
                    Section {
                        Toggle("Pro Testing Override", isOn: $isSubscribed)
                            .listRowBackground(rowBackground)

                        Picker("Translation Model", selection: $debugTranslationModel) {
                            ForEach(TranslationModelOption.allCases) { model in
                                Text(model.label).tag(model.rawValue)
                            }
                        }
                        .pickerStyle(.menu)
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Developer", systemImage: "hammer.fill")
                    } footer: {
                        Text("Debug-only controls. Hidden in release builds.")
                    }
                    #endif

                    // MARK: - Support
                    Section {
                        LinkRow(label: "Contact Us") {
                            if let url = URL(string: "mailto:support@kotoba-app.com") {
                                UIApplication.shared.open(url)
                            }
                        }
                        .listRowBackground(rowBackground)

                        LinkRow(label: "Rate on App Store") {
                            showRateAlert = true
                        }
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("Support", systemImage: "questionmark.circle")
                    }

                    // MARK: - About
                    Section {
                        HStack {
                            Text("Version")
                            Spacer()
                            Text(appVersion)
                                .foregroundColor(.secondary)
                        }
                        .listRowBackground(rowBackground)

                        LinkRow(label: "Privacy Policy") {
                            if let url = URL(string: "https://kotoba-app.com/privacy") {
                                UIApplication.shared.open(url)
                            }
                        }
                        .listRowBackground(rowBackground)

                        LinkRow(label: "Terms of Service") {
                            if let url = URL(string: "https://kotoba-app.com/terms") {
                                UIApplication.shared.open(url)
                            }
                        }
                        .listRowBackground(rowBackground)
                    } header: {
                        sectionHeader("About", systemImage: "info.circle")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                }
            }
            .navigationBarHidden(true)
            .tint(.brandSecondary)
            .alert("Coming Soon", isPresented: $showRateAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Rating will be available once the app is on the App Store.")
            }
            .fullScreenCover(isPresented: $showPaywall) {
                PaywallView()
            }
        }
    }
}

#Preview {
    SettingsView()
        .preferredColorScheme(.dark)
}
