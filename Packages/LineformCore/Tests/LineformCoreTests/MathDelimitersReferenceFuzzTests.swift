import Foundation
import XCTest
@testable import LineformCore

/// An independent check on `MathDelimiters.inlineSpans`, the one detector every math consumer
/// reads. Until 2026-12-11 the Quick Look appex kept a hand-written copy of it, and a seeded fuzz
/// asserting the two agreed was the only check written by someone other than the detector's
/// author. The appex now calls the detector itself, so that copy lives on here, as a test oracle:
/// a second implementation of the pandoc `$` rules, escape-pair stepping and the backslash prose
/// rule, compared over a corpus and a seeded fuzz. If they disagree, one of them is wrong.
final class MathDelimitersReferenceFuzzTests: XCTestCase {
    func testTheDetectorAgreesWithTheReferenceOnACorpus() {
        let lines = [
            #"costs $5 to $10"#, #"$$x$$ and $$y$$"#, #"$x$ \$y$ $$z$$"#, #"$ x$ and $x $"#, "$$", "$$$$",
            #"see \(note\) here"#, #"\(x^2\) and \[y\]"#, #"\[a\) mixed\]"#, #"$a*b*c$"#, #"\\(x\)"#,
            "price $5, tax $1.50", #"$x$5"#, "👍🏽 $é$ ab", "",
        ]
        for line in lines {
            XCTAssertEqual(detector(line), ReferenceMathScanner.mathRanges(in: line), line)
        }
    }

    /// Seeded fuzz over every character the detectors branch on, `$` included.
    func testTheDetectorAgreesWithTheReferenceUnderFuzz() {
        let alphabet = ["\\", "\\", "$", "$", "(", ")", "[", "]", "x", "note", " ", "^", "5", "é", "👍🏽", "ab"]
        var state: UInt64 = 0x2026_1112
        func next() -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state >> 33)
        }
        for _ in 0..<5000 {
            let line = (0..<(next() % 24)).map { _ in alphabet[next() % alphabet.count] }.joined()
            let spans = detector(line)
            XCTAssertEqual(spans, ReferenceMathScanner.mathRanges(in: line), line)
            XCTAssertEqual(MathBlockFence.singleLineBlock(line) != nil,
                           ReferenceMathScanner.isSingleLineMathBlock(line.trimmingCharacters(in: .whitespaces)), line)
            // Properties that hold whatever the rules: in order, inside the line, never overlapping.
            var end = 0
            for span in spans {
                XCTAssertGreaterThanOrEqual(span.range.location, end, line)
                end = NSMaxRange(span.range)
            }
            XCTAssertLessThanOrEqual(end, (line as NSString).length, line)
        }
    }

    private func detector(_ line: String) -> [ReferenceMathScanner.MathRange] {
        MathDelimiters.inlineSpans(in: line).map { .init(range: $0.range, isDisplay: $0.style == .display) }
    }
}

/// The Quick Look appex's former hand-written detector (removed from the appex 2026-12-11), kept
/// verbatim as a test oracle. Change it only when the rules change on purpose, never to make a
/// failing comparison pass.
private enum ReferenceMathScanner {
    struct MathRange: Equatable {
        let range: NSRange
        let isDisplay: Bool
    }

    static func mathRanges(in line: String) -> [MathRange] {
        let chars = Array(line)
        let n = chars.count
        var utf16At: [Int] = [0]
        for c in chars { utf16At.append(utf16At.last! + c.utf16.count) }
        func range(_ start: Int, _ endExclusive: Int) -> NSRange {
            NSRange(location: utf16At[start], length: utf16At[endExclusive] - utf16At[start])
        }

        var spans: [MathRange] = []
        var noInlineCloser = false, noDisplayCloser = false, noParenCloser = false, noBracketCloser = false
        var i = 0
        while i < n {
            let c = chars[i]
            if c == "\\", i + 1 < n {
                let next = chars[i + 1]
                if next == "(" || next == "[" {
                    let isParen = next == "("
                    if !(isParen ? noParenCloser : noBracketCloser) {
                        if let close = backslashClose(chars, from: i + 2, closing: isParen ? ")" : "]") {
                            if contentIsMath(chars[(i + 2)..<close]) {
                                spans.append(MathRange(range: range(i, close + 2), isDisplay: !isParen))
                                i = close + 2
                                continue
                            }
                        } else if isParen {
                            noParenCloser = true
                        } else {
                            noBracketCloser = true
                        }
                    }
                }
                i += 2
                continue
            }
            if c == "$" {
                if i + 1 < n, chars[i + 1] == "$" {
                    if !noDisplayCloser, let close = displayClose(chars, from: i + 2) {
                        spans.append(MathRange(range: range(i, close + 2), isDisplay: true))
                        i = close + 2
                        continue
                    }
                    noDisplayCloser = true
                    i += 2
                    continue
                } else if !noInlineCloser, let close = inlineClose(chars, openAt: i) {
                    spans.append(MathRange(range: range(i, close + 1), isDisplay: false))
                    i = close + 1
                    continue
                } else if !noInlineCloser, i + 1 < n, !chars[i + 1].isWhitespace {
                    noInlineCloser = true
                }
            }
            i += 1
        }
        return spans
    }

    static func inlineClose(_ chars: [Character], openAt open: Int) -> Int? {
        let next = open + 1
        guard next < chars.count, !chars[next].isWhitespace else { return nil }
        var j = next
        while j < chars.count {
            if chars[j] == "\\", j + 1 < chars.count { j += 2; continue }
            if chars[j] == "$" {
                let followedByDigit = j + 1 < chars.count && chars[j + 1].isNumber
                if !chars[j - 1].isWhitespace && !followedByDigit { return j }
            }
            j += 1
        }
        return nil
    }

    static func displayClose(_ chars: [Character], from start: Int) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "\\" { j += 2; continue }
            if chars[j] == "$", chars[j + 1] == "$" { return j > start ? j : nil }
            j += 1
        }
        return nil
    }

    static func backslashClose(_ chars: [Character], from start: Int, closing: Character) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "\\" {
                if chars[j + 1] == closing { return j }
                j += 2
                continue
            }
            j += 1
        }
        return nil
    }

    /// Mirror of `MathDelimiters.backslashContentIsMath`: math unless the content reads as prose.
    static func contentIsMath(_ content: ArraySlice<Character>) -> Bool {
        let trimmed = String(content).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains(where: { "\\^_{}=".contains($0) }) { return true }
        var run = 0
        for c in trimmed {
            run = c.isLetter ? run + 1 : 0
            if run >= 3 { return false }
        }
        return true
    }

    static func isSingleLineMathBlock(_ trimmed: String) -> Bool {
        let spans = mathRanges(in: trimmed)
        return spans.count == 1 && spans[0].isDisplay
            && spans[0].range == NSRange(location: 0, length: (trimmed as NSString).length)
    }
}
