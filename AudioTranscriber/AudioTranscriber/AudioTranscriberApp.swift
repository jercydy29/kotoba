import SwiftUI

@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"
    @AppStorage(KotobaOnboarding.completedKey) private var hasCompletedOnboarding = false
    @AppStorage(KotobaOnboarding.aiConsentKey) private var hasAIConsent = false
    @StateObject private var storeKit = StoreKitManager()

    init() {
        KotobaChrome.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(KotobaTheme.link)
                .environmentObject(storeKit)
                .onAppear { KotobaAppearance.apply(appTheme) }
                .onChange(of: appTheme) { newValue in
                    KotobaAppearance.apply(newValue)
                }
                .fullScreenCover(isPresented: Binding(
                    get: { !hasCompletedOnboarding },
                    set: { isPresented in if !isPresented { hasCompletedOnboarding = true } }
                )) {
                    OnboardingFlow(
                        onAgreement: { allowsAI in if allowsAI { hasAIConsent = true } },
                        onFinish: { hasCompletedOnboarding = true }
                    )
                    .tint(KotobaTheme.link)
                    .environmentObject(storeKit)
                }
        }
    }
}
