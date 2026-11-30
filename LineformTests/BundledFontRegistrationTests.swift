import AppKit
import XCTest
@testable import LineformCore

/// `FontOption` lives in LineformCore, but the bundled reader fonts ship in the APP bundle and
/// are registered process-wide at launch. These tests run in the app host, where
/// `BundledFontRegistrar.registerFonts()` finds the app's `Fonts` folder, so they prove the
/// package type still sees fonts the app registers.
final class BundledFontRegistrationTests: XCTestCase {
    func testVisibleFontOptionsResolveWithoutSilentSystemFallback() {
        BundledFontRegistrar.registerFonts()
        let visibleOptions = FontOption.availableGroupedOptions.flatMap(\.options)

        XCTAssertFalse(visibleOptions.isEmpty)
        XCTAssertTrue(visibleOptions.contains { $0.id == .sfPro })
        XCTAssertTrue(visibleOptions.contains { $0.id == .newYork })
        XCTAssertTrue(visibleOptions.contains { $0.id == .jetBrainsMono })

        for option in visibleOptions {
            XCTAssertNotNil(option.availableFont(size: 17), "\(option.name) should only be visible when AppKit can resolve it")
        }
    }

    func testBundledReaderFontsResolveAfterRegistration() throws {
        BundledFontRegistrar.registerFonts()

        XCTAssertNotNil(try XCTUnwrap(FontOption.option(for: .atkinsonHyperlegible)).availableFont(size: 17))
        XCTAssertNotNil(try XCTUnwrap(FontOption.option(for: .openDyslexic)).availableFont(size: 17))
    }

    /// Review focus 4: a reader who chose Atkinson Hyperlegible before the upgrade must still get
    /// it, now that `FontOption` resolves fonts from inside the package.
    func testBundledFontsResolveAfterRegistration() {
        BundledFontRegistrar.registerFonts()

        XCTAssertEqual(FontOption.option(for: .atkinsonHyperlegible)?.isAvailable, true)
    }

    /// The persisted `.atkinsonHyperlegible` id draws with the Next family after the swap.
    func testAtkinsonIDResolvesToTheNextFamily() throws {
        BundledFontRegistrar.registerFonts()
        let font = try XCTUnwrap(FontOption.option(for: .atkinsonHyperlegible)?.availableFont(size: 17))

        XCTAssertEqual(font.familyName, "Atkinson Hyperlegible Next")
    }

    /// Bold and italic stay true faces with the variable files, at every size: bold reports bold
    /// and stays heavier (wider) than the regular beside it, italic reports italic, and a bold or
    /// italic inside a large heading still converts (a varied face no longer converts through
    /// `NSFontManager`, which is why Next is rebuilt from its traits).
    func testNextBoldAndItalicAreTrueFacesAtEverySize() throws {
        BundledFontRegistrar.registerFonts()
        let option = try XCTUnwrap(FontOption.option(for: .atkinsonHyperlegible))
        let sample = "Hamburgefonstiv"
        func width(_ font: NSFont) -> CGFloat { NSAttributedString(string: sample, attributes: [.font: font]).size().width }

        for size in stride(from: CGFloat(12), through: 72, by: 6) {
            let regular = try XCTUnwrap(option.availableFont(size: size))
            let bold = lineformFont(regular, adding: .bold)
            let italic = lineformFont(regular, adding: .italic)
            let boldItalic = lineformFont(bold, adding: .italic)
            let manager = NSFontManager.shared

            XCTAssertTrue(manager.traits(of: bold).contains(.boldFontMask), "bold at \(size)")
            XCTAssertTrue(manager.traits(of: italic).contains(.italicFontMask), "italic at \(size)")
            XCTAssertTrue(manager.traits(of: boldItalic).contains([.boldFontMask, .italicFontMask]), "bold italic at \(size)")
            XCTAssertGreaterThan(width(bold), width(regular), "bold heavier than regular at \(size)")
            XCTAssertEqual(bold.familyName, "Atkinson Hyperlegible Next")
            XCTAssertEqual(lineformFont(bold, resizedTo: size + 10).familyName, "Atkinson Hyperlegible Next")
        }
    }
}
