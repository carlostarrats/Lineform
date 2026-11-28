import XCTest
@testable import LineformCore

/// Spoken word → rendered word: repeated words resolve in order, list items and tables (one
/// whole-block span) keep moving forward, skipped code is never highlighted, and a Write start
/// maps through its base offset. Never a wrong word.
@MainActor
final class ReadWordLocatorTests: XCTestCase {
    private func words(of map: SpokenTextMap) -> [NSRange] {
        let ns = map.text as NSString
        var ranges: [NSRange] = []
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byWords) { _, range, _, _ in
            ranges.append(range)
        }
        return ranges
    }

    func testEveryWordLandsOnTheSameWordInReadInOrder() {
        let text = """
        # The title the title

        The cat saw the cat and **the** dog.

        - the first item
        - the second item

        | Name | Count |
        | --- | --- |
        | the cat | 3 |

        ```
        the code is skipped
        ```

        Last the line.
        """
        for source in [text, text.replacingOccurrences(of: "\n", with: "\r\n"), "\u{FEFF}" + text] {
            let rendered = MarkdownPreviewRenderer().render(source, profile: .original)
            let renderedString = rendered.string as NSString
            let map = SpeechTextExtractor.mapped(from: source)
            let locator = ReadWordLocator(rendered: rendered)
            var previous = -1
            var found = 0
            let spokenWords = words(of: map)
            for range in spokenWords {
                guard let shown = locator.renderedRange(forSpokenRange: range, in: map) else { continue }
                found += 1
                XCTAssertEqual(locator.renderedRange(forSpokenRange: range, in: map), shown, "asking again gives the same word")
                XCTAssertEqual(renderedString.substring(with: shown), (map.text as NSString).substring(with: range))
                XCTAssertGreaterThan(shown.location, previous, "a word went backwards")
                previous = shown.location
                XCTAssertFalse(renderedString.substring(with: renderedString.paragraphRange(for: shown)).contains("skipped"),
                               "a code word was highlighted")
            }
            XCTAssertEqual(found, spokenWords.count, "every spoken word is shown")
        }
    }

    func testAWriteStartMapsThroughTheBaseOffset() {
        let text = "Before the caret.\n\nAfter the caret, the end.\n"
        let start = (text as NSString).range(of: "After").location
        let map = SpeechTextExtractor.mapped(from: text, range: NSRange(location: start, length: (text as NSString).length - start))
        let rendered = MarkdownPreviewRenderer().render(text, profile: .original)
        let locator = ReadWordLocator(rendered: rendered)
        let the = (map.text as NSString).range(of: "the")
        let shown = locator.renderedRange(forSpokenRange: the, in: map)
        XCTAssertEqual(shown?.location, (rendered.string as NSString).range(of: "After the").location + 6,
                       "the word after the caret, not the one before it")
    }

    func testAWordNotOnThePageIsNotHighlighted() {
        let rendered = MarkdownPreviewRenderer().render("Hello world.", profile: .original)
        let locator = ReadWordLocator(rendered: rendered)
        let other = SpeechTextExtractor.mapped(from: "Goodbye moon.")
        XCTAssertNil(locator.renderedRange(forSpokenRange: NSRange(location: 0, length: 7), in: other))
    }

    /// Write's editor: every spoken word lands on the same word in the Markdown source, in order,
    /// and a Write start (the caret) maps through its base offset.
    func testEveryWordLandsOnTheSameWordInTheSourceInOrder() {
        let text = "# The title the title\n\nThe cat saw the cat and **the** dog.\n\n- the first item\n\n| Name | Count |\n| --- | --- |\n| the cat | 3 |\n\n```\nthe code is skipped\n```\n\nLast the line.\n"
        let source = text as NSString
        let map = SpeechTextExtractor.mapped(from: text)
        let locator = ReadWordLocator(sourceText: text)
        var previous = -1
        var found = 0
        let spokenWords = words(of: map)
        for range in spokenWords {
            guard let shown = locator.renderedRange(forSpokenRange: range, in: map) else { continue }
            found += 1
            XCTAssertEqual(source.substring(with: shown), (map.text as NSString).substring(with: range))
            XCTAssertGreaterThan(shown.location, previous, "a word went backwards")
            previous = shown.location
            XCTAssertFalse(source.substring(with: source.paragraphRange(for: shown)).contains("skipped"))
        }
        XCTAssertEqual(found, spokenWords.count, "every spoken word is shown")

        let start = source.range(of: "Last").location
        let tail = SpeechTextExtractor.mapped(from: text, range: NSRange(location: start, length: source.length - start))
        let fromCaret = ReadWordLocator(sourceText: text)
        let the = (tail.text as NSString).range(of: "the")
        XCTAssertEqual(fromCaret.renderedRange(forSpokenRange: the, in: tail)?.location, start + 5)
    }
}
