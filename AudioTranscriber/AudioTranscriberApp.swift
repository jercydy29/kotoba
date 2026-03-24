import SwiftUI
import UIKit

@main
struct KotobaApp: App {
    @AppStorage("appTheme") private var appTheme = "system"

    private var interfaceStyle: UIUserInterfaceStyle {
        switch appTheme {
        case "light": return .light
        case "dark": return .dark
        default: return .unspecified
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modifier(WindowAppearanceModifier(style: interfaceStyle))
                .tint(.vermillion)
        }
    }
}

private struct WindowAppearanceModifier: ViewModifier {
    let style: UIUserInterfaceStyle

    func body(content: Content) -> some View {
        content.background(WindowAppearanceView(style: style))
    }
}

private struct WindowAppearanceView: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        DispatchQueue.main.async {
            view.window?.overrideUserInterfaceStyle = style
        }
    }
}

// MARK: - Sumi & Shu Design Palette

extension Color {
    static let vermillion = Color(red: 0.87, green: 0.33, blue: 0.18)
    static let deepVermillion = Color(red: 0.72, green: 0.20, blue: 0.12)
    static let jade = Color(red: 0.40, green: 0.75, blue: 0.65)
    static let sakura = Color(red: 0.90, green: 0.55, blue: 0.65)
    static let amber = Color(red: 0.85, green: 0.68, blue: 0.35)
}
