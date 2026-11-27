import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// The Quick Look appex mirrors the front matter header by hand (`QuickLookFrontMatter`); it
/// must agree with the app's one rule (`MarkdownFrontMatter`) on the block, the shown keys, the
/// header line and the title-equals-first-heading rule, as `BackslashMathDelimiterTests` does for
/// math.
@MainActor
final class MarkdownFrontMatterAgreementTests: XCTestCase {
    private static let corpus: [String] = [
        "---\ntitle: Field notes\ndate: 2026-11-20\nauthor: Carlos\ntags: walk\n---\nBody",
        "---\r\ntitle: \"Quoted: title\"\r\nauthor: 'Ada'\r\n---\r\n# Quoted: title\r\nBody",
        "\u{FEFF}---\ntitle: Field notes\n---\n# Field **notes**\n\nBody",
        "---\ndate: 2026-02-30\n---\nBody",
        "---\ndate: next spring\nauthor: Carlos\n---\n# Heading\nBody",
        "---\n---\nBody",
        "---\ntitle: never closed\nBody",
        "Intro\n---\ntitle: no\n---",
        "---\ntitle: [list]\nnested:\n  title: inner\n---\nBody",
    ]

    func testQuickLookHeaderAgreesWithTheApp() {
        let english = Locale(identifier: "en")
        for text in Self.corpus {
            let lines = markdownSourceLines(in: text).lines
            let app = MarkdownFrontMatter.closingLineIndex(in: lines).map { closing in
                (closing, MarkdownFrontMatter.parse(lines: lines, closingIndex: closing))
            }
            let quickLook = QuickLookFrontMatter.header(lines: lines, locale: english)
            XCTAssertEqual(app?.0, quickLook?.closingIndex, text.debugDescription)
            XCTAssertEqual(app?.1.title, quickLook?.title, text.debugDescription)
            XCTAssertEqual(app?.1.headerLine(locale: english), quickLook?.kicker, text.debugDescription)
        }
    }

    func testQuickLookShowsTheHeaderOnceAsReadDoes() {
        for text in Self.corpus {
            let read = MarkdownPreviewRenderer().render(text, profile: .original).string
            let quickLook = QuickLookMarkdownRenderer.render(text).string
            // Neither shows a hidden key or the YAML lines.
            for hidden in ["tags:", "nested:", "author:", "date:"] {
                XCTAssertEqual(read.contains(hidden), quickLook.contains(hidden), "\(hidden) in \(text.debugDescription)")
            }
            if let title = MarkdownFrontMatter.read(text)?.title {
                let shown = title
                XCTAssertEqual(read.components(separatedBy: shown).count, quickLook.components(separatedBy: shown).count,
                               text.debugDescription)
            }
        }
    }
}
