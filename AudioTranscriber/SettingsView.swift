import SwiftUI

private struct LinkRow: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .foregroundColor(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.5))
            }
        }
    }
}

struct SettingsView: View {
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("isSubscribed") private var isSubscribed = false
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @Environment(\.dismiss) private var dismiss
    @State private var showRateAlert = false

    private var colorScheme: ColorScheme? {
        switch appTheme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        NavigationView {
            Form {
                // MARK: - App Header
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.vermillion, .deepVermillion],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kotoba")
                                .font(.system(size: 18, weight: .bold))
                            Text("Speech to Japanese Translation")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                // MARK: - Appearance
                Section {
                    Picker("Theme", selection: $appTheme) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Label("Appearance", systemImage: "paintbrush.fill")
                }

                // MARK: - Subscription
                Section {
                    Toggle("Corrected English", isOn: $showCorrectedEnglish)
                    Toggle("Vocabulary", isOn: $isSubscribed)
                } header: {
                    Label("Subscription", systemImage: "star.fill")
                } footer: {
                    Text("Toggle premium features for testing.")
                }

                // MARK: - Support
                Section {
                    LinkRow(label: "Contact Us") {
                        if let url = URL(string: "mailto:support@kotoba-app.com") {
                            UIApplication.shared.open(url)
                        }
                    }

                    LinkRow(label: "Rate on App Store") {
                        showRateAlert = true
                    }
                } header: {
                    Label("Support", systemImage: "questionmark.circle")
                }

                // MARK: - About
                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(appVersion)
                            .foregroundColor(.secondary)
                    }

                    LinkRow(label: "Privacy Policy") {
                        if let url = URL(string: "https://kotoba-app.com/privacy") {
                            UIApplication.shared.open(url)
                        }
                    }

                    LinkRow(label: "Terms of Service") {
                        if let url = URL(string: "https://kotoba-app.com/terms") {
                            UIApplication.shared.open(url)
                        }
                    }
                } header: {
                    Label("About", systemImage: "info.circle")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .tint(.vermillion)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .preferredColorScheme(colorScheme)
            .alert("Coming Soon", isPresented: $showRateAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Rating will be available once the app is on the App Store.")
            }
        }
    }
}

#Preview {
    SettingsView()
        .preferredColorScheme(.dark)
}
