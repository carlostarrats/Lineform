import XCTest
@testable import LineformCore

/// The read-aloud map: the spoken words never change, and every spoken run points at the source
/// line it came from, in document coordinates, on LF, CRLF and BOM files and from a Write start.
final class SpokenTextMapTests: XCTestCase {
    private static let corpus = """
    # Heading **one**

    A paragraph with a [link](https://example.com) and `code`.

    > quoted line
    > second quote

    - first item
    - [x] done item

    | Name | Count |
    | --- | --- |
    | apples | 3 |

    ```swift
    let skipped = true
    ```

    $$x^2$$

    ![Alt text](photo.png)

    中文的段落。
    """

    func testEverySegmentPointsAtItsSourceLine() {
        for text in [Self.corpus, Self.corpus.replacingOccurrences(of: "\n", with: "\r\n"), "\u{FEFF}" + Self.corpus] {
            let map = SpeechTextExtractor.mapped(from: text)
            XCTAssertEqual(map.text, SpeechTextExtractor.spokenText(from: text))
            XCTAssertFalse(map.segments.isEmpty)
            let source = text as NSString
            let spoken = map.text as NSString
            for segment in map.segments {
                let sourceLine = source.substring(with: segment.sourceRange)
                let words = spoken.substring(with: segment.spokenRange)
                // Every spoken word of the run is on its source line.
                for word in words.components(separatedBy: CharacterSet.alphanumerics.inverted) where !word.isEmpty {
                    XCTAssertTrue(sourceLine.contains(word), "\(word.debugDescription) not in \(sourceLine.debugDescription)")
                }
                XCTAssertFalse(sourceLine.contains("let skipped"), "code was mapped")
            }
            // Runs are in order and never overlap.
            for (previous, next) in zip(map.segments, map.segments.dropFirst()) {
                XCTAssertLessThanOrEqual(NSMaxRange(previous.spokenRange), next.spokenRange.location)
            }
        }
    }

    func testBinarySearchFindsEachSegmentAndNothingBetween() {
        let map = SpeechTextExtractor.mapped(from: Self.corpus)
        for segment in map.segments {
            XCTAssertEqual(map.segment(containing: segment.spokenRange.location), segment)
            XCTAssertEqual(map.segment(containing: NSMaxRange(segment.spokenRange) - 1), segment)
        }
        // The "\n" between two runs belongs to neither.
        if let first = map.segments.first {
            XCTAssertNil(map.segment(containing: NSMaxRange(first.spokenRange)))
        }
        XCTAssertNil(map.segment(containing: (map.text as NSString).length + 5))
    }

    func testAWriteStartMapsThroughItsBaseOffset() {
        let text = "Before the caret.\nAfter the caret, here.\n"
        let start = (text as NSString).range(of: "After").location
        let map = SpeechTextExtractor.mapped(from: text, range: NSRange(location: start, length: (text as NSString).length - start))
        XCTAssertEqual(map.baseOffset, start)
        XCTAssertEqual(map.text, "After the caret, here.")
        let segment = try? XCTUnwrap(map.segments.first)
        XCTAssertEqual(segment.map { (text as NSString).substring(with: $0.sourceRange) }, "After the caret, here.")
    }
}
