import XCTest
@testable import LineformCore

/// The blocks of every scanned page → one basic Markdown note: `#`, `##`, `- ` and `N. `, joined
/// paragraphs (no space beside CJK, a line-end hyphen kept), pages in order with no `---`, the
/// page's characters kept (escapes that Read removes again), never front matter, nothing extra.
@MainActor
final class ScanMarkdownBuilderTests: XCTestCase {
    private func note(_ pages: [[ScanBlock]]) -> String? { ScanMarkdownBuilder.markdown(pages: pages) }

    /// What Read shows for `markdown`.
    private func rendered(_ markdown: String) -> String {
        MarkdownPreviewRenderer().render(markdown, profile: .original).string
    }

    func testTitleHeadingsListsAndParagraphs() throws {
        let markdown = try XCTUnwrap(note([[
            .title(["Birds of the Estuary"]),
            .heading("Terns"),
            .paragraph(["Common terns arrive in late April", "and nest on the shingle spit."]),
            .heading("Where to look"),
            .listItem(.bullet, ["The north end of the spit"]),
            .listItem(.bullet, ["The old jetty at low tide"]),
            .listItem(.number(3, delimiter: "."), ["Wait at the second hide"]),
        ]]))
        XCTAssertEqual(markdown, """
        # Birds of the Estuary

        ## Terns

        Common terns arrive in late April and nest on the shingle spit.

        ## Where to look

        - The north end of the spit
        - The old jetty at low tide
        3. Wait at the second hide

        """)
    }

    func testLaterPageTitlesAreSectionsNeverASecondTitle() throws {
        let markdown = try XCTUnwrap(note([[.title(["One"]), .paragraph(["Body."])], [.title(["Two"]), .paragraph(["More."])]]))
        XCTAssertEqual(markdown, "# One\n\nBody.\n\n## Two\n\nMore.\n")
        XCTAssertFalse(markdown.contains("---"))
    }

    func testWrappedLinesJoinByScript() {
        XCTAssertEqual(ScanMarkdownBuilder.join(["The light came", "in low"]), "The light came in low")
        XCTAssertEqual(ScanMarkdownBuilder.join(["普通燕鸥在四月", "下旬抵达"]), "普通燕鸥在四月下旬抵达")
        XCTAssertEqual(ScanMarkdownBuilder.join(["日本語の文章は", "続きます。"]), "日本語の文章は続きます。")
        XCTAssertEqual(ScanMarkdownBuilder.join(["한국어", "문장"]), "한국어 문장")
        // A mixed page joins each seam by the characters on either side of it.
        XCTAssertEqual(ScanMarkdownBuilder.join(["Read the 说明", "carefully and", "然后开始"]), "Read the 说明carefully and然后开始")
    }

    func testLineEndHyphenIsKeptAndJoinedWithNoSpace() {
        XCTAssertEqual(ScanMarkdownBuilder.join(["a long-", "term plan"]), "a long-term plan")
        XCTAssertEqual(ScanMarkdownBuilder.join(["infor-", "mation"]), "infor-mation")
    }

    /// Every non-whitespace character of the page appears in the note, in order (escapes and
    /// Markdown markers aside).
    func testNoCharacterOfThePageIsLost() throws {
        let pages: [[ScanBlock]] = [[
            .title(["Notes, 2 * 3 = 6"]),
            .paragraph(["make_test_file uses `x` and [a](b)", "for $5 and $10 \\ done-", "ness 普通燕鸥。"]),
            .listItem(.bullet, ["a. Lettered"]),
            .listItem(.number(2, delimiter: ")"), ["Second"]),
        ]]
        let markdown = try XCTUnwrap(note(pages))
        let expected = pages.flatMap { $0.flatMap(\.lines) }.joined().filter { !$0.isWhitespace }
        var remaining = Substring(markdown.filter { !$0.isWhitespace })
        for character in expected {
            guard let index = remaining.firstIndex(of: character) else {
                return XCTFail("'\(character)' is missing from \(markdown)")
            }
            remaining = remaining[remaining.index(after: index)...]
        }
    }

    /// Escapes the builder writes show WITHOUT their backslash in Read: the plain text on screen
    /// is the page's text.
    func testEscapedPageTextShowsAsWrittenInRead() throws {
        let samples = [
            "2 * 3 is six",
            "make_test_file runs",
            "the `x` variable",
            "see [a](b) here",
            "$5 and $10 each",
            "a ~tilde~ and ~~strike~~",
            "a back\\slash and **bold** and _under_",
            "f(x) = !y and ![alt](pic.png)",
            "a [x] box and [b]",
            "[",
            "an open [ bracket",
        ]
        for sample in samples {
            let markdown = try XCTUnwrap(note([[.paragraph(["Intro text."]), .paragraph([sample])]]))
            let shown = rendered(markdown)
            XCTAssertTrue(shown.contains(sample), "Read shows \(shown.debugDescription) for \(sample.debugDescription)")
        }
    }

    func testAParagraphWithoutEndingPunctuationContinuesOnTheNextPage() throws {
        let latin = try XCTUnwrap(note([[.paragraph(["They feed in the shallow"])], [.paragraph(["channels at dawn."]), .paragraph(["New one."])]]))
        XCTAssertEqual(latin, "They feed in the shallow channels at dawn.\n\nNew one.\n")
        let cjk = try XCTUnwrap(note([[.paragraph(["普通燕鸥在四月"])], [.paragraph(["下旬抵达。"])]]))
        XCTAssertEqual(cjk, "普通燕鸥在四月下旬抵达。\n")
    }

    func testASentenceEndingAPageStartsANewParagraph() throws {
        for ending in ["dawn.", "dawn?", "dawn!", "dawn:", "dawn;", "dawn.”", "dawn.)", "四月。", "四月！", "四月？」"] {
            let markdown = try XCTUnwrap(note([[.paragraph(["At " + ending])], [.paragraph(["Next."])]]))
            XCTAssertEqual(markdown, "At \(ending)\n\nNext.\n", ending)
        }
    }

    func testANextPageStartingWithAHeadingNeverJoins() throws {
        let markdown = try XCTUnwrap(note([[.paragraph(["no ending here"])], [.heading("Waders"), .paragraph(["Redshank."])]]))
        XCTAssertEqual(markdown, "no ending here\n\n## Waders\n\nRedshank.\n")
    }

    func testNeverStartsWithFrontMatter() throws {
        let markdown = try XCTUnwrap(note([[.paragraph(["---"]), .paragraph(["title: no"]), .paragraph(["---"])]]))
        XCTAssertFalse(markdown.hasPrefix("---"))
        XCTAssertNil(MarkdownFrontMatter.range(in: markdown))
        XCTAssertTrue(rendered(markdown).contains("title: no"))
    }

    func testEmptyInputGivesNil() {
        XCTAssertNil(note([]))
        XCTAssertNil(note([[], []]))
        XCTAssertNil(note([[.paragraph(["   "]), .paragraph([])]]))
        XCTAssertNil(note([ScanLayout.blocks(for: ScanPage(blocks: [ScanTextBlock(lines: [])]))]))
    }

    func testNFDAndCJKAreKeptByteForByte() throws {
        let nfd = "Cafe\u{301} na\u{308}ive"
        let cjk = "普通燕鸥。日本語。한국어."
        let markdown = try XCTUnwrap(note([[.paragraph([nfd]), .paragraph([cjk])]]))
        XCTAssertEqual(Array(markdown.utf8), Array("\(nfd)\n\n\(cjk)\n".utf8))
    }

    func testNothingButThePageIsWritten() throws {
        let markdown = try XCTUnwrap(note([[.paragraph(["Only this."])]]))
        XCTAssertEqual(markdown, "Only this.\n")
    }
}
