import CoreText
import XCTest
@testable import LineformCore

/// A single-# title in Atkinson Hyperlegible Next is a lighter bold than its other headings
/// (owner, 2026-11-28: too heavy); other fonts keep their bold.
@MainActor
final class TitleWeightTests: XCTestCase {
    private func headingFonts(_ fontID: FontID) -> (title: PlatformFont, section: PlatformFont)? {
        var profile = ReadingProfile.original
        profile.fontID = fontID
        let text = MarkdownPreviewRenderer().render(
            "# Title\n\n## Section\n", profile: profile, columnWidth: 600,
            mermaidProvider: DisabledMermaidImageProvider(), mathProvider: DisabledMathImageProvider(),
            diagramLog: NullDiagramFailureLog(), appVersion: "0"
        )
        let string = text.string as NSString
        let title = string.range(of: "Title"), section = string.range(of: "Section")
        guard title.location != NSNotFound, section.location != NSNotFound,
              let a = text.attribute(.font, at: title.location, effectiveRange: nil) as? PlatformFont,
              let b = text.attribute(.font, at: section.location, effectiveRange: nil) as? PlatformFont else { return nil }
        return (a, b)
    }

    private func weight(_ font: PlatformFont) -> Double? {
        let descriptor = CTFontCopyFontDescriptor(font as CTFont)
        guard let variation = CTFontDescriptorCopyAttribute(descriptor, kCTFontVariationAttribute) as? NSDictionary
        else { return nil }
        return (variation[NSNumber(value: 0x7767_6874)] as? NSNumber)?.doubleValue
    }

    func testAtkinsonTitleIsALighterBold() throws {
        BundledFontRegistrar.registerFonts(bundle: .module)
        guard AtkinsonNextFace.font(size: 17) != nil else { throw XCTSkip("Atkinson Next not registered") }
        // A resize keeps bold (macOS reported no bold trait for a varied weight).
        let bold = try XCTUnwrap(AtkinsonNextFace.font(size: 20, bold: true))
        XCTAssertEqual(weight(lineformFont(bold, resizedTo: 20)), weight(bold))
        let fonts = try XCTUnwrap(headingFonts(.atkinsonHyperlegible))
        let title = try XCTUnwrap(weight(fonts.title)), section = try XCTUnwrap(weight(fonts.section))
        XCTAssertLessThan(title, section, "the title is lighter than a section heading")
        XCTAssertLessThanOrEqual(title, Double(AtkinsonNextFace.titleWeight))
        XCTAssertTrue(AtkinsonNextFace.traits(of: fonts.title).bold, "still reads as bold")
    }
}
