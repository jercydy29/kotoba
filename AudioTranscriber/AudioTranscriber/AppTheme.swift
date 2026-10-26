import SwiftUI
import UIKit

// Kotoba's design layer. It follows the Notion-inspired system implemented in the
// iPhone Inbox app (docs/design-reference/inbox): neutral semantic colors, Inter with
// a Japanese (Hiragino Sans) cascade, Lucide outline icons, flat rows, small radii,
// and restrained motion. Views use these roles, never raw colors or font names.

// MARK: - Color

extension UIColor {
    /// A light/dark pair, with optional stronger values for Increase Contrast.
    convenience init(light: UInt32, dark: UInt32, lightHighContrast: UInt32? = nil, darkHighContrast: UInt32? = nil) {
        self.init { traits in
            let high = traits.accessibilityContrast == .high
            let value: UInt32
            if traits.userInterfaceStyle == .dark {
                value = high ? (darkHighContrast ?? dark) : dark
            } else {
                value = high ? (lightHighContrast ?? light) : light
            }
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        }
    }
}

/// Semantic color roles and shared geometry for the whole app.
enum KotobaTheme {
    enum UI {
        static let canvas = UIColor(light: 0xFFFFFF, dark: 0x191919)
        static let surfaceSubtle = UIColor(light: 0xF7F7F5, dark: 0x222222, lightHighContrast: 0xF0F0EC, darkHighContrast: 0x262626)
        static let surfaceRaised = UIColor(light: 0xFFFFFF, dark: 0x272727)
        static let surfaceSelected = UIColor(light: 0xEFEFEB, dark: 0x30302E, lightHighContrast: 0xE4E4DE, darkHighContrast: 0x3A3A37)
        static let surfacePressed = UIColor(light: 0xE8E8E4, dark: 0x373734)
        static let textPrimary = UIColor(light: 0x37352F, dark: 0xE8E7E4, lightHighContrast: 0x201F1B, darkHighContrast: 0xF7F6F3)
        static let textSecondary = UIColor(light: 0x64635E, dark: 0xB5B3AD, lightHighContrast: 0x4A4944, darkHighContrast: 0xCFCDC7)
        static let textQuiet = UIColor(light: 0x69675F, dark: 0xAAA79F, lightHighContrast: 0x4F4D47, darkHighContrast: 0xC6C3BB)
        static let separator = UIColor(light: 0xE8E7E3, dark: 0x383835, lightHighContrast: 0x84817A, darkHighContrast: 0x85817A)
        static let controlBorder = UIColor(light: 0x84817A, dark: 0x85817A, lightHighContrast: 0x5B5953, darkHighContrast: 0xAEAAA2)
        static let actionFill = UIColor(light: 0x37352F, dark: 0xE8E7E4)
        static let onAction = UIColor(light: 0xFFFFFF, dark: 0x191919)
        /// Brand red from the octopus app icon, kept at the same hue in dark mode (lightened only
        /// enough for 4.5:1 text contrast). Links, tint, focus, and danger share it by design.
        static let link = UIColor(light: 0xB33A36, dark: 0xE45D58, lightHighContrast: 0x8E2A27, darkHighContrast: 0xE87673)
        static let successText = UIColor(light: 0x34694B, dark: 0xA1C4AE)
        static let successSurface = UIColor(light: 0xEDF3EE, dark: 0x25382B)
        static let warningText = UIColor(light: 0x865F20, dark: 0xE3C18A)
        static let warningSurface = UIColor(light: 0xF7F0DC, dark: 0x3B3021)
        static let dangerText = link
        static let dangerSurface = UIColor(light: 0xF9EEEE, dark: 0x2A1C1B)
        static let highlight = UIColor(light: 0xF6E3B4, dark: 0x5A4520)
    }

    static let canvas = Color(uiColor: UI.canvas)
    static let surfaceSubtle = Color(uiColor: UI.surfaceSubtle)
    static let surfaceRaised = Color(uiColor: UI.surfaceRaised)
    static let surfaceSelected = Color(uiColor: UI.surfaceSelected)
    static let surfacePressed = Color(uiColor: UI.surfacePressed)
    static let textPrimary = Color(uiColor: UI.textPrimary)
    static let textSecondary = Color(uiColor: UI.textSecondary)
    static let textQuiet = Color(uiColor: UI.textQuiet)
    /// Decorative only. Under Increase Contrast it becomes a real boundary.
    static let separator = Color(uiColor: UI.separator)
    /// Essential boundary around editable and selectable controls.
    static let controlBorder = Color(uiColor: UI.controlBorder)
    static let actionFill = Color(uiColor: UI.actionFill)
    static let onAction = Color(uiColor: UI.onAction)
    static let link = Color(uiColor: UI.link)
    static let successText = Color(uiColor: UI.successText)
    static let successSurface = Color(uiColor: UI.successSurface)
    static let warningText = Color(uiColor: UI.warningText)
    static let warningSurface = Color(uiColor: UI.warningSurface)
    static let dangerText = Color(uiColor: UI.dangerText)
    static let dangerSurface = Color(uiColor: UI.dangerSurface)
    /// Briefly identifies relevant text, such as a search match, without obscuring it.
    static let highlight = Color(uiColor: UI.highlight)

    // Spacing scale: 4, 8, 12, 16, 20, 24, 32, 40.
    static let pageInset: CGFloat = 24
    static let narrowPageInset: CGFloat = 16
    static let rootTopInset: CGFloat = 12
    /// Added above a page whose top meets a window edge with no status bar there (iPhone Duo
    /// shows it at the side). Page titles then start 24 pt down, the same as the side inset.
    static let bareTopEdgeInset: CGFloat = 8
    static let sectionSpacing: CGFloat = 32
    static let readingWidth: CGFloat = 680

    static let tagRadius: CGFloat = 4
    static let controlRadius: CGFloat = 6
    static let fieldRadius: CGFloat = 8
    static let bubbleRadius: CGFloat = 10

    /// Recording control: a stable rounded control inside the existing gesture target.
    static let recordControlSize: CGFloat = 64
}

// MARK: - Appearance

/// The Settings choice between following iOS and a fixed light or dark look. It is
/// applied to every window so sheets, alerts, and UIKit-backed views follow it too.
enum KotobaAppearance {
    static func style(for theme: String) -> UIUserInterfaceStyle {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return .unspecified
        }
    }

    @MainActor static func apply(_ theme: String) {
        let style = style(for: theme)
        for scene in UIApplication.shared.connectedScenes {
            for window in (scene as? UIWindowScene)?.windows ?? [] {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}

/// Opaque, neutral UIKit chrome for navigation bars and native segmented controls.
enum KotobaChrome {
    @MainActor static func configure() {
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = KotobaTheme.UI.canvas
        bar.shadowColor = KotobaTheme.UI.separator
        bar.titleTextAttributes = [
            .foregroundColor: KotobaTheme.UI.textPrimary,
            .font: KotobaFonts.uiFont(.sectionHeading)
        ]
        bar.largeTitleTextAttributes = [
            .foregroundColor: KotobaTheme.UI.textPrimary,
            .font: KotobaFonts.uiFont(.rootTitle)
        ]
        let buttonAppearance = UIBarButtonItemAppearance()
        buttonAppearance.normal.titleTextAttributes = [.font: KotobaFonts.uiFont(.control)]
        bar.buttonAppearance = buttonAppearance
        bar.doneButtonAppearance = buttonAppearance
        UINavigationBar.appearance().standardAppearance = bar
        UINavigationBar.appearance().scrollEdgeAppearance = bar
        UINavigationBar.appearance().compactAppearance = bar

        let segmented = UISegmentedControl.appearance()
        segmented.setTitleTextAttributes([.font: KotobaFonts.uiFont(.control, weight: .medium)], for: .normal)
        segmented.setTitleTextAttributes([.font: KotobaFonts.uiFont(.control, weight: .semibold)], for: .selected)
    }
}

// MARK: - Typography

/// Inter faces bundled in `Fonts/` (Inter 4.1, SIL OFL 1.1).
enum KotobaFontWeight: Int, Comparable, CaseIterable {
    case regular, medium, semibold, bold

    var postScriptName: String {
        switch self {
        case .regular: return "Inter-Regular"
        case .medium: return "Inter-Medium"
        case .semibold: return "Inter-SemiBold"
        case .bold: return "Inter-Bold"
        }
    }

    /// The installed iOS Japanese face that follows Inter in the cascade. iOS ships
    /// Hiragino Sans W3, W6, and W7; it is referenced, never bundled.
    var japaneseFaceName: String {
        switch self {
        case .regular, .medium: return "HiraginoSans-W3"
        case .semibold: return "HiraginoSans-W6"
        case .bold: return "HiraginoSans-W7"
        }
    }

    var systemWeight: UIFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    /// Bold Text raises each face one step, as the system font does.
    var legible: KotobaFontWeight {
        KotobaFontWeight(rawValue: min(rawValue + 1, KotobaFontWeight.bold.rawValue)) ?? .bold
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A type role: base size at the default text setting, weight, the Dynamic Type
/// style it scales with, and the extra line spacing that reaches its line height.
struct KotobaTextStyle: Hashable {
    let size: CGFloat
    let weight: KotobaFontWeight
    let textStyle: UIFont.TextStyle
    let lineSpacing: CGFloat
    var tracking: CGFloat = 0
    /// Short labels are set in capitals.
    var uppercase = false

    static let rootTitle = KotobaTextStyle(size: 32, weight: .bold, textStyle: .largeTitle, lineSpacing: 4, tracking: -0.4)
    static let detailTitle = KotobaTextStyle(size: 24, weight: .semibold, textStyle: .title2, lineSpacing: 5)
    /// The primary translated sentence or the front of a study card.
    static let learning = KotobaTextStyle(size: 22, weight: .medium, textStyle: .title2, lineSpacing: 6)
    static let body = KotobaTextStyle(size: 17, weight: .regular, textStyle: .body, lineSpacing: 6)
    static let sectionHeading = KotobaTextStyle(size: 16, weight: .semibold, textStyle: .headline, lineSpacing: 4)
    static let listTitle = KotobaTextStyle(size: 16, weight: .medium, textStyle: .headline, lineSpacing: 4)
    static let control = KotobaTextStyle(size: 15, weight: .medium, textStyle: .subheadline, lineSpacing: 4)
    static let property = KotobaTextStyle(size: 15, weight: .regular, textStyle: .subheadline, lineSpacing: 4)
    static let listPreview = KotobaTextStyle(size: 14, weight: .regular, textStyle: .subheadline, lineSpacing: 4)
    static let meta = KotobaTextStyle(size: 13, weight: .regular, textStyle: .footnote, lineSpacing: 3)
    static let tag = KotobaTextStyle(size: 12, weight: .medium, textStyle: .caption1, lineSpacing: 2)
    /// A short uppercase label, such as onboarding's "01 | Welcome" and "01 / 04".
    static let label = KotobaTextStyle(size: 12, weight: .medium, textStyle: .footnote, lineSpacing: 2, tracking: 0.6, uppercase: true)
    /// Furigana above its word. Space for it is reserved by the ruby layout.
    static let ruby = KotobaTextStyle(size: 12, weight: .regular, textStyle: .caption1, lineSpacing: 0)
    /// A single kanji specimen; not ordinary body text.
    static let studyCharacter = KotobaTextStyle(size: 44, weight: .medium, textStyle: .largeTitle, lineSpacing: 0)

    func weight(_ weight: KotobaFontWeight) -> KotobaTextStyle {
        KotobaTextStyle(size: size, weight: weight, textStyle: textStyle, lineSpacing: lineSpacing, tracking: tracking, uppercase: uppercase)
    }

    func size(_ size: CGFloat) -> KotobaTextStyle {
        KotobaTextStyle(size: size, weight: weight, textStyle: textStyle, lineSpacing: lineSpacing, tracking: tracking, uppercase: uppercase)
    }
}

/// Which installed face should render CJK ideographs that Inter lacks.
enum KotobaScript: Hashable {
    /// Japanese glyph forms (Hiragino Sans) follow Inter. The default: Kotoba's content is Japanese.
    case japanese
    /// No Japanese preference; iOS chooses, for example for Chinese or Korean source text.
    case system

    static func forSourceLanguage(_ rawValue: String) -> KotobaScript {
        rawValue.hasPrefix("zh") || rawValue.hasPrefix("ko") ? .system : .japanese
    }
}

enum KotobaFonts {
    private struct CacheKey: Hashable {
        let style: KotobaTextStyle
        let face: KotobaFontWeight
        let category: String
        let script: KotobaScript
    }

    private static var cache: [CacheKey: UIFont] = [:]
    private static let cacheLock = NSLock()

    /// True only when every bundled Inter face registered from the app bundle.
    static var interAvailable: Bool {
        KotobaFontWeight.allCases.allSatisfy { UIFont(name: $0.postScriptName, size: 12) != nil }
    }

    /// A scaled Inter font whose cascade renders Japanese in Hiragino Sans, then any other
    /// script (Korean, Thai, Devanagari, Arabic, …) through the iOS cascade.
    static func uiFont(
        _ style: KotobaTextStyle,
        weight: KotobaFontWeight? = nil,
        sizeCategory: UIContentSizeCategory = UIApplication.shared.preferredContentSizeCategory,
        boldText: Bool = UIAccessibility.isBoldTextEnabled,
        script: KotobaScript = .japanese
    ) -> UIFont {
        var face = weight ?? style.weight
        if boldText { face = face.legible }
        let key = CacheKey(style: style, face: face, category: sizeCategory.rawValue, script: script)

        cacheLock.lock()
        if let cached = cache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let traits = UITraitCollection(preferredContentSizeCategory: sizeCategory)
        let size = UIFontMetrics(forTextStyle: style.textStyle).scaledValue(for: style.size, compatibleWith: traits)
        var descriptor = UIFontDescriptor(name: face.postScriptName, size: size)
        if script == .japanese {
            descriptor = descriptor.addingAttributes([
                .cascadeList: [UIFontDescriptor(name: face.japaneseFaceName, size: size)]
            ])
        }
        let font: UIFont
        if UIFont(name: face.postScriptName, size: size) != nil {
            font = UIFont(descriptor: descriptor, size: size)
        } else {
            font = UIFont.systemFont(ofSize: size, weight: face.systemWeight)
        }

        cacheLock.lock()
        cache[key] = font
        cacheLock.unlock()
        return font
    }

    static func contentSizeCategory(for size: DynamicTypeSize) -> UIContentSizeCategory {
        switch size {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

private struct KotobaTextModifier: ViewModifier {
    let style: KotobaTextStyle
    let weight: KotobaFontWeight?
    let script: KotobaScript
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let styled = content
            .font(Font(KotobaFonts.uiFont(
                style,
                weight: weight,
                sizeCategory: KotobaFonts.contentSizeCategory(for: dynamicTypeSize),
                boldText: legibilityWeight == .bold,
                script: script
            ) as CTFont))
            .lineSpacing(style.lineSpacing)
            .tracking(style.tracking)
        // Only uppercase roles set a case: a nil case here would override a container's own.
        if style.uppercase {
            styled.textCase(.uppercase)
        } else {
            styled
        }
    }
}

extension View {
    /// Applies an Inter role with Dynamic Type, Bold Text, and the Japanese cascade.
    func kotobaFont(_ style: KotobaTextStyle, weight: KotobaFontWeight? = nil, script: KotobaScript = .japanese) -> some View {
        modifier(KotobaTextModifier(style: style, weight: weight, script: script))
    }

    /// 24 pt page margins, or 16 pt when the page is narrower than 375 pt.
    func kotobaPageInsets() -> some View { modifier(KotobaPageInsets()) }

    /// Centers content at a comfortable reading width while it stays left aligned.
    func kotobaReadingWidth() -> some View {
        frame(maxWidth: KotobaTheme.readingWidth, alignment: .leading).frame(maxWidth: .infinity)
    }

    /// Guarantees a 44 × 44 pt interactive area around a small control.
    func minimumTapTarget(_ size: CGFloat = 44) -> some View {
        frame(minWidth: size, minHeight: size).contentShape(Rectangle())
    }
}

private struct KotobaPageInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct KotobaTopEdgeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// The horizontal page inset of the enclosing `kotobaPageInsets()`, or 0 outside one.
    var kotobaPageInset: CGFloat {
        get { self[KotobaPageInsetKey.self] }
        set { self[KotobaPageInsetKey.self] = newValue }
    }

    /// `KotobaTheme.bareTopEdgeInset` for a page that starts at a window's top edge with no status
    /// bar there; 0 under a status bar and in sheets, whose card already sets them off the edge.
    var kotobaTopEdgeInset: CGFloat {
        get { self[KotobaTopEdgeInsetKey.self] }
        set { self[KotobaTopEdgeInsetKey.self] = newValue }
    }

    /// True on an iPhone Duo, where bottom controls sit on the safe-area edge with no padding
    /// below them (user decision, October 26, 2026), in sheets and covers too. False on other iPhones.
    var kotobaBottomHugsSafeArea: Bool {
        get { self[KotobaBottomHugsSafeAreaKey.self] }
        set { self[KotobaBottomHugsSafeAreaKey.self] = newValue }
    }

    /// The keyboard regions a page beside a Duo's dictionary column ignores: `.keyboard` while someone
    /// types in the column, so the page stays put and the keyboard covers its bottom controls. Pages in a
    /// navigation container apply it inside, where the keyboard avoidance happens.
    var kotobaIgnoredKeyboardRegions: SafeAreaRegions {
        get { self[KotobaIgnoredKeyboardRegionsKey.self] }
        set { self[KotobaIgnoredKeyboardRegionsKey.self] = newValue }
    }
}

private struct KotobaIgnoredKeyboardRegionsKey: EnvironmentKey {
    static let defaultValue: SafeAreaRegions = []
}

private struct KotobaBottomHugsSafeAreaKey: EnvironmentKey {
    static let defaultValue = false
}

/// Whether the software keyboard is on screen, from UIKit's keyboard notifications. A view's safe area
/// does not always include the keyboard (the dictionary column's does not), so iPhone Duo layouts that
/// change with the keyboard read this instead.
@MainActor
final class KotobaKeyboard: ObservableObject {
    static let shared = KotobaKeyboard()

    @Published private(set) var isVisible = false
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            // With a hardware keyboard the software one is parked below the screen.
            let screenHeight = (notification.object as? UIScreen)?.bounds.height ?? frame.maxY
            let isVisible = frame.height > 0 && frame.minY < screenHeight - 1
            Task { @MainActor in self?.isVisible = isVisible }
        }
    }
}

/// A horizontal row that scrolls past the page insets to the screen edges, so items are cut
/// by the screen edge rather than by an invisible line, while the first item keeps the page's
/// left rail.
struct KotobaEdgeScrollRow<Content: View>: View {
    @Environment(\.kotobaPageInset) private var inset
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content.padding(.horizontal, inset)
        }
        .padding(.horizontal, -inset)
    }
}

private struct KotobaPageInsets: ViewModifier {
    @State private var width: CGFloat = 393

    func body(content: Content) -> some View {
        let inset = width < 375 ? KotobaTheme.narrowPageInset : KotobaTheme.pageInset
        content
            .environment(\.kotobaPageInset, inset)
            .padding(.horizontal, inset)
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { width = proxy.size.width }
                        .onChange(of: proxy.size.width) { width = $0 }
                }
            )
    }
}

// MARK: - Motion

enum KotobaMotion {
    /// Press, choice, and small state changes. Reduce Motion keeps them at 100 ms or less.
    static func quick(_ reduceMotion: Bool) -> Animation { .easeOut(duration: reduceMotion ? 0.08 : 0.12) }
    /// Local height changes such as a disclosure. With Reduce Motion the change is immediate.
    static func expand(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeInOut(duration: 0.18) }
    /// New content appearing in place.
    static func fade(_ reduceMotion: Bool) -> Animation { .easeOut(duration: reduceMotion ? 0.1 : 0.15) }
    /// Flashcard reveal: a brief opacity change, immediate with Reduce Motion.
    static func reveal(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeOut(duration: 0.14) }
    /// Page slides and required scroll repositioning. Immediate with Reduce Motion.
    static func move(_ reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeOut(duration: 0.22) }

    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
}

/// Runs a state change with an optional animation; `nil` applies it immediately.
func withKotobaAnimation<Result>(_ animation: Animation?, _ body: () throws -> Result) rethrows -> Result {
    if let animation {
        return try withAnimation(animation, body)
    }
    var transaction = Transaction()
    transaction.disablesAnimations = true
    return try withTransaction(transaction, body)
}

extension View {
    /// Reports how far a page must start to the right to slide in from off-screen: this view's
    /// width plus its side safe areas. Use it instead of `UIScreen.main`, which doesn't follow
    /// the window on resizable displays such as iPhone Duo.
    func onPageSlideDistanceChange(_ action: @escaping (CGFloat) -> Void) -> some View {
        onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
        } action: { distance in
            action(distance)
        }
    }
}

// MARK: - Icons

/// App-drawn icons are Lucide 1.48.0 line icons (ISC license, `Resources/LUCIDE-LICENSE.txt`)
/// at a 1.5 stroke, stored as template SVGs in `Assets.xcassets/Lucide`. Native iOS-owned
/// surfaces (alerts, system sheets, App Shortcut metadata) keep their own symbols.
enum KotobaIcon: String, CaseIterable {
    case mic
    case stop = "square"
    case close = "x"
    case clear = "circle-x"
    case languages
    case dictionary = "book-open"
    case wordBook = "book-a"
    case search
    case history
    case heart
    /// The heart filled in, for something already saved.
    case heartFill = "heart-fill"
    case cards = "layers"
    case speaker = "volume-2"
    case handwriting = "pen-line"
    case sliders = "sliders-horizontal"
    case settings
    case trash = "trash-2"
    case copy
    case check
    case checkCircle = "circle-check"
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case chevronDown = "chevron-down"
    case chevronUp = "chevron-up"
    case chevronsUpDown = "chevrons-up-down"
    case info
    case alert = "circle-alert"
    case warning = "triangle-alert"
    case arrowUp = "arrow-up"
    case retry = "rotate-cw"
    case restart = "rotate-ccw"
    case restore = "corner-up-left"
    case undo = "undo-2"
    case deleteBackward = "delete"
    case sparkles
    case shuffle
    case list
    case keyboard
    case more = "ellipsis"
    case type
    case quote = "text-quote"
    case importFile = "import"
    case help = "circle-help"
    case send
    case palette
    case infinity
    case hammer
    case conversation = "messages-square"
    case lock
    case reply
    case offline = "wifi-off"
    case download
    case externalLink = "external-link"
    case mail
    case star
    case plus
    case pencil
    case eye
    case eyeOff = "eye-off"
    case audioLines = "audio-lines"
    case arrowRight = "arrow-right"

    var assetName: String { "lucide-" + rawValue }
}

/// A Lucide icon sized in points and scaled with Dynamic Type. Decorative unless labeled.
struct KotobaSymbol: View {
    let icon: KotobaIcon
    var size: CGFloat = 17
    var label: String?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ icon: KotobaIcon, size: CGFloat = 17, label: String? = nil) {
        self.icon = icon
        self.size = size
        self.label = label
    }

    var body: some View {
        let image = Image(icon.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size * scale, height: size * scale)
            // Sit on the text baseline like a symbol: the glyph's lower edge hangs
            // slightly below the baseline of neighboring text.
            .alignmentGuide(.firstTextBaseline) { $0.height * 0.82 }
            .alignmentGuide(.lastTextBaseline) { $0.height * 0.82 }
        if let label {
            image.accessibilityLabel(Text(label))
        } else {
            image.accessibilityHidden(true)
        }
    }
}

extension Label where Title == Text, Icon == KotobaSymbol {
    /// Text with a Lucide icon sized to sit beside control text.
    @MainActor
    init(_ title: String, icon: KotobaIcon, size: CGFloat = 16) {
        self.init { Text(title) } icon: { KotobaSymbol(icon, size: size) }
    }
}

extension Label where Title == Text, Icon == Image {
    /// For menus, swipe actions, and toolbars, where iOS sizes the image.
    init(_ title: String, menuIcon: KotobaIcon) {
        self.init(title, image: menuIcon.assetName)
    }
}

// MARK: - Headings

/// One left-aligned page title with optional trailing 44 pt controls.
struct KotobaPageHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        // One line when the title and controls fit; otherwise the controls move below the
        // title so large text never breaks a word.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                titleText.fixedSize()
                Spacer(minLength: 12)
                trailing
            }
            VStack(alignment: .leading, spacing: 4) {
                titleText.fixedSize(horizontal: false, vertical: true)
                trailing
            }
        }
        .frame(minHeight: 44)
    }

    private var titleText: some View {
        Text(title)
            .kotobaFont(.rootTitle)
            .foregroundStyle(KotobaTheme.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

extension KotobaPageHeader where Trailing == EmptyView {
    init(_ title: String) { self.init(title) { EmptyView() } }
}

/// A 16 pt semibold section heading in sentence case, with an optional compact action.
struct KotobaSectionHeading<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .kotobaFont(.sectionHeading)
                .foregroundStyle(KotobaTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension KotobaSectionHeading where Trailing == EmptyView {
    init(_ title: String) { self.init(title) { EmptyView() } }
}

// MARK: - Buttons

enum KotobaButtonKind { case primary, secondary, tertiary, destructive }

/// One neutral filled primary per task; secondary actions use a readable border.
struct KotobaButtonStyle: ButtonStyle {
    var kind: KotobaButtonKind = .primary
    var fullWidth = true
    var minHeight: CGFloat = 48
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kotobaFont(.control, weight: kind == .primary ? .semibold : .medium)
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .tertiary ? 4 : 16)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: minHeight)
            .background(background(pressed: configuration.isPressed),
                        in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .overlay {
                if kind == .secondary || kind == .destructive {
                    RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous)
                        .strokeBorder(kind == .destructive ? KotobaTheme.dangerText : KotobaTheme.controlBorder)
                        .opacity(isEnabled ? 1 : 0.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .animation(.easeOut(duration: configuration.isPressed ? 0.09 : (reduceMotion ? 0.1 : 0.14)), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return isEnabled ? KotobaTheme.onAction : KotobaTheme.textSecondary
        case .secondary, .tertiary: return isEnabled ? KotobaTheme.textPrimary : KotobaTheme.textQuiet
        case .destructive: return KotobaTheme.dangerText
        }
    }

    private func background(pressed: Bool) -> Color {
        switch kind {
        case .primary:
            guard isEnabled else { return KotobaTheme.surfaceSelected }
            return pressed ? KotobaTheme.actionFill.opacity(0.82) : KotobaTheme.actionFill
        case .secondary, .tertiary, .destructive:
            return pressed ? KotobaTheme.surfacePressed : Color.clear
        }
    }
}

extension ButtonStyle where Self == KotobaButtonStyle {
    static var kotobaPrimary: KotobaButtonStyle { KotobaButtonStyle(kind: .primary) }
    static var kotobaSecondary: KotobaButtonStyle { KotobaButtonStyle(kind: .secondary) }
    static var kotobaTertiary: KotobaButtonStyle { KotobaButtonStyle(kind: .tertiary, fullWidth: false, minHeight: 44) }
    static var kotobaDestructive: KotobaButtonStyle { KotobaButtonStyle(kind: .destructive) }

    static func kotoba(_ kind: KotobaButtonKind, fullWidth: Bool = true, minHeight: CGFloat = 48) -> KotobaButtonStyle {
        KotobaButtonStyle(kind: kind, fullWidth: fullWidth, minHeight: minHeight)
    }
}

/// Rows and plain controls: a neutral pressed surface fades in; text never moves or scales.
struct KotobaPressStyle: ButtonStyle {
    var radius: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? KotobaTheme.surfacePressed : Color.clear,
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: configuration.isPressed ? 0.09 : (reduceMotion ? 0.1 : 0.14)), value: configuration.isPressed)
    }
}

/// A plain icon control: 44 pt target, shared glyph, no decorative circle. A selected
/// control (saved, playing) gets a neutral fill and the selected trait.
struct KotobaIconButton: View {
    let icon: KotobaIcon
    let label: String
    var size: CGFloat = 18
    var isSelected = false
    var isLoading = false
    var tint: Color = KotobaTheme.textPrimary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    KotobaSymbol(icon, size: size)
                }
            }
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(isSelected ? KotobaTheme.surfaceSelected : Color.clear,
                        in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle(radius: KotobaTheme.controlRadius))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A readable text link in the `link` role with a genuine 44 pt hit area.
struct KotobaLinkLabel: View {
    let title: String
    var icon: KotobaIcon? = .arrowRight

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            if let icon {
                KotobaSymbol(icon, size: 13)
            }
        }
        .kotobaFont(.control)
        .foregroundStyle(KotobaTheme.link)
        .frame(minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A compact labeled action placed near its content (Copy, Listen, Save …).
/// Icon and text sit side by side; the whole control is at least 44 pt tall.
struct KotobaInlineAction: View {
    let title: String
    let icon: KotobaIcon
    var isSelected = false
    var accessibilityLabel: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                KotobaSymbol(icon, size: 16)
                Text(title)
                    .kotobaFont(.control)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(KotobaTheme.textPrimary)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(isSelected ? KotobaTheme.surfaceSelected : Color.clear,
                        in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(KotobaPressStyle(radius: KotobaTheme.controlRadius))
        .accessibilityLabel(accessibilityLabel ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Choices

/// A choice or filter: a 6 pt rectangle, neutral selected fill, stronger label, selected trait.
struct KotobaChoiceStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kotobaFont(.control, weight: isSelected ? .semibold : .medium)
            .foregroundStyle(KotobaTheme.textPrimary)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(background(pressed: configuration.isPressed),
                        in: RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous)
                    .strokeBorder(isSelected ? KotobaTheme.textPrimary : KotobaTheme.controlBorder,
                                  lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: KotobaTheme.controlRadius, style: .continuous))
            .animation(KotobaMotion.quick(reduceMotion), value: isSelected)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func background(pressed: Bool) -> Color {
        if pressed { return KotobaTheme.surfacePressed }
        return isSelected ? KotobaTheme.surfaceSelected : KotobaTheme.canvas
    }
}

/// A compact selector of a few destinations that wraps at large text sizes instead of shrinking.
struct KotobaSegmentedChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // One scrolling row keeps the page content visible at the largest sizes.
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { choices }
                        .padding(.vertical, 1)
                }
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
                .onChange(of: selection) { proxy.scrollTo($0, anchor: .center) }
            }
        } else {
            FlowLayout(spacing: 8) { choices }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var choices: some View {
        ForEach(options.indices, id: \.self) { index in
            let option = options[index]
            Button(option.title) { selection = option.value }
                .buttonStyle(KotobaChoiceStyle(isSelected: selection == option.value))
                .fixedSize()
                .id(option.value)
        }
    }
}

// MARK: - Tags, callouts, separators

enum KotobaTone { case neutral, success, warning, danger }

extension KotobaTone {
    var text: Color {
        switch self {
        case .neutral: return KotobaTheme.textSecondary
        case .success: return KotobaTheme.successText
        case .warning: return KotobaTheme.warningText
        case .danger: return KotobaTheme.dangerText
        }
    }

    var surface: Color {
        switch self {
        case .neutral: return KotobaTheme.surfaceSubtle
        case .success: return KotobaTheme.successSurface
        case .warning: return KotobaTheme.warningSurface
        case .danger: return KotobaTheme.dangerSurface
        }
    }

    var tagSurface: Color { self == .neutral ? KotobaTheme.surfaceSelected : surface }
}

/// Short factual metadata in a small 4 pt rectangle (JLPT, Common, Pro).
struct KotobaTag: View {
    let text: String
    var tone: KotobaTone = .neutral
    var icon: KotobaIcon?

    var body: some View {
        HStack(spacing: 4) {
            if let icon { KotobaSymbol(icon, size: 11) }
            Text(text)
        }
        .kotobaFont(.tag)
        .foregroundStyle(tone == .neutral ? KotobaTheme.textPrimary : tone.text)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tone.tagSurface, in: RoundedRectangle(cornerRadius: KotobaTheme.tagRadius, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A purposeful callout: warning, error, permission, or supporting note, with a local action.
struct KotobaCallout<Content: View>: View {
    var icon: KotobaIcon?
    var tone: KotobaTone = .neutral
    var padding: CGFloat = 14
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let icon {
                KotobaSymbol(icon, size: 16)
                    .foregroundStyle(tone == .neutral ? KotobaTheme.textSecondary : tone.text)
                    .frame(width: 20, height: 22)
            }
            VStack(alignment: .leading, spacing: 6) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.surface, in: RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
    }
}

/// A hairline rule between already distinguishable content.
struct KotobaSeparator: View {
    var leading: CGFloat = 0
    var axis: Axis = .horizontal
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = 1 / max(displayScale, 1)
        Rectangle()
            .fill(KotobaTheme.separator)
            .frame(width: axis == .vertical ? hairline : nil, height: axis == .horizontal ? hairline : nil)
            .padding(.leading, leading)
            .accessibilityHidden(true)
    }
}

/// A secondary label with its primary value; stacks at large text sizes or for long values.
struct KotobaPropertyRow: View {
    let label: String
    let value: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize || value.count > 36
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(label)
                .kotobaFont(.property)
                .foregroundStyle(KotobaTheme.textSecondary)
                .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? nil : 72, alignment: .leading)
            Text(value)
                .kotobaFont(.property)
                .foregroundStyle(KotobaTheme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Label and value rows whose values share one column, sized to the longest label; each row
/// stacks at accessibility text sizes.
struct KotobaPropertyList: View {
    let rows: [(label: String, value: String)]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    KotobaPropertyRow(label: row.label, value: row.value)
                }
            }
        } else {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(row.label)
                            .kotobaFont(.property)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize()
                            .frame(minWidth: 72, alignment: .leading)
                        Text(row.value)
                            .kotobaFont(.property)
                            .foregroundStyle(KotobaTheme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Empty and error states: small icon, plain title, one truthful sentence, optional actions.
struct KotobaEmptyState<Actions: View>: View {
    let icon: KotobaIcon
    let title: String
    let message: String
    let mascot: KotobaMascotPose?
    let actions: Actions

    init(icon: KotobaIcon, title: String, message: String, mascot: KotobaMascotPose? = nil, @ViewBuilder actions: () -> Actions) {
        self.icon = icon
        self.title = title
        self.message = message
        self.mascot = mascot
        self.actions = actions()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let mascot {
                KotobaMascot(pose: mascot, size: 96)
                    .kotobaMascotEntrance()
                    .padding(.bottom, 10)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The octopus already marks the state, so the small icon would repeat it.
                if mascot == nil {
                    KotobaSymbol(icon, size: 16)
                        .foregroundStyle(KotobaTheme.textSecondary)
                }
                Text(title)
                    .kotobaFont(.sectionHeading)
                    .foregroundStyle(KotobaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(message)
                .kotobaFont(.listPreview)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            actions
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

extension KotobaEmptyState where Actions == EmptyView {
    init(icon: KotobaIcon, title: String, message: String, mascot: KotobaMascotPose? = nil) {
        self.init(icon: icon, title: title, message: message, mascot: mascot) { EmptyView() }
    }
}

// MARK: - Mascot

/// Kotoba's octopus from the app icon, reserved for small easter eggs: it appears only in a
/// specific state or after a specific action, never covers content, and is not page decoration.
/// Art is in `Assets.xcassets/Mascot` with a light sticker edge so it reads on dark canvases.
enum KotobaMascotPose: String, CaseIterable {
    case wave, perfect, puzzled, sleep, ink, peek

    var assetName: String { "octopus-\(rawValue)" }
}

struct KotobaMascot: View {
    let pose: KotobaMascotPose
    var size: CGFloat = 96
    /// Read by VoiceOver when the pose carries meaning; otherwise the mascot is hidden from it.
    var accessibilityLabel: String? = nil

    var body: some View {
        let image = Image(pose.assetName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
        if let accessibilityLabel {
            image.accessibilityLabel(accessibilityLabel)
        } else {
            image.accessibilityHidden(true)
        }
    }
}

/// A short rise-and-fade when the mascot appears; opacity only with Reduce Motion.
private struct KotobaMascotEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible || reduceMotion ? 0 : 10)
            .onAppear {
                withKotobaAnimation(reduceMotion ? KotobaMotion.fade(true) : .easeOut(duration: 0.24)) {
                    isVisible = true
                }
            }
    }
}

extension View {
    func kotobaMascotEntrance() -> some View {
        modifier(KotobaMascotEntrance())
    }
}

/// A small spinner with a plain status line. No fake progress.
struct KotobaLoadingLine: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(KotobaTheme.textSecondary)
            Text(text)
                .kotobaFont(.control)
                .foregroundStyle(KotobaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Fields

/// An 8 pt field whose outline stays visible without relying on the decorative separator.
struct KotobaFieldStyle: ViewModifier {
    var focused = false
    var invalid = false
    var minHeight: CGFloat = 48
    var horizontalPadding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .foregroundStyle(KotobaTheme.textPrimary)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: minHeight)
            .background(KotobaTheme.canvas, in: RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: KotobaTheme.fieldRadius, style: .continuous)
                    .strokeBorder(invalid ? KotobaTheme.dangerText : focused ? KotobaTheme.link : KotobaTheme.controlBorder,
                                  lineWidth: invalid || focused ? 2 : 1)
            )
    }
}

extension View {
    func kotobaField(focused: Bool = false, invalid: Bool = false, minHeight: CGFloat = 48, horizontalPadding: CGFloat = 14) -> some View {
        modifier(KotobaFieldStyle(focused: focused, invalid: invalid, minHeight: minHeight, horizontalPadding: horizontalPadding))
    }
}

/// What one edit of a multi-line field did with line breaks. A vertical `TextField` inserts a line
/// break on Return instead of running `.onSubmit`, so the edit itself has to tell Return apart from
/// pasted or dictated text that contains line breaks.
enum KotobaLineBreakEdit: Equatable {
    /// Return was pressed; the text has that line break removed.
    case returnKey(String)
    /// Line breaks arrived with other text, such as a paste; the text has them turned into spaces.
    case pasted(String)

    /// Nil when the edit inserted no line break.
    init?(from oldText: String, to newText: String) {
        guard newText.contains(where: \.isNewline) else { return nil }
        let old = Array(oldText)
        let new = Array(newText)
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        let inserted = new[prefix..<(new.count - suffix)]
        let lineBreakCount = inserted.filter(\.isNewline).count
        guard lineBreakCount > 0 else { return nil }

        let before = String(new[..<prefix])
        let after = String(new[(new.count - suffix)...])
        // Return inserts one line break at the cursor. When the same keypress accepts an
        // autocorrection or text replacement, the word before the cursor is replaced as well.
        let replacedText = prefix < old.count - suffix
        if lineBreakCount == 1, inserted.last?.isNewline == true, inserted.count == 1 || replacedText {
            // A lone line break that replaced selected text leaves the text as it was.
            self = .returnKey(inserted.count == 1 ? oldText : before + String(inserted.dropLast()) + after)
        } else {
            let joined = String(inserted).replacingOccurrences(
                of: #"\h*(?:\R\h*)+"#,
                with: " ",
                options: .regularExpression
            )
            self = .pasted(before + joined + after)
        }
    }
}

extension View {
    /// Gives a multi-line field a working Return key: Return runs `onReturn` without leaving a line
    /// break, and pasted line breaks become spaces without running it.
    @ViewBuilder
    func kotobaReturnKey(text: Binding<String>, onReturn: @escaping () -> Void) -> some View {
        let handle = { (oldText: String, newText: String) in
            switch KotobaLineBreakEdit(from: oldText, to: newText) {
            case .returnKey(let cleaned)?:
                text.wrappedValue = cleaned
                onReturn()
            case .pasted(let cleaned)?:
                text.wrappedValue = cleaned
            case nil:
                break
            }
        }
        if #available(iOS 17.0, *) {
            onChange(of: text.wrappedValue) { oldText, newText in handle(oldText, newText) }
        } else {
            // The closure captures the value from the previous update, which is the old text.
            onChange(of: text.wrappedValue) { [oldText = text.wrappedValue] newText in handle(oldText, newText) }
        }
    }
}

/// Placeholder text in the readable `textQuiet` role. iOS's default placeholder is too faint
/// for this palette, so pass it as a field's `prompt:`; the field title stays its accessible name.
func kotobaPrompt(_ text: String) -> Text {
    Text(text).foregroundColor(KotobaTheme.textQuiet)
}

/// A visible label above a field; placeholder text never serves as the only label.
struct KotobaFieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .kotobaFont(.control)
            .foregroundStyle(KotobaTheme.textPrimary)
    }
}

// MARK: - Japanese reading

/// Japanese with furigana above each word. Ruby space is reserved from the actual scaled
/// reading font rather than drawn over the neighboring line, and only on lines that have
/// a reading.
struct FuriganaSentenceText: View {
    let text: String
    let tokens: [ExampleSentence.FuriganaToken]?
    var baseStyle: KotobaTextStyle = .body.weight(.medium)
    var rubyStyle: KotobaTextStyle = .ruby
    var baseColor: Color = KotobaTheme.textPrimary
    var readingColor: Color = KotobaTheme.textSecondary
    var alignment: FuriganaSentenceAlignment = .leading
    @AppStorage("showFurigana") private var showFurigana = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight

    init(
        text: String,
        tokens: [ExampleSentence.FuriganaToken]? = nil,
        baseStyle: KotobaTextStyle = .body.weight(.medium),
        rubyStyle: KotobaTextStyle = .ruby,
        baseColor: Color = KotobaTheme.textPrimary,
        readingColor: Color = KotobaTheme.textSecondary,
        alignment: FuriganaSentenceAlignment = .leading
    ) {
        self.text = text
        self.tokens = tokens
        self.baseStyle = baseStyle
        self.rubyStyle = rubyStyle
        self.baseColor = baseColor
        self.readingColor = readingColor
        self.alignment = alignment
    }

    private var resolvedTokens: [ExampleSentence.FuriganaToken] {
        tokens ?? SentenceFuriganaTokenizer.tokens(
            in: text,
            compoundReadingProvider: DictionaryDatabase.shared.furiganaReading
        )
    }

    private var rubyFont: UIFont {
        KotobaFonts.uiFont(
            rubyStyle,
            sizeCategory: KotobaFonts.contentSizeCategory(for: dynamicTypeSize),
            boldText: legibilityWeight == .bold
        )
    }

    private var baseFont: UIFont {
        KotobaFonts.uiFont(
            baseStyle,
            sizeCategory: KotobaFonts.contentSizeCategory(for: dynamicTypeSize),
            boldText: legibilityWeight == .bold
        )
    }

    var body: some View {
        let resolvedTokens = showFurigana
            ? Self.breakableTokens(Self.compoundRubyTokens(resolvedTokens))
            : []

        if resolvedTokens.isEmpty {
            Text(text)
                .kotobaFont(baseStyle)
                .foregroundStyle(baseColor)
                .multilineTextAlignment(alignment.textAlignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
                .textSelection(.enabled)
        } else {
            let tokenGroups = Self.nonBreakingIndexGroups(from: resolvedTokens)
            let overhangs = Self.rubyOverhangs(
                for: resolvedTokens,
                sharedLimit: baseFont.pointSize / 2,
                exclusiveLimit: min(rubyFont.pointSize, baseFont.pointSize)
            )
            let rubyHeight = ceil(rubyFont.lineHeight)

            // Only a line that has readings gets their height, so a line of plain kana
            // doesn't sit under an empty gap. Bottom alignment keeps one baseline per line.
            FlowLayout(spacing: 0, lineSpacing: 4, horizontalAlignment: alignment.flowAlignment, alignsRowBottoms: true) {
                ForEach(Array(tokenGroups.enumerated()), id: \.offset) { _, group in
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(group, id: \.self) { index in
                            tokenView(
                                resolvedTokens[index],
                                overhang: overhangs[index],
                                startsSentence: index == 0,
                                rubyHeight: rubyHeight
                            )
                        }
                    }
                    .fixedSize(horizontal: true, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
            // VoiceOver reads the sentence as text rather than one element per word or character.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        }
    }

    /// Joins neighboring kanji words that each carry a reading, such as 美術 and 館, so the
    /// compound shares one reading instead of being split by the space each reading needs.
    /// A kanji followed by its kana ending (近い, 教える) stays separate, so any space a long
    /// reading still needs falls between words rather than inside 近い.
    static func compoundRubyTokens(_ tokens: [ExampleSentence.FuriganaToken]) -> [ExampleSentence.FuriganaToken] {
        var result: [ExampleSentence.FuriganaToken] = []
        for (index, token) in tokens.enumerated() {
            let next = tokens.indices.contains(index + 1) ? tokens[index + 1] : nil
            if let reading = token.reading, !reading.isEmpty, isKanjiOnly(token.surface),
               let previous = result.last, let previousReading = previous.reading, !previousReading.isEmpty,
               isKanjiOnly(previous.surface), !startsWithKanaEnding(next) {
                result[result.count - 1] = ExampleSentence.FuriganaToken(
                    surface: previous.surface + token.surface,
                    reading: previousReading + reading
                )
            } else {
                result.append(token)
            }
        }
        return result
    }

    /// How far each reading may hang past its word on each side. A reading may cover the
    /// empty reading space above a neighboring kana or punctuation mark, as printed Japanese
    /// does: up to `exclusiveLimit` (about one reading character), or `sharedLimit` (half the
    /// kana) when the reading on the kana's other side may reach over it too. It never covers
    /// a kanji or another reading.
    static func rubyOverhangs(
        for tokens: [ExampleSentence.FuriganaToken],
        sharedLimit: CGFloat,
        exclusiveLimit: CGFloat
    ) -> [(leading: CGFloat, trailing: CGFloat)] {
        func isBareKana(_ index: Int) -> Bool {
            guard tokens.indices.contains(index) else { return false }
            let token = tokens[index]
            return token.reading == nil && token.surface.count == 1 &&
                token.surface.unicodeScalars.allSatisfy(isKanaOrJapanesePunctuation)
        }
        func hasReading(_ index: Int) -> Bool {
            tokens.indices.contains(index) && tokens[index].reading != nil
        }
        func allowance(onto neighbor: Int, beyond: Int) -> CGFloat {
            guard isBareKana(neighbor) else { return 0 }
            return hasReading(beyond) ? sharedLimit : exclusiveLimit
        }
        return tokens.indices.map { index in
            guard hasReading(index) else { return (0, 0) }
            return (allowance(onto: index - 1, beyond: index - 2), allowance(onto: index + 1, beyond: index + 2))
        }
    }

    /// Hiragana right after a kanji is usually its ending (い in 近い) unless it is a common
    /// particle (の, で, は…), which starts a new word.
    private static func startsWithKanaEnding(_ token: ExampleSentence.FuriganaToken?) -> Bool {
        guard let token, token.reading == nil, let first = token.surface.first,
              let scalar = first.unicodeScalars.first, (0x3041...0x3096).contains(scalar.value) else { return false }
        return !"のはがをにでともへやかね".contains(first)
    }

    private static func isKanjiOnly(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 0x3005, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: return true
            default: return false
            }
        }
    }

    private static func isKanaOrJapanesePunctuation(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000...0x3004, 0x3006...0x303F, 0x3040...0x30FF, 0xFF01...0xFF9F: return true
        default: return false
        }
    }

    /// The same grouping as `nonBreakingTokenGroups`, as indices into `tokens`.
    private static func nonBreakingIndexGroups(from tokens: [ExampleSentence.FuriganaToken]) -> [[Int]] {
        var groups: [[Int]] = []
        for index in tokens.indices {
            if shouldAttachToPreviousToken(tokens[index]), !groups.isEmpty {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }
        return groups
    }

    /// Japanese may wrap between any two characters, so a run of kana without a reading is
    /// split per character. Words with a reading and Latin text stay whole.
    static func breakableTokens(_ tokens: [ExampleSentence.FuriganaToken]) -> [ExampleSentence.FuriganaToken] {
        tokens.flatMap { token -> [ExampleSentence.FuriganaToken] in
            guard token.reading == nil, token.surface.count > 1,
                  token.surface.unicodeScalars.allSatisfy(isJapaneseScalar) else { return [token] }
            return token.surface.map { ExampleSentence.FuriganaToken(surface: String($0), reading: nil) }
        }
    }

    private static func isJapaneseScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF01...0xFF9F: return true
        default: return false
        }
    }

    static func nonBreakingTokenGroups(
        from tokens: [ExampleSentence.FuriganaToken]
    ) -> [[ExampleSentence.FuriganaToken]] {
        var groups: [[ExampleSentence.FuriganaToken]] = []

        for token in tokens {
            if shouldAttachToPreviousToken(token), !groups.isEmpty {
                groups[groups.count - 1].append(token)
            } else {
                groups.append([token])
            }
        }

        return groups
    }

    private static func shouldAttachToPreviousToken(_ token: ExampleSentence.FuriganaToken) -> Bool {
        !token.surface.isEmpty &&
            token.reading == nil &&
            token.surface.unicodeScalars.allSatisfy { trailingPunctuation.contains($0) }
    }

    private static let trailingPunctuation = CharacterSet(charactersIn: "。、，．！？!?：；…）」』】〕〉》）］｝,.")

    @ViewBuilder
    private func tokenView(
        _ token: ExampleSentence.FuriganaToken,
        overhang: (leading: CGFloat, trailing: CGFloat),
        startsSentence: Bool,
        rubyHeight: CGFloat
    ) -> some View {
        let surface = Text(token.surface)
            .kotobaFont(baseStyle)
            .foregroundStyle(baseColor)
            .fixedSize(horizontal: true, vertical: true)

        Group {
            if let reading = token.reading {
                RubyTokenLayout(
                    rubyHeight: rubyHeight,
                    leadingOverhang: overhang.leading,
                    trailingOverhang: overhang.trailing,
                    alignsToLeadingEdge: startsSentence
                ) {
                    Text(reading)
                        .kotobaFont(rubyStyle)
                        .foregroundStyle(readingColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: true)
                    surface
                }
            } else {
                surface
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            token.reading.map { "\(token.surface), \($0)" } ?? token.surface
        )
    }
}

/// A word with its reading above. When the reading is wider than the word, it hangs past the
/// word by up to the given overhangs before the word takes extra width, so a reading covers
/// the empty space above neighboring kana instead of pushing the words apart. The first word
/// of a sentence starts at the leading edge, as at the start of a printed line, so the
/// sentence keeps the page's left rail. Subviews: the reading, then the word.
private struct RubyTokenLayout: Layout {
    let rubyHeight: CGFloat
    let leadingOverhang: CGFloat
    let trailingOverhang: CGFloat
    var alignsToLeadingEdge = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (reading, word) = sizes(of: subviews)
        return CGSize(width: width(reading: reading.width, word: word.width), height: rubyHeight + word.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (reading, word) = sizes(of: subviews)
        let width = width(reading: reading.width, word: word.width)
        let wordX = alignsToLeadingEdge ? bounds.minX : bounds.minX + (width - word.width) / 2
        subviews[1].place(
            at: CGPoint(x: wordX, y: bounds.minY + rubyHeight),
            anchor: .topLeading,
            proposal: .unspecified
        )
        // Centered over the word, then kept inside the space it may cover.
        let centered = wordX + (word.width - reading.width) / 2
        let readingX = min(max(centered, bounds.minX - leadingOverhang), bounds.minX + width + trailingOverhang - reading.width)
        subviews[0].place(at: CGPoint(x: readingX, y: bounds.minY + rubyHeight), anchor: .bottomLeading, proposal: .unspecified)
    }

    private func sizes(of subviews: Subviews) -> (reading: CGSize, word: CGSize) {
        (subviews[0].sizeThatFits(.unspecified), subviews[1].sizeThatFits(.unspecified))
    }

    private func width(reading: CGFloat, word: CGFloat) -> CGFloat {
        word + max(0, reading - word - leadingOverhang - trailingOverhang)
    }
}

enum FuriganaSentenceAlignment {
    case leading
    case center

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }

    var flowAlignment: FlowHorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }
}
