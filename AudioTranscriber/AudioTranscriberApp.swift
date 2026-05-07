import SwiftUI

@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(.brandSecondary)
                .onAppear { AppTheme.applyInterfaceStyle(for: appTheme) }
                .onChange(of: appTheme) { newValue in
                    AppTheme.applyInterfaceStyle(for: newValue)
                }
        }
    }
}
