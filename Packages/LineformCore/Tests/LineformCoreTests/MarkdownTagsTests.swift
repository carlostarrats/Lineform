import XCTest
@testable import LineformCore

private struct StubReader: CrossFileSearchFileReading {
    let texts: [String: String]
    func readSearchableText(at url: URL) -> String? { texts[url.path] }
}

final class MarkdownTagsTests: XCTestCase {
    func testFrontMatterListsAndInlineTags() {
        let text = """
        ---
        title: Harbour survey
        tags: [harbour, "survey"]
        ---
        # Harbour survey

        We walked the east wall #ideas and #trip/2026.
        """
        XCTAssertEqual(MarkdownTags.tags(in: text), ["harbour", "survey", "ideas", "trip/2026"])
    }

    func testFrontMatterCommaAndBlockLists() {
        XCTAssertEqual(MarkdownTags.tags(in: "---\ntags: a, #b\n---\n"), ["a", "b"])
        XCTAssertEqual(MarkdownTags.tags(in: "---\ntags:\n  - one\n  - two\nauthor: x\n---\n"), ["one", "two"])
        XCTAssertEqual(MarkdownTags.tags(in: "\u{FEFF}---\r\ntag: solo\r\n---\r\nBody #more\r\n"), ["solo", "more"])
    }

    func testNotTags() {
        let text = """
        # Heading is not a tag
        ## Neither
        Issue #42 is a number. A url http://x.com/#frag and a#b.
        Escaped \\#nope and code `#code` here.

        ```
        #fenced
        ```

            #indented
        """
        XCTAssertEqual(MarkdownTags.tags(in: text), [])
    }

    func testCodeInListsAndQuotesAndYAMLCommentsAreNotTags() {
        let text = "---\ntags: [a, b] # old\n---\n1. Step\n\n    ```c\n    #define X\n    ```\n> ```\n> #include\n> ```\nreal #tag\n"
        XCTAssertEqual(MarkdownTags.tags(in: text), ["a", "b", "tag"])
    }

    func testCaseInsensitiveOnceAndTrailingPunctuation() {
        XCTAssertEqual(MarkdownTags.tags(in: "#Ideas then #ideas, #IDEAS. #draft- #日本語"), ["Ideas", "draft", "日本語"])
        XCTAssertTrue(MarkdownTags.contains(["Ideas", "trip"], all: ["#ideas", "TRIP"]))
        XCTAssertFalse(MarkdownTags.contains(["Ideas"], all: ["ideas", "trip"]))
    }

    func testUnclosedFrontMatterIsText() {
        XCTAssertEqual(MarkdownTags.tags(in: "---\ntags: [a]\nno close #real"), ["real"])
    }

    @MainActor
    func testIndexCountsNotesMostUsedFirst() async {
        let reader = StubReader(texts: [
            "/a.md": "#harbour #survey",
            "/b.md": "---\ntags: [Harbour]\n---\n",
            "/c.md": "#ideas",
        ])
        let index = MarkdownTagIndex(reader: reader)
        let entries = ["/a.md", "/b.md", "/c.md"].map { path in
            QuickOpenEntry(id: path, url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent,
                           relativePath: String(path.dropFirst()), rootTitle: "Root")
        }
        await index.refresh(entries: entries).value
        XCTAssertEqual(index.counts.map(\.tag), ["harbour", "ideas", "survey"])
        XCTAssertEqual(index.counts.first?.noteCount, 2)
    }

    @MainActor
    func testSearchKeepsOnlyTaggedNotes() async {
        let reader = StubReader(texts: [
            "/a.md": "#harbour low tide",
            "/b.md": "#harbour calm",
            "/c.md": "tide without the tag",
        ])
        let entries = ["/a.md", "/b.md", "/c.md"].map { path in
            QuickOpenEntry(id: path, url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent,
                           relativePath: String(path.dropFirst()), rootTitle: "Root")
        }
        let model = CrossFileSearchModel(reader: reader, debounceInterval: 0)
        await model.search(query: "", tags: ["harbour"], entries: entries)?.value
        XCTAssertEqual(Set(model.results.map(\.name)), ["a.md", "b.md"])
        XCTAssertEqual(model.taggedCount, 2)
        await model.search(query: "tide", tags: ["Harbour"], entries: entries)?.value
        XCTAssertEqual(model.results.map(\.name), ["a.md"])
        XCTAssertEqual(model.taggedCount, 2)
        await model.search(query: "tide", entries: entries)?.value
        XCTAssertEqual(Set(model.results.map(\.name)), ["a.md", "c.md"])
        XCTAssertNil(model.taggedCount)
    }
}

final class WriteFrontMatterFoldTests: XCTestCase {
    private let note = "---\ndate: 2026-12-20\nauthor: Sample Writer\ntags: [harbour, survey]\n---\n# Harbour survey\n"

    func testSummaryAndBlock() {
        var fold = WriteFrontMatterFold()
        let text = note as NSString
        XCTAssertNotNil(fold.reload(text: text))
        XCTAssertEqual(fold.block, NSRange(location: 0, length: text.range(of: "# Harbour").location))
        XCTAssertEqual(fold.folded, fold.block)
        let summary = WriteFrontMatterFold.summary(of: text.substring(with: fold.block!), fallback: "FM", locale: Locale(identifier: "en_US"))
        XCTAssertEqual(summary, "Dec 20, 2026 · Sample Writer · harbour, survey")
        XCTAssertEqual(WriteFrontMatterFold.summary(of: "---\nlayout: post\n---\n", fallback: "FM"), "FM")
    }

    func testOpenCloseAndSelection() {
        var fold = WriteFrontMatterFold()
        _ = fold.reload(text: note as NSString)
        let block = fold.block!
        XCTAssertTrue(fold.contains(selection: NSRange(location: 0, length: 0)))
        XCTAssertTrue(fold.contains(selection: NSRange(location: block.length - 1, length: 0)))
        XCTAssertFalse(fold.contains(selection: NSRange(location: block.length, length: 0)))
        XCTAssertEqual(fold.setOpen(true), block)
        XCTAssertNil(fold.folded)
        XCTAssertNil(fold.setOpen(true))
    }

    func testEditsBelowTheBlockNeverRescan() {
        var fold = WriteFrontMatterFold()
        let base = note as NSString
        _ = fold.reload(text: base)
        let typed = (note + "x") as NSString
        XCTAssertNil(fold.textDidChange(editedRange: NSRange(location: base.length, length: 1), changeInLength: 1, text: typed))
    }

    func testEditInsideUpdatesAndBreakingTheCloseRemovesIt() {
        var fold = WriteFrontMatterFold()
        _ = fold.reload(text: note as NSString)
        let broken = note.replacingOccurrences(of: "\n---\n#", with: "\n--\n#") as NSString
        let at = (note as NSString).range(of: "\n---\n#").location + 1
        XCTAssertNotNil(fold.textDidChange(editedRange: NSRange(location: at, length: 2), changeInLength: -1, text: broken))
        XCTAssertNil(fold.block)
        XCTAssertNil(fold.folded)
    }

    /// Nothing is ever typed out of sight: typing a block's closing line, or any edit inside it,
    /// shows it open; a block with more on its closing line never folds.
    func testTypingOrEditingTheBlockShowsItOpen() {
        var fold = WriteFrontMatterFold()
        let before = "---\ntitle: x\n--\nBody\n" as NSString
        _ = fold.reload(text: before)
        XCTAssertNil(fold.block)
        let after = "---\ntitle: x\n---\nBody\n" as NSString
        _ = fold.textDidChange(editedRange: NSRange(location: 14, length: 1), changeInLength: 1, text: after)
        XCTAssertNotNil(fold.block)
        XCTAssertNil(fold.folded, "the closing dash just typed leaves it open")

        _ = fold.reload(text: after)
        XCTAssertNotNil(fold.folded)
        // Backspace at the start of the body joins it onto the closing line.
        let joined = "---\ntitle: x\n---Body\n" as NSString
        _ = fold.textDidChange(editedRange: NSRange(location: 16, length: 0), changeInLength: -1, text: joined)
        XCTAssertNil(fold.folded, "text on the closing line is never hidden")

        let bare = "---\ntitle: x\n---" as NSString
        _ = fold.reload(text: bare)
        XCTAssertNil(fold.folded, "a block with no line break after it does not fold")

        // Typing the body's first character is not an edit inside the block.
        _ = fold.reload(text: after)
        let typed = "---\ntitle: x\n---\nXBody\n" as NSString
        _ = fold.textDidChange(editedRange: NSRange(location: 18, length: 1), changeInLength: 1, text: typed)
        XCTAssertNotNil(fold.folded, "the body's first key leaves it folded")

        // A whole-text reload keeps it as it was.
        _ = fold.reload(text: after)
        _ = fold.setOpen(true)
        _ = fold.textDidChange(editedRange: NSRange(location: 0, length: after.length), changeInLength: 0, text: after)
        XCTAssertTrue(fold.isOpen)
    }

    func testCaretOnOpeningIsTheEndOfTheLastKeyLine() {
        var fold = WriteFrontMatterFold()
        let text = "\u{FEFF}---\r\ntitle: T\r\ntags: [a]\r\n---\r\nBody\r\n" as NSString
        _ = fold.reload(text: text)
        XCTAssertEqual(fold.caretOnOpening(in: text), text.range(of: "[a]").location + 3)
        let lf = "---\ndate: 2026-12-20\n---\nBody" as NSString
        _ = fold.reload(text: lf)
        XCTAssertEqual(fold.caretOnOpening(in: lf), lf.range(of: "20\n---").location + 2)
    }

    func testCRLFAndBOM() {
        var fold = WriteFrontMatterFold()
        let text = "\u{FEFF}---\r\ntitle: T\r\n---\r\nBody\r\n" as NSString
        _ = fold.reload(text: text)
        XCTAssertEqual(fold.block, NSRange(location: 0, length: text.range(of: "Body").location))
        XCTAssertTrue(fold.hides(characterAt: 1, in: text))
        XCTAssertFalse(fold.hides(characterAt: text.range(of: "\r\n").location, in: text))
        XCTAssertFalse(fold.hides(characterAt: text.range(of: "\r\n").location + 1, in: text))
    }
}
