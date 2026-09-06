# Settings Screen Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign SettingsView with Appearance (theme picker), Subscription toggles, Support links, and About section, plus dynamic theme support at the app level.

**Architecture:** Two files changed — `SettingsView.swift` gets a full body rewrite with 5 sections, `AudioTranscriberApp.swift` gets dynamic theme support via `@AppStorage`. All links use `UIApplication.shared.open()`.

**Tech Stack:** SwiftUI, `@AppStorage`, `Bundle.main`

**Spec:** `docs/superpowers/specs/2026-03-23-settings-redesign-design.md`

---

### Task 1: Add dynamic theme support to AudioTranscriberApp

**Files:**
- Modify: `AudioTranscriber/AudioTranscriberApp.swift:4-12`

- [ ] **Step 1: Add `@AppStorage` and computed property for theme**

Add the theme storage and mapping to `KotobaApp`:

```swift
@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"

    private var colorScheme: ColorScheme? {
        switch appTheme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(colorScheme)
                .tint(.vermillion)
        }
    }
}
```

This replaces the hardcoded `.preferredColorScheme(.dark)` with a dynamic value. The `"system"` default maps to `nil`, which follows the device setting.

- [ ] **Step 2: Build to verify no errors**

Run: `xcodebuild -scheme AudioTranscriber -destination 'platform=iOS Simulator,name=iPhone 16' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 3: Commit**

```bash
git add AudioTranscriber/AudioTranscriberApp.swift
git commit -m "feat: add dynamic theme support via AppStorage"
```

---

### Task 2: Rewrite SettingsView with all sections

**Files:**
- Modify: `AudioTranscriber/SettingsView.swift` (full body rewrite)

- [ ] **Step 1: Rewrite SettingsView**

Replace the entire contents of `SettingsView.swift` with:

```swift
import SwiftUI

struct SettingsView: View {
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage("isSubscribed") private var isSubscribed = false
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @Environment(\.dismiss) private var dismiss
    @State private var showRateAlert = false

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
                    Button {
                        if let url = URL(string: "mailto:support@kotoba-app.com") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("Contact Us")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.5))
                        }
                    }

                    Button {
                        showRateAlert = true
                    } label: {
                        HStack {
                            Text("Rate on App Store")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.5))
                        }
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

                    Button {
                        if let url = URL(string: "https://kotoba-app.com/privacy") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("Privacy Policy")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.5))
                        }
                    }

                    Button {
                        if let url = URL(string: "https://kotoba-app.com/terms") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("Terms of Service")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary.opacity(0.5))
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
```

- [ ] **Step 2: Build to verify no errors**

Run: `xcodebuild -scheme AudioTranscriber -destination 'platform=iOS Simulator,name=iPhone 16' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 3: Commit**

```bash
git add AudioTranscriber/SettingsView.swift
git commit -m "feat: redesign settings with appearance, support, and about sections"
```
