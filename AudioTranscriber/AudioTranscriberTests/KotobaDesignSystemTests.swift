import CoreText
import SwiftUI
import UIKit
import XCTest
@testable import AudioTranscriber

final class KotobaDesignSystemTests: XCTestCase {
    // MARK: - Fonts

    func testAllFourInterFacesRegisterFromTheAppBundle() {
        for face in KotobaFontWeight.allCases {
            let font = UIFont(name: face.postScriptName, size: 17)
            XCTAssertNotNil(font, "\(face.postScriptName) did not register")
            XCTAssertEqual(font?.familyName, "Inter", "\(face.postScriptName) resolved to \(font?.familyName ?? "nil")")
        }
        XCTAssertTrue(KotobaFonts.interAvailable)
    }

    func testRolesResolveToTheExpectedInterFace() {
        let large = UIContentSizeCategory.large
        XCTAssertEqual(KotobaFonts.uiFont(.rootTitle, sizeCategory: large, boldText: false).fontName, "Inter-Bold")
        XCTAssertEqual(KotobaFonts.uiFont(.detailTitle, sizeCategory: large, boldText: false).fontName, "Inter-SemiBold")
        XCTAssertEqual(KotobaFonts.uiFont(.control, sizeCategory: large, boldText: false).fontName, "Inter-Medium")
        XCTAssertEqual(KotobaFonts.uiFont(.body, sizeCategory: large, boldText: false).fontName, "Inter-Regular")
        XCTAssertEqual(KotobaFonts.uiFont(.body, sizeCategory: large, boldText: false).pointSize, 17, accuracy: 0.01)
    }

    func testBoldTextRaisesEachFaceOneStep() {
        let large = UIContentSizeCategory.large
        XCTAssertEqual(KotobaFonts.uiFont(.body, sizeCategory: large, boldText: true).fontName, "Inter-Medium")
        XCTAssertEqual(KotobaFonts.uiFont(.control, sizeCategory: large, boldText: true).fontName, "Inter-SemiBold")
        XCTAssertEqual(KotobaFonts.uiFont(.sectionHeading, sizeCategory: large, boldText: true).fontName, "Inter-Bold")
        XCTAssertEqual(KotobaFonts.uiFont(.rootTitle, sizeCategory: large, boldText: true).fontName, "Inter-Bold")
    }

    func testDynamicTypeScalesEveryRole() {
        let roles: [KotobaTextStyle] = [.rootTitle, .detailTitle, .learning, .body, .sectionHeading, .control, .listPreview, .meta, .tag, .label, .ruby]
        for role in roles {
            let base = KotobaFonts.uiFont(role, sizeCategory: .large, boldText: false).pointSize
            let largest = KotobaFonts.uiFont(role, sizeCategory: .accessibilityExtraExtraExtraLarge, boldText: false).pointSize
            XCTAssertEqual(base, role.size, accuracy: 0.01)
            XCTAssertGreaterThan(largest, base * 1.5, "Role of size \(role.size) did not scale for accessibility sizes")
        }
    }

    func testInstalledHiraginoFacesUsedByTheJapaneseCascadeExist() {
        for face in KotobaFontWeight.allCases {
            XCTAssertNotNil(UIFont(name: face.japaneseFaceName, size: 17), "\(face.japaneseFaceName) is not installed")
        }
    }

    func testJapaneseTextFallsBackToHiraginoSansNotAChineseFace() {
        for role in [KotobaTextStyle.body, .learning, .ruby, .listTitle] {
            let font = KotobaFonts.uiFont(role, sizeCategory: .large, boldText: false) as CTFont
            for sample in ["日本語", "直す", "ひらがな", "カタカナ", "骨"] {
                let fallback = CTFontCreateForString(font, sample as CFString, CFRange(location: 0, length: (sample as NSString).length))
                let name = CTFontCopyPostScriptName(fallback) as String
                XCTAssertTrue(name.hasPrefix("HiraginoSans"), "\(sample) rendered with \(name)")
            }
            let latin = CTFontCreateForString(font, "Kotoba" as CFString, CFRange(location: 0, length: 6))
            XCTAssertTrue((CTFontCopyPostScriptName(latin) as String).hasPrefix("Inter"))
        }
    }

    func testOtherScriptsStillRenderThroughTheSystemCascade() {
        let font = KotobaFonts.uiFont(.body, sizeCategory: .large, boldText: false, script: .system) as CTFont
        for sample in ["한국어", "ภาษาไทย", "हिन्दी", "العربية", "Русский"] {
            let length = (sample as NSString).length
            let fallback = CTFontCreateForString(font, sample as CFString, CFRange(location: 0, length: length))
            var glyphs = [CGGlyph](repeating: 0, count: length)
            let characters = Array(sample.utf16)
            let mapped = CTFontGetGlyphsForCharacters(fallback, characters, &glyphs, length)
            XCTAssertTrue(mapped, "\(sample) has no glyphs in \(CTFontCopyPostScriptName(fallback))")
        }
    }

    // MARK: - Icons

    func testEveryLucideIconLoadsAsATemplateAndDrawsStrokes() {
        for icon in KotobaIcon.allCases {
            guard let image = UIImage(named: icon.assetName, in: Bundle.main, with: nil) else {
                XCTFail("Missing asset \(icon.assetName)")
                continue
            }
            XCTAssertEqual(image.renderingMode, .alwaysTemplate, "\(icon.assetName) is not a template image")

            let tinted = image.withTintColor(.black, renderingMode: .alwaysOriginal)
            XCTAssertGreaterThan(opaquePixelCount(drawing: tinted), 20, "\(icon.assetName) drew no visible strokes")
        }
    }

    func testIconAssetNamesAreUnique() {
        let names = KotobaIcon.allCases.map(\.assetName)
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testEveryMascotPoseLoadsAsFullColorArt() {
        for pose in KotobaMascotPose.allCases {
            guard let image = UIImage(named: pose.assetName, in: Bundle.main, with: nil) else {
                XCTFail("Missing mascot asset \(pose.assetName)")
                continue
            }
            XCTAssertNotEqual(image.renderingMode, .alwaysTemplate, "\(pose.assetName) must keep its colors")
            XCTAssertGreaterThan(opaquePixelCount(drawing: image), 200, "\(pose.assetName) drew nothing")
        }
    }

    func testOctopusQueriesMatchOnlyTheMascotsName() {
        for query in ["たこ", "タコ", "蛸", " Octopus ", "tako"] {
            XCTAssertTrue(DictionaryView.isOctopusQuery(query), query)
        }
        for query in ["たこやき", "いか", "octopuses", ""] {
            XCTAssertFalse(DictionaryView.isOctopusQuery(query), query)
        }
    }

    // MARK: - Motion

    func testReduceMotionRemovesLayoutMovement() {
        XCTAssertNil(KotobaMotion.expand(true))
        XCTAssertNil(KotobaMotion.move(true))
        XCTAssertNil(KotobaMotion.reveal(true))
        XCTAssertNotNil(KotobaMotion.expand(false))
        XCTAssertNotNil(KotobaMotion.move(false))
        XCTAssertNotNil(KotobaMotion.reveal(false))
    }

    // MARK: - Contrast

    func testTextRolesMeetContrastOnTheirActualBackgrounds() {
        let normalText: [(String, UIColor, UIColor)] = [
            ("textPrimary/canvas", KotobaTheme.UI.textPrimary, KotobaTheme.UI.canvas),
            ("textSecondary/canvas", KotobaTheme.UI.textSecondary, KotobaTheme.UI.canvas),
            ("textSecondary/surfaceSubtle", KotobaTheme.UI.textSecondary, KotobaTheme.UI.surfaceSubtle),
            ("textSecondary/surfaceSelected", KotobaTheme.UI.textSecondary, KotobaTheme.UI.surfaceSelected),
            ("placeholder textQuiet/canvas", KotobaTheme.UI.textQuiet, KotobaTheme.UI.canvas),
            ("placeholder textQuiet/surfaceSubtle", KotobaTheme.UI.textQuiet, KotobaTheme.UI.surfaceSubtle),
            ("link/canvas", KotobaTheme.UI.link, KotobaTheme.UI.canvas),
            ("onAction/actionFill", KotobaTheme.UI.onAction, KotobaTheme.UI.actionFill),
            ("dangerText/canvas", KotobaTheme.UI.dangerText, KotobaTheme.UI.canvas),
            ("dangerText/dangerSurface", KotobaTheme.UI.dangerText, KotobaTheme.UI.dangerSurface),
            ("textPrimary/dangerSurface", KotobaTheme.UI.textPrimary, KotobaTheme.UI.dangerSurface),
            ("warningText/warningSurface", KotobaTheme.UI.warningText, KotobaTheme.UI.warningSurface),
            ("successText/successSurface", KotobaTheme.UI.successText, KotobaTheme.UI.successSurface),
            ("successText/canvas", KotobaTheme.UI.successText, KotobaTheme.UI.canvas),
            ("textPrimary/highlight", KotobaTheme.UI.textPrimary, KotobaTheme.UI.highlight),
            ("onAction/dangerText recording control", KotobaTheme.UI.onAction, KotobaTheme.UI.dangerText),
        ]
        let graphical: [(String, UIColor, UIColor)] = [
            ("controlBorder/canvas", KotobaTheme.UI.controlBorder, KotobaTheme.UI.canvas),
            ("controlBorder/surfaceSubtle", KotobaTheme.UI.controlBorder, KotobaTheme.UI.surfaceSubtle),
            ("actionFill/canvas", KotobaTheme.UI.actionFill, KotobaTheme.UI.canvas),
        ]

        for traits in Self.traitVariants {
            for (name, foreground, background) in normalText {
                let ratio = contrast(foreground, background, traits)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name) is \(String(format: "%.2f", ratio)):1 in \(Self.describe(traits))")
            }
            for (name, foreground, background) in graphical {
                let ratio = contrast(foreground, background, traits)
                XCTAssertGreaterThanOrEqual(ratio, 3, "\(name) is \(String(format: "%.2f", ratio)):1 in \(Self.describe(traits))")
            }
        }
    }

    func testIncreaseContrastStrengthensSeparatorsIntoRealBoundaries() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(traitsFrom: [
                UITraitCollection(userInterfaceStyle: style),
                UITraitCollection(accessibilityContrast: .high)
            ])
            XCTAssertGreaterThanOrEqual(contrast(KotobaTheme.UI.separator, KotobaTheme.UI.canvas, traits), 3)
        }
    }

    // MARK: - Layout

    func testSourceScriptPreferenceKeepsChineseAndKoreanOutOfTheJapaneseCascade() {
        XCTAssertEqual(KotobaScript.forSourceLanguage(SupportedLanguage.chinese.rawValue), .system)
        XCTAssertEqual(KotobaScript.forSourceLanguage(SupportedLanguage.korean.rawValue), .system)
        XCTAssertEqual(KotobaScript.forSourceLanguage(SupportedLanguage.english.rawValue), .japanese)
    }

    // MARK: - Helpers

    private static let traitVariants: [UITraitCollection] = [UIUserInterfaceStyle.light, .dark].flatMap { style in
        [UIAccessibilityContrast.normal, .high].map { contrast in
            UITraitCollection(traitsFrom: [
                UITraitCollection(userInterfaceStyle: style),
                UITraitCollection(accessibilityContrast: contrast)
            ])
        }
    }

    private static func describe(_ traits: UITraitCollection) -> String {
        "\(traits.userInterfaceStyle == .dark ? "dark" : "light")\(traits.accessibilityContrast == .high ? " + Increase Contrast" : "")"
    }

    private func contrast(_ foreground: UIColor, _ background: UIColor, _ traits: UITraitCollection) -> CGFloat {
        let l1 = luminance(foreground.resolvedColor(with: traits))
        let l2 = luminance(background.resolvedColor(with: traits))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private func luminance(_ color: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ c: CGFloat) -> CGFloat {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// Draws the image into a known 8-bit RGBA bitmap and counts pixels with visible alpha.
    private func opaquePixelCount(drawing image: UIImage) -> Int {
        let width = 48, height = 48
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            UIGraphicsPushContext(context)
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            UIGraphicsPopContext()
            return true
        }
        guard drawn else { return 0 }
        return stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 32 }.count
    }
}

final class KotobaLineBreakEditTests: XCTestCase {
    func testEditWithoutLineBreakIsIgnored() {
        XCTAssertNil(KotobaLineBreakEdit(from: "student", to: "student "))
        XCTAssertNil(KotobaLineBreakEdit(from: "", to: "先生"))
    }

    func testReturnAtEndRemovesTheLineBreak() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "I am a student", to: "I am a student\n"), .returnKey("I am a student"))
    }

    func testReturnInsideTheTextRemovesOnlyThatLineBreak() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "aa", to: "a\na"), .returnKey("aa"))
        XCTAssertEqual(KotobaLineBreakEdit(from: "猫が好き", to: "猫が\n好き"), .returnKey("猫が好き"))
    }

    func testReturnOverSelectedTextKeepsTheSelection() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "I like cats", to: "I like \n"), .returnKey("I like cats"))
        XCTAssertEqual(KotobaLineBreakEdit(from: "犬が好きです。", to: "犬が\nです。"), .returnKey("犬が好きです。"))
    }

    func testReturnThatAcceptsAnAutocorrectionStillCountsAsReturn() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "I like teh", to: "I like the\n"), .returnKey("I like the"))
        XCTAssertEqual(KotobaLineBreakEdit(from: "omw", to: "On my way!\n"), .returnKey("On my way!"))
    }

    func testPastedLinesJoinWithSpaces() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "", to: "I am a student\n先生"), .pasted("I am a student 先生"))
        XCTAssertEqual(KotobaLineBreakEdit(from: "Note: ", to: "Note: one\r\ntwo\n\n three\n"), .pasted("Note: one two three "))
    }

    func testPasteWithATrailingLineBreakIsNotReturn() {
        XCTAssertEqual(KotobaLineBreakEdit(from: "", to: "student\n"), .pasted("student "))
    }

    func testExistingLineBreaksAreLeftAlone() {
        XCTAssertNil(KotobaLineBreakEdit(from: "line one\nline two", to: "line one\nline two!"))
        XCTAssertEqual(KotobaLineBreakEdit(from: "line one\nline two", to: "line one\nline two\n"), .returnKey("line one\nline two"))
    }
}
