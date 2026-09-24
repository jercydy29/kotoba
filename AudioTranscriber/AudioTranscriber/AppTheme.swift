import SwiftUI
import UIKit

enum AppTypography {
    enum Weight {
        case regular
        case medium
        case semibold
        case bold
        case extraBold
    }

    static func ui(size: CGFloat, weight: Weight = .regular) -> Font {
        .custom(uiPostScriptName(for: weight), size: size)
    }

    static func ui(size: CGFloat, relativeTo textStyle: Font.TextStyle, weight: Weight = .regular) -> Font {
        .custom(uiPostScriptName(for: weight), size: size, relativeTo: textStyle)
    }

    static func brand(size: CGFloat, weight: Weight = .regular) -> Font {
        .custom(brandPostScriptName(for: weight), size: size)
    }

    static func brand(size: CGFloat, relativeTo textStyle: Font.TextStyle, weight: Weight = .regular) -> Font {
        .custom(brandPostScriptName(for: weight), size: size, relativeTo: textStyle)
    }

    static func content(for text: String, size: CGFloat, weight: Weight = .regular) -> Font {
        guard JapaneseFont.containsJapanese(in: text) else {
            return ui(size: size, weight: weight)
        }

        return japaneseFont(size: size, weight: weight)
    }

    static func content(
        for text: String,
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle,
        weight: Weight = .regular
    ) -> Font {
        guard JapaneseFont.containsJapanese(in: text) else {
            return ui(size: size, relativeTo: textStyle, weight: weight)
        }

        return japaneseFont(size: size, relativeTo: textStyle, weight: weight)
    }

    private static func uiPostScriptName(for weight: Weight) -> String {
        switch weight {
        case .regular: "Inter-Regular"
        case .medium: "Inter-Medium"
        case .semibold: "Inter-SemiBold"
        case .bold, .extraBold: "Inter-SemiBold" // English UI stays within the approved 400–600 range.
        }
    }

    private static func brandPostScriptName(for weight: Weight) -> String {
        switch weight {
        case .regular, .medium: "Manrope-Medium" // Manrope brand regular starts at weight 500.
        case .semibold: "Manrope-SemiBold"
        case .bold: "Manrope-Bold"
        case .extraBold: "Manrope-ExtraBold"
        }
    }

    private static func japaneseFont(size: CGFloat, weight: Weight) -> Font {
        JapaneseFont.font(size: size, weight: japaneseFontWeight(for: weight))
    }

    private static func japaneseFont(
        size: CGFloat,
        relativeTo textStyle: Font.TextStyle,
        weight: Weight
    ) -> Font {
        JapaneseFont.font(size: size, relativeTo: textStyle, weight: japaneseFontWeight(for: weight))
    }

    private static func japaneseFontWeight(for weight: Weight) -> JapaneseFont.Weight {
        switch weight {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .extraBold: .extraBold
        }
    }
}

enum JapaneseFont {
    enum Weight {
        case thin
        case extraLight
        case light
        case regular
        case medium
        case semibold
        case bold
        case extraBold
        case black
    }

    static func font(size: CGFloat, weight: Weight = .regular) -> Font {
        .custom(postScriptName(for: weight), size: size)
    }

    static func font(size: CGFloat, relativeTo textStyle: Font.TextStyle, weight: Weight = .regular) -> Font {
        .custom(postScriptName(for: weight), size: size, relativeTo: textStyle)
    }

    static func font(for text: String, size: CGFloat, weight: Weight, fallback: Font) -> Font {
        containsJapanese(in: text) ? font(size: size, weight: weight) : fallback
    }

    static func containsJapanese(in text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x3000...0x303F).contains(value)
                || (0x3040...0x30FF).contains(value)
                || (0x31F0...0x31FF).contains(value)
                || (0x3400...0x4DBF).contains(value)
                || (0x4E00...0x9FFF).contains(value)
                || (0xF900...0xFAFF).contains(value)
                || (0x20000...0x323AF).contains(value)
                || (0xFF66...0xFF9D).contains(value)
        }
    }

    private static func postScriptName(for weight: Weight) -> String {
        switch weight {
        case .thin: "NotoSansJP-Thin"
        case .extraLight: "NotoSansJP-Thin_ExtraLight"
        case .light: "NotoSansJP-Thin_Light"
        case .regular: "NotoSansJP-Thin_Regular"
        case .medium: "NotoSansJP-Thin_Medium"
        case .semibold: "NotoSansJP-Thin_SemiBold"
        case .bold: "NotoSansJP-Thin_Bold"
        case .extraBold: "NotoSansJP-Thin_ExtraBold"
        case .black: "NotoSansJP-Thin_Black"
        }
    }
}

enum AppTheme {
    // Kotoba palette: ink, indigo, and quiet blue surfaces.
    static let primary = Color(hex: 0x1C2942)
    static let secondary = Color(hex: 0x2F67B4)
    static let highlight = Color(hex: 0xD9E9FA)
    static let success = Color(hex: 0x2C8B70)
    static let gradeMissTint = Color(hex: 0xCC6B5A)

    private static let lightCanvasTop = Color(hex: 0xFCFBF8)
    private static let lightCanvasBottom = Color(hex: 0xF8FAFC)
    private static let darkCanvasTop = Color(hex: 0x0C1422)
    private static let darkCanvasBottom = Color(hex: 0x142238)

    static func backgroundGradient(for colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [darkCanvasTop, darkCanvasBottom]
                : [lightCanvasTop, lightCanvasBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func screenBackground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? darkCanvasTop : lightCanvasTop
    }

    static func cardFill(for colorScheme: ColorScheme) -> AnyShapeStyle {
        if colorScheme == .dark {
            return AnyShapeStyle(Color(hex: 0x17243A))
        }

        return AnyShapeStyle(Color.white.opacity(0.96))
    }

    static func controlFill(for colorScheme: ColorScheme) -> AnyShapeStyle {
        if colorScheme == .dark {
            return AnyShapeStyle(Color.white.opacity(0.07))
        }

        return AnyShapeStyle(Color(hex: 0xF5F8FC))
    }

    static func chipFill(for colorScheme: ColorScheme) -> AnyShapeStyle {
        if colorScheme == .dark {
            return cardFill(for: colorScheme)
        }

        return AnyShapeStyle(Color(hex: 0xF2F7FD))
    }

    static func iconSurfaceFill(for colorScheme: ColorScheme) -> AnyShapeStyle {
        if colorScheme == .dark {
            return AnyShapeStyle(Color(hex: 0x1A2A43))
        }

        return AnyShapeStyle(Color.white)
    }

    static func selectedFill(for colorScheme: ColorScheme) -> AnyShapeStyle {
        AnyShapeStyle(
            LinearGradient(
                colors: colorScheme == .dark
                    ? [secondary, primary]
                    : [primary, secondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    static func surfaceBorder(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.20)
            : Color(hex: 0xDCE5F0)
    }

    static func chromeStroke(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.24)
            : Color(hex: 0xD8E2F0)
    }

    static func glassTint(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.12)
            : Color(hex: 0xEAF3FE).opacity(0.20)
    }

    static func iconGlassTint(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.14)
            : Color.white.opacity(0.86)
    }

    static func surfaceShadow(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.black.opacity(0.30)
            : primary.opacity(0.06)
    }

    static func subtleAccentFill(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.15)
            : Color(hex: 0xEAF3FE)
    }

    static func primaryIconColor(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.92)
            : primary.opacity(0.88)
    }

    static func secondaryIconColor(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.70)
            : primary.opacity(0.62)
    }

    static func vocabularyMeaningColor(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? highlight.opacity(0.92)
            : primary.opacity(0.78)
    }

    static func tertiaryIconColor(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color.white.opacity(0.44)
            : primary.opacity(0.40)
    }

    static func heroFill(for colorScheme: ColorScheme) -> LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [secondary, Color(hex: 0x4C83CC)]
                : [Color(hex: 0x245CAA), secondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func colorScheme(for theme: String) -> ColorScheme? {
        switch theme {
        case "light":
            return .light
        case "dark":
            return .dark
        default:
            return nil
        }
    }

    static func applyInterfaceStyle(for theme: String) {
        let style: UIUserInterfaceStyle
        switch theme {
        case "light": style = .light
        case "dark": style = .dark
        default: style = .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}

struct AppThemeBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            AppTheme.backgroundGradient(for: colorScheme)

            Circle()
                .fill(AppTheme.highlight.opacity(colorScheme == .dark ? 0.06 : 0.07))
                .frame(width: 230, height: 230)
                .blur(radius: 48)
                .offset(x: 190, y: -250)

            Circle()
                .fill(AppTheme.secondary.opacity(colorScheme == .dark ? 0.05 : 0.035))
                .frame(width: 280, height: 280)
                .blur(radius: 56)
                .offset(x: -190, y: 340)
        }
        .ignoresSafeArea()
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    static let brandPrimary = AppTheme.primary
    static let brandSecondary = AppTheme.secondary
    static let brandHighlight = AppTheme.highlight

    static let vermillion = AppTheme.primary
    static let deepVermillion = Color(hex: 0x274864)
    static let jade = AppTheme.secondary
    static let sakura = AppTheme.highlight
    static let amber = Color(hex: 0xD7ECFB)
}

extension View {
    func minimumTapTarget(_ size: CGFloat = 44) -> some View {
        self
            .frame(minWidth: size, minHeight: size)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    func textInputSurface(colorScheme: ColorScheme, cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if #available(iOS 26, *) {
            self.glassEffect(
                .regular
                    .tint(AppTheme.glassTint(for: colorScheme))
                    .interactive(),
                in: shape
            )
        } else {
            self.background(AppTheme.cardFill(for: colorScheme), in: shape)
        }
    }

    @ViewBuilder
    func iconSurface<S: InsettableShape>(
        colorScheme: ColorScheme,
        shape: S,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        let resolvedTint = tint ?? AppTheme.iconGlassTint(for: colorScheme)

        if #available(iOS 26, *) {
            if interactive {
                self.glassEffect(.regular.tint(resolvedTint).interactive(), in: shape)
            } else {
                self.glassEffect(.regular.tint(resolvedTint), in: shape)
            }
        } else {
            self.background(AppTheme.iconSurfaceFill(for: colorScheme), in: shape)
        }
    }
}

struct FuriganaSentenceText: View {
    let text: String
    let tokens: [ExampleSentence.FuriganaToken]?
    var baseFont: Font = JapaneseFont.font(size: 18, weight: .medium)
    var readingFont: Font = JapaneseFont.font(size: 10, weight: .semibold)
    var baseColor: Color = .primary
    var readingColor: Color
    var alignment: FuriganaSentenceAlignment = .leading
    @AppStorage("showFurigana") private var showFurigana = true
    @ScaledMetric(relativeTo: .caption2) private var rubySlotHeight: CGFloat = 14

    init(
        text: String,
        tokens: [ExampleSentence.FuriganaToken]? = nil,
        baseFont: Font = JapaneseFont.font(size: 18, weight: .medium),
        readingFont: Font = JapaneseFont.font(size: 10, weight: .semibold),
        baseColor: Color = .primary,
        readingColor: Color,
        alignment: FuriganaSentenceAlignment = .leading
    ) {
        self.text = text
        self.tokens = tokens
        self.baseFont = baseFont
        self.readingFont = readingFont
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

    var body: some View {
        let resolvedTokens = resolvedTokens

        if !showFurigana || resolvedTokens.isEmpty {
            Text(text)
                .font(baseFont)
                .foregroundColor(baseColor)
                .multilineTextAlignment(alignment.textAlignment)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
        } else {
            let tokenGroups = Self.nonBreakingTokenGroups(from: resolvedTokens)

            FlowLayout(spacing: 0, horizontalAlignment: alignment.flowAlignment) {
                ForEach(Array(tokenGroups.enumerated()), id: \.offset) { _, group in
                    tokenGroupView(group)
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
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

    private func tokenGroupView(_ tokens: [ExampleSentence.FuriganaToken]) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                tokenView(token)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func tokenView(_ token: ExampleSentence.FuriganaToken) -> some View {
        VStack(spacing: 0) {
            rubySlot(for: token.reading)

            Text(token.surface)
                .font(baseFont)
                .foregroundColor(baseColor)
                .fixedSize(horizontal: true, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            token.reading.map { "\(token.surface), \($0)" } ?? token.surface
        )
    }

    @ViewBuilder
    private func rubySlot(for reading: String?) -> some View {
        if let reading {
            ZStack {
                Text(reading)
                    .font(readingFont)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
                    .opacity(0)

                Text(reading)
                    .font(readingFont)
                    .foregroundColor(readingColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .frame(height: rubySlotHeight, alignment: .top)
        } else {
            Color.clear
                .frame(height: rubySlotHeight)
        }
    }
}

enum FuriganaSentenceAlignment {
    case leading
    case center

    var frameAlignment: Alignment {
        switch self {
        case .leading:
            return .leading
        case .center:
            return .center
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading:
            return .leading
        case .center:
            return .center
        }
    }

    var flowAlignment: FlowHorizontalAlignment {
        switch self {
        case .leading:
            return .leading
        case .center:
            return .center
        }
    }
}
