import XCTest
@testable import LineformCore

/// Read and Preview make links tappable (owner, 2026-11-28: "If you have a link, it should be
/// clickable"): each link's text carries the address a tap opens.
@MainActor
final class ReadLinkTests: XCTestCase {
    private func links(in markdown: String) -> [(text: String, url: String)] {
        let rendered = MarkdownPreviewRenderer().render(markdown, profile: .original)
        var found: [(String, String)] = []
        rendered.enumerateAttribute(.lineformLinkURL, in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            guard let url = value as? URL else { return }
            found.append(((rendered.string as NSString).substring(with: range), url.absoluteString))
        }
        return found
    }

    func testEveryKindOfLinkOpens() {
        let found = links(in: "See [the site](https://lineform.app), https://apple.com/mac and www.example.com or <https://a.org>.")
        XCTAssertEqual(found.map(\.text), ["the site", "https://apple.com/mac", "www.example.com", "https://a.org"])
        XCTAssertEqual(found.map(\.url), ["https://lineform.app", "https://apple.com/mac", "https://www.example.com", "https://a.org"])
    }

    func testLinksInListsAndQuotesOpen() {
        XCTAssertEqual(links(in: "- https://a.org\n\n> www.b.org\n\n- [ ] see https://c.org").map(\.url),
                       ["https://a.org", "https://www.b.org", "https://c.org"])
    }

    func testCodeAndLocalPathsDoNotOpen() {
        XCTAssertTrue(links(in: "`https://a.org` and [notes](notes.md) and [x](javascript:alert(1))").isEmpty)
        XCTAssertTrue(links(in: "```\nhttps://a.org\n```").isEmpty)
    }

    func testTheTextReadsAsWritten() {
        let rendered = MarkdownPreviewRenderer().render("Go to <https://a.org> now", profile: .original)
        XCTAssertEqual(rendered.string.trimmingCharacters(in: .whitespacesAndNewlines), "Go to https://a.org now")
    }
}
