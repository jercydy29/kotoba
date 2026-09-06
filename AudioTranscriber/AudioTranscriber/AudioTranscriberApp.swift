import SwiftUI

@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"
    @StateObject private var storeKit = StoreKitManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(.brandSecondary)
                .environmentObject(storeKit)
                .onAppear { AppTheme.applyInterfaceStyle(for: appTheme) }
                .onChange(of: appTheme) { newValue in
                    AppTheme.applyInterfaceStyle(for: newValue)
                }
        }
    }
}
