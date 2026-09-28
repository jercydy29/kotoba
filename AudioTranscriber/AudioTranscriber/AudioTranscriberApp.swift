import SwiftUI

@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"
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
        }
    }
}
