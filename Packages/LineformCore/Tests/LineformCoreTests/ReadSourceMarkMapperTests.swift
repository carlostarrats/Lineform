import XCTest
@testable import LineformCore

/// Source marks → the rendered text Read shows, through the renderer's `.sourceSpan`: a mark must
/// land on the same words in Read as in Write, on CRLF, BOM and CJK files and after stripped markup.
@MainActor
final class ReadSourceMarkMapperTests: XCTestCase {
    private func render(_ source: String) -> NSAttributedString {
        MarkdownPreviewRenderer().render(
            source,
            profile: .original,
            columnWidth: 600,
            mermaidProvider: DisabledMermaidImageProvider(),
            mathProvider: DisabledMathImageProvider(),
            diagramLog: NullDiagramFailureLog(),
            appVersion: "0"
        )
    }

    private func mapped(_ needles: [String], in source: String) -> [String] {
        let ns = source as NSString
        let rendered = render(source)
        let marks = TextMarks(needles.map { ns.range(of: $0) })
        let result = ReadSourceMarkMapper.renderedRanges(for: marks, source: ns, rendered: rendered)
        return result.ranges.map { (rendered.string as NSString).substring(with: $0) }
    }

    func testProseMapsToTheSameWordsOnCRLFAndBOMFiles() {
        let source = "\u{FEFF}# Title\r\n\r\nFirst line here.\r\n\r\nThe agent wrote this line.\r\n"
        XCTAssertEqual(mapped(["agent wrote"], in: source), ["agent wrote"])
        XCTAssertEqual(mapped(["First"], in: source), ["First"])
    }

    func testStrippedMarkupStillFindsTheMarkedWords() {
        let source = "Intro.\n\nSome **bold words** and a [link text](https://example.com) here.\n"
        XCTAssertEqual(mapped(["bold words"], in: source), ["bold words"])
        XCTAssertEqual(mapped(["link text"], in: source), ["link text"])
    }

    func testCJKMapsCharacterForCharacter() {
        let source = "前文。\n\n代理改写了这一句话。\n"
        XCTAssertEqual(mapped(["改写了"], in: source), ["改写了"])
    }
}
