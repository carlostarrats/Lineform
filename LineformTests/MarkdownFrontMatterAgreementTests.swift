import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// Quick Look shows the front matter header as Read does: the appex reads it through the app's one
/// rule (`MarkdownFrontMatter`, linked since 2026-12-11), so this checks what each SHOWS — no YAML
/// line, the title once.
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
