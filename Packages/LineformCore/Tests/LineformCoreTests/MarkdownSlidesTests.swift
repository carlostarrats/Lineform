import XCTest
@testable import LineformCore

/// The split is the one definition of a slide: only a `---` divider Read draws starts one; code,
/// math, mermaid, setext underlines and front matter never do; ranges are exact in the original
/// text (CRLF and BOM), and the text is never changed.
final class MarkdownSlidesTests: XCTestCase {
    private func contents(_ text: String) -> [String] {
        MarkdownSlides.split(text).map { (text as NSString).substring(with: $0.range) }
    }

    func testDashRulesSplit() {
        XCTAssertEqual(contents("# One\n\n---\n\n# Two\n----\n\nThree\n\n- - -\nFour"),
                       ["# One", "# Two", "Three", "Four"])
    }

    func testStarAndUnderscoreRulesDoNotSplit() {
        XCTAssertEqual(contents("One\n\n***\n\nTwo\n\n___\n\nThree"), ["One\n\n***\n\nTwo\n\n___\n\nThree"])
        XCTAssertFalse(MarkdownSlides.isPresentable("One\n\n***\n\nTwo"))
    }

    func testFencesHoldNoBreaks() {
        XCTAssertEqual(contents("A\n\n```\n---\n```\n\n---\nB"), ["A\n\n```\n---\n```", "B"])
        XCTAssertEqual(contents("A\n\n~~~\n---\n~~~"), ["A\n\n~~~\n---\n~~~"])
        // A four-backtick fence holding an inner ``` line stays open across it.
        XCTAssertEqual(contents("A\n\n````\n```\n---\n```\n````\n\n---\n\nB").count, 2)
        // Unclosed: everything after it is code.
        XCTAssertEqual(contents("A\n\n---\n\n```\ncode\n---\nmore"), ["A", "```\ncode\n---\nmore"])
    }

    func testMathAndMermaidHoldNoBreaks() {
        XCTAssertEqual(contents("$$\nx\n---\n$$\n\n---\nB").count, 2)
        XCTAssertEqual(contents("\\[\nx\n---\n\\]\n\n---\nB").count, 2)
        XCTAssertEqual(contents("```mermaid\n---\ntitle: T\n---\ngraph TD\nA-->B\n```\n\n---\n\nB").count, 2)
        XCTAssertFalse(MarkdownSlides.isPresentable("```mermaid\n---\ntitle: T\n---\ngraph TD\n```"))
    }

    func testFrontMatterNeverSplits() {
        for ending in ["\n", "\r\n"] {
            for bom in ["", "\u{FEFF}"] {
                let text = bom + ["---", "title: Talk", "author: Carlos", "---", "", "# Hello", "", "---", "", "# Next"]
                    .joined(separator: ending)
                let slides = MarkdownSlides.split(text)
                XCTAssertEqual(slides.count, 2, "ending \(ending.debugDescription) bom \(!bom.isEmpty)")
                XCTAssertEqual((text as NSString).substring(with: slides[0].range), "# Hello")
                // The first slide renders from the top, so the header shows on it.
                XCTAssertEqual(slides[0].renderRange.location, 0)
                XCTAssertEqual((text as NSString).substring(with: slides[1].range), "# Next")
            }
        }
        // Empty front matter.
        XCTAssertEqual(contents("---\n---\nOnly"), ["Only"])
        XCTAssertFalse(MarkdownSlides.isPresentable("---\n---\nOnly"))
    }

    func testSetextUnderlineIsNotABreak() {
        XCTAssertEqual(contents("Intro\n---\n\nBody"), ["Intro\n---\n\nBody"])
        XCTAssertFalse(MarkdownSlides.isPresentable("Intro\n---\n\nBody"))
    }

    func testWhitespaceSlidesAreDroppedAndOneSlideIsNotOffered() {
        XCTAssertEqual(contents("A\n\n---\n\n---\n  \n---\nB\n\n---\n"), ["A", "B"])
        XCTAssertFalse(MarkdownSlides.isPresentable("No breaks here."))
        XCTAssertFalse(MarkdownSlides.isPresentable("Only one\n\n---\n"))
        XCTAssertFalse(MarkdownSlides.isPresentable(""))
        XCTAssertTrue(MarkdownSlides.isPresentable("A\n\n---\n\nB"))
    }

    func testStartingSlideForALocation() {
        let text = "---\ntitle: T\n---\nA\n\n---\n\nB\n\n---\nC"
        let ns = text as NSString
        let slides = MarkdownSlides.split(text)
        XCTAssertEqual(slides.count, 3)
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: 0, in: slides), 0, "front matter")
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: ns.range(of: "A").location, in: slides), 0)
        let firstBreak = ns.range(of: "\n---\n\nB").location + 1
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: firstBreak, in: slides), 1, "a break line belongs to the next slide")
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: ns.range(of: "B").location, in: slides), 1)
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: ns.length + 50, in: slides), 2, "past the end")
        XCTAssertEqual(MarkdownSlides.slideIndex(containing: 3, in: []), 0)
    }

    func testRangesAreExactOnCRLFAndBOM() {
        let text = "\u{FEFF}# 第一\r\n\r\nCafe\u{0301} line\r\n\r\n---\r\n\r\n## Two\r\ntext\r\n\r\n---\r\nThree\r\n"
        let ns = text as NSString
        let slides = MarkdownSlides.split(text)
        XCTAssertEqual(slides.map { ns.substring(with: $0.range) },
                       ["# 第一\r\n\r\nCafe\u{0301} line", "## Two\r\ntext", "Three"])
        XCTAssertEqual(slides[0].range.location, 1, "past the BOM")
    }

    func testSplitNeverChangesTheText() {
        let text = "A\r\n---\r\nB"
        let copy = text
        _ = MarkdownSlides.split(text)
        _ = SlideDeck(text: text)
        XCTAssertEqual(text, copy)
    }

    func testBreaksAgreeWithReadsDividersAndFrontMatter() {
        let corpus = [
            "# A\n\n---\n\nB\n\n***\n\n- item\n---\nC",
            "---\ndate: 2026-11-27\n---\n\nIntro\n---\n\n```\n---\n```\n\n---\n\nEnd",
            "\u{FEFF}---\r\nauthor: X\r\n---\r\nOne\r\n\r\n- - -\r\nTwo",
            "> quote\n---\n$$\n---\n$$\n---\nlast"
        ]
        for text in corpus {
            let source = markdownSourceLines(in: text)
            let blocks = markdownBlocks(in: source.lines, lineRanges: source.ranges, recognizesFrontMatter: true)
            let ruleLocations = Set(blocks.compactMap { block -> Int? in
                if case .horizontalRule(let line) = block { return source.ranges[line].location }
                return nil
            })
            let slides = MarkdownSlides.split(text)
            for slide in slides.dropFirst() {
                XCTAssertTrue(ruleLocations.contains(slide.sectionStart), "every break is a divider Read draws: \(text.debugDescription)")
            }
            if let frontMatter = MarkdownFrontMatter.range(in: text), let first = slides.first {
                XCTAssertGreaterThanOrEqual(first.range.location, NSMaxRange(frontMatter), "front matter is never slide text")
            }
        }
    }

    func testFrontMatterHeaderAloneIsATitleSlide() {
        let text = "---\ntitle: Talk\n---\n\n---\n\n# First"
        let slides = MarkdownSlides.split(text)
        XCTAssertEqual(slides.count, 2)
        XCTAssertEqual(slides[0].renderText(in: text), "---\ntitle: Talk\n---")
    }

    // MARK: - The deck

    func testDeckMovesAndClamps() {
        var deck = SlideDeck(text: "A\n\n---\nB\n\n---\nC")
        XCTAssertEqual(deck.count, 3)
        XCTAssertFalse(deck.move(by: -1))
        XCTAssertTrue(deck.move(by: 1))
        XCTAssertEqual(deck.index, 1)
        XCTAssertTrue(deck.go(to: 99))
        XCTAssertEqual(deck.index, 2)
        XCTAssertTrue(deck.isAtEnd)
        XCTAssertFalse(deck.move(by: 1))
    }

    func testChangeWhilePresentingKeepsTheSlideNumberClamped() {
        var deck = SlideDeck(text: "A\n\n---\n\nB\n\n---\n\nC")
        deck.go(to: 1)
        deck.update(text: "A edited\n\n---\n\nB\n\n---\n\nC\n\n---\n\nD")
        XCTAssertEqual(deck.index, 1)
        deck.go(to: 3)
        deck.update(text: "A\n\n---\n\nB")
        XCTAssertEqual(deck.index, 1, "clamped to the new count")
        deck.update(text: "Just one")
        XCTAssertEqual(deck.index, 0, "below two slides it stays on what is left")
        XCTAssertEqual(deck.count, 1)
    }

    func testDeckStartsAtTheSlideBeingRead() {
        let text = "A\n\n---\n\nB\n\n---\n\nC"
        let deck = SlideDeck(text: text, startingAt: (text as NSString).range(of: "C").location)
        XCTAssertEqual(deck.index, 2)
    }

    /// The quick check never hides a real break: wherever `split` finds two slides, it says yes.
    func testQuickCheckAgreesWithTheSplit() {
        let notes = [
            "A\n\n---\n\nB", "A\n\n- - -\nB", "A\n\n   ----  \nB", "A\r\n\r\n---\r\n\r\nB",
            "\u{FEFF}A\n\n---\n\nB", "A\n\n\t---\t\nB", "A\n\n---", "---\ntitle: x\n---\n\nA\n\n---\n\nB",
            "- item\n- item", "A - b - c", "one---two", "A\n\n***\n\nB", "", "-", "---",
            "A\u{2028}---\u{2028}B", "A\n\n-\u{00A0}-\u{00A0}-\n\nB",
        ]
        for note in notes where MarkdownSlides.split(note).count >= 2 {
            XCTAssertTrue(MarkdownSlides.mayHaveBreak(note as NSString), note)
        }
        XCTAssertFalse(MarkdownSlides.mayHaveBreak("- item\n- item\nA - b" as NSString))
        XCTAssertFalse(MarkdownSlides.mayHaveBreak("one---two" as NSString))
    }

    /// A note with a multi-megabyte embedded picture and no break is answered without the split.
    func testQuickCheckSkipsAnEmbeddedPicture() {
        let payload = String(repeating: "iVBORw0KGgoAAAANSUhEUgAA+/==", count: 300_000)
        let text = "# Note\n\n![][a]\n\n[a]: data:image/png;base64," + payload + "\n"
        let start = CFAbsoluteTimeGetCurrent()
        XCTAssertFalse(MarkdownSlides.isPresentable(text))
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - start, 0.1)
        XCTAssertTrue(MarkdownSlides.isPresentable(text + "\n---\n\nTwo"))
    }
}
