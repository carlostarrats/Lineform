import XCTest
@testable import LineformCore

/// Front matter is read by one rule (`MarkdownFrontMatter`) everywhere: Writing Tools protection
/// over raw text, the renderer, read aloud, the outline and the AI structure map over
/// `markdownSourceLines`. Nothing here may change or misplace the writer's text.
final class MarkdownFrontMatterTests: XCTestCase {
    private let english = Locale(identifier: "en")

    private static let fixtures: [String] = [
        "---\ntitle: Field notes\ndate: 2026-11-20\nauthor: Carlos\n---\nBody",
        "---\r\ntitle: Field notes\r\ndate: 2026-11-20\r\nauthor: Carlos\r\n---\r\nBody",
        "\u{FEFF}---\ntitle: Field notes\n---\nBody",
        "\u{FEFF}---\r\ntitle: Field notes\r\n---\r\nBody",
        "---\n---\nBody",
        "---\ntitle: never closed\nBody",
        "Intro\n\n---\n\ntitle: not front matter\n---",
        "--- \ntitle: x\n---",
        "---",
        "",
    ]

    // MARK: - The range rule

    func testRawRangeAndLineRuleAgree() {
        for text in Self.fixtures {
            let raw = MarkdownFrontMatter.range(in: text)
            let source = markdownSourceLines(in: text)
            let closing = MarkdownFrontMatter.closingLineIndex(in: source.lines)
            XCTAssertEqual(raw != nil, closing != nil, text.debugDescription)
            guard let raw, let closing else { continue }
            XCTAssertEqual(raw.location, 0, text.debugDescription)
            // The raw range ends on the closing line, past its `---`.
            let closingLine = source.ranges[closing]
            XCTAssertGreaterThanOrEqual(NSMaxRange(raw), closingLine.location + 3, text.debugDescription)
            XCTAssertLessThanOrEqual(NSMaxRange(raw), NSMaxRange(closingLine) + 1, text.debugDescription)
        }
    }

    func testWritingToolsProtectionUsesTheSameRange() {
        for text in Self.fixtures {
            let ns = text as NSString
            guard let raw = MarkdownFrontMatter.range(in: text) else {
                if ns.length > 4 {
                    XCTAssertFalse(MarkdownWritingToolsProtection.isInsideCodeOrFrontMatter(location: 4, in: text),
                                   text.debugDescription)
                }
                continue
            }
            for location in [0, max(0, NSMaxRange(raw) - 1)] {
                XCTAssertTrue(MarkdownWritingToolsProtection.isInsideCodeOrFrontMatter(location: location, in: text),
                              text.debugDescription)
            }
        }
    }

    func testALaterRuleIsStillARule() {
        let lines = ["Intro", "", "---", "", "After"]
        XCTAssertNil(MarkdownFrontMatter.closingLineIndex(in: lines))
        XCTAssertTrue(markdownBlocks(in: lines, recognizesFrontMatter: true).contains(.horizontalRule(lineIndex: 2)))
    }

    // MARK: - Keys

    func testReadsTitleDateAuthorOnLFCRLFAndBOM() {
        for text in Self.fixtures.prefix(2) {
            XCTAssertEqual(MarkdownFrontMatter.read(text),
                           MarkdownFrontMatter(title: "Field notes", date: "2026-11-20", author: "Carlos"))
        }
        XCTAssertEqual(MarkdownFrontMatter.read(Self.fixtures[2])?.title, "Field notes")
        XCTAssertEqual(MarkdownFrontMatter.read(Self.fixtures[3])?.title, "Field notes")
    }

    func testQuotesMissingKeysAndNonScalars() {
        let text = """
        ---
        title: "Quoted: with a colon"
        author: 'Ada'
        tags: [walk, river]
        date:
        nested:
          title: inner
        summary: |
          block
        ---
        """
        XCTAssertEqual(MarkdownFrontMatter.read(text),
                       MarkdownFrontMatter(title: "Quoted: with a colon", date: nil, author: "Ada"))
        XCTAssertEqual(MarkdownFrontMatter.read("---\ntitle: [a, b]\n---"), MarkdownFrontMatter())
        XCTAssertEqual(MarkdownFrontMatter.read("---\n---"), MarkdownFrontMatter())
        XCTAssertNil(MarkdownFrontMatter.read("---\ntitle: open"))
    }

    func testDateShownAsMediumDateOrExactlyAsWritten() {
        XCTAssertEqual(MarkdownFrontMatter.displayDate("2026-11-20", locale: english), "Nov 20, 2026")
        XCTAssertEqual(MarkdownFrontMatter.displayDate("2026-11-20T23:30:00-08:00", locale: english), "Nov 20, 2026")
        XCTAssertEqual(MarkdownFrontMatter.displayDate("2026-11-20 09:15", locale: english), "Nov 20, 2026")
        XCTAssertEqual(MarkdownFrontMatter.displayDate("2026-02-30", locale: english), "2026-02-30")
        XCTAssertEqual(MarkdownFrontMatter.displayDate("next spring", locale: english), "next spring")
        let header = MarkdownFrontMatter(title: "T", date: "2026-11-20", author: "Carlos").headerLine(locale: english)
        XCTAssertEqual(header, "Nov 20, 2026 · Carlos")
        XCTAssertNil(MarkdownFrontMatter(title: "T").headerLine(locale: english))
    }

    // MARK: - Read

    @MainActor
    func testRenderedHeaderHidesTheYAMLAndMapsToItsSource() throws {
        for text in [Self.fixtures[0], Self.fixtures[1]] {
            let rendered = MarkdownPreviewRenderer().render(text, profile: .original)
            let string = rendered.string
            XCTAssertFalse(string.contains("title:"), text.debugDescription)
            XCTAssertFalse(string.contains("author:"), text.debugDescription)
            XCTAssertTrue(string.contains("Field notes"))
            XCTAssertTrue(string.contains("Carlos"))
            let span = try XCTUnwrap(rendered.attribute(.sourceSpan, at: 0, effectiveRange: nil) as? NSValue).rangeValue
            let frontMatter = try XCTUnwrap(MarkdownFrontMatter.range(in: text))
            XCTAssertEqual(span.location, 0)
            // The header's span ends on the closing line: the whole block, never past it.
            let closingLine = markdownSourceLines(in: text).ranges[4]
            XCTAssertEqual(NSMaxRange(span), NSMaxRange(closingLine))
            XCTAssertLessThanOrEqual(NSMaxRange(span), NSMaxRange(frontMatter))
            let body = (string as NSString).range(of: "Body")
            let bodySpan = try XCTUnwrap(rendered.attribute(.sourceSpan, at: body.location, effectiveRange: nil) as? NSValue).rangeValue
            XCTAssertEqual((text as NSString).substring(with: bodySpan), "Body")
        }
        // A BOM'd file: the header's span starts past the mark, as line 1 does.
        let bom = MarkdownPreviewRenderer().render(Self.fixtures[2], profile: .original)
        let bomSpan = try XCTUnwrap(bom.attribute(.sourceSpan, at: 0, effectiveRange: nil) as? NSValue).rangeValue
        XCTAssertEqual(bomSpan.location, 1)
    }

    @MainActor
    func testTitleRepeatedByTheFirstHeadingShowsOnce() {
        let same = MarkdownPreviewRenderer().render("---\ntitle: Field notes\n---\n# Field **notes**\n\nBody", profile: .original).string
        XCTAssertEqual(same.components(separatedBy: "Field notes").count - 1, 1, same)
        let different = MarkdownPreviewRenderer().render("---\ntitle: Field notes\n---\n# Another\n\nBody", profile: .original).string
        XCTAssertTrue(different.contains("Field notes"))
        XCTAssertTrue(different.contains("Another"))
        XCTAssertEqual(MarkdownPreviewRenderer().render("---\n---\nBody", profile: .original).string, "Body")
        // The hidden heading takes the blank lines above it along: the title is followed by the
        // one blank line a visible first heading has, on LF and CRLF, with Body's span intact.
        let spaced = "---\ntitle: Field notes\n---\n\n# Field notes\n\nBody"
        let visible = MarkdownPreviewRenderer().render("# Field notes\n\nBody", profile: .original).string
        for text in [spaced, spaced.replacingOccurrences(of: "\n", with: "\r\n")] {
            let rendered = MarkdownPreviewRenderer().render(text, profile: .original)
            XCTAssertEqual(rendered.string, visible, text.debugDescription)
            let body = (rendered.string as NSString).range(of: "Body")
            let span = (rendered.attribute(.sourceSpan, at: body.location, effectiveRange: nil) as? NSValue)?.rangeValue
            XCTAssertEqual(span.map { (text as NSString).substring(with: $0) }, "Body")
        }
    }

    func testOutlineListsTheTitleOnlyWhenNoHeadingRepeatsIt() {
        let parser = MarkdownOutlineParser()
        let titled = parser.items(in: "---\ntitle: Field notes\n# a YAML comment\n---\n## First\n")
        XCTAssertEqual(titled.map(\.title), ["Field notes", "First"])
        XCTAssertEqual(titled.first?.characterRange.location, 0)
        XCTAssertEqual(parser.items(in: "---\ntitle: Field notes\n---\n# Field notes\n").map(\.title), ["Field notes"])
        XCTAssertEqual(parser.items(in: "---\nauthor: x\n---\n# Only\n").map(\.title), ["Only"])
    }

    func testReadAloudSpeaksTheHeaderAsShown() {
        let spoken = SpeechTextExtractor.spokenText(
            from: "---\ntitle: Field notes\ndate: 2026-11-20\nauthor: Carlos\ntags: secret\n---\n# Field notes\n\nBody"
        )
        let lines = spoken.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Field notes")
        XCTAssertEqual(lines.count, 3, spoken)
        XCTAssertTrue(lines[1].contains("Carlos"))
        XCTAssertEqual(lines.last, "Body")
        XCTAssertFalse(spoken.contains("secret"))
        XCTAssertFalse(spoken.contains("title"))
        // A passage that starts later is never read as front matter.
        let passage = SpeechTextExtractor.mapped(from: "Intro\n---\ntitle: x\n---\n", range: NSRange(location: 6, length: 18))
        XCTAssertTrue(passage.text.contains("title: x"))
    }

    func testStructureMapLeavesFrontMatterOutOfProse() {
        let text = "---\ntitle: Do not touch\n---\nProse here"
        let prose = MarkdownStructureMap.proseSegments(in: text, selection: NSRange(location: 0, length: (text as NSString).length))
        XCTAssertEqual(prose.map(\.text), ["Prose here"])
    }
}
