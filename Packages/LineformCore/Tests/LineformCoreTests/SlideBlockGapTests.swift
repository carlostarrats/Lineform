import XCTest
@testable import LineformCore

/// A slide's empty separator lines are capped (about one line of air under a heading, as in the
/// mockup); text paragraphs keep Read's spacing.
@MainActor
final class SlideBlockGapTests: XCTestCase {
    func testSeparatorLinesAreCappedAndTextIsNot() {
        let text = "# Slides test\n\nA short deck to check presenting.\n\n---\n\n## Second slide\n\n- One point\n"
        let slide = MarkdownSlides.split(text)[0]
        let width: CGFloat = 874
        let rendered = SlideRendering.render(
            slide, in: text, profile: .original, areaWidth: width, columnWidth: 700,
            providers: SlideRenderProviders(appVersion: "test"), documentDirectory: nil,
            displayMetrics: .init(scale: 2, visibleViewportHeight: 400))
        let body = CGFloat(SlideRendering.slideProfile(.original, width: width).fontSize)
        let string = rendered.string as NSString
        var separators = 0
        var texts = 0
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byParagraphs) { sub, range, enclosing, _ in
            let style = rendered.attribute(.paragraphStyle, at: enclosing.location, effectiveRange: nil) as? NSParagraphStyle
            if range.length == 0 {
                separators += 1
                XCTAssertLessThanOrEqual(style?.maximumLineHeight ?? .greatestFiniteMagnitude, body * SlideRendering.blockGapFraction + 0.01)
                XCTAssertGreaterThan(style?.maximumLineHeight ?? 0, 0)
            } else {
                texts += 1
                XCTAssertEqual(style?.maximumLineHeight ?? 0, 0, "text keeps Read's line height: \(sub ?? "")")
            }
        }
        XCTAssertGreaterThan(separators, 0)
        XCTAssertEqual(texts, 2)
    }
}
