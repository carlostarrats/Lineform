import XCTest
@testable import LineformCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Styled Write's line layout (iPhone): which lines are headings, and that a pass over
/// a laid-out note with sized headings settles (writes nothing the second time).
@MainActor
final class MarkdownWriteLayoutTests: XCTestCase {
    private func kinds(_ text: String) -> [String: MarkdownWriteLayout.Line] {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var result: [String: MarkdownWriteLayout.Line] = [:]
        for (range, line) in MarkdownWriteLayout.lines(in: ns, scope: all, protected: MarkdownWriteLayout.protectedRanges(in: ns)) {
            result[ns.substring(with: range).trimmingCharacters(in: .newlines)] = line
        }
        return result
    }

    func testHeadings() {
        let found = kinds("# One\n\nBody\n## Two\n   ### Three\n    #### code\n####### seven\n#tag\n#\n#　全角\n")
        XCTAssertEqual(found["# One"], .heading(1))
        XCTAssertEqual(found["## Two"], .heading(2))
        XCTAssertEqual(found["   ### Three"], .heading(3))
        XCTAssertNil(found["    #### code"], "four spaces is an indented code block")
        XCTAssertNil(found["####### seven"])
        XCTAssertNil(found["#tag"], "a hashtag is body text")
        XCTAssertNil(found["#"], "a bare # never flashes a heading while typing")
        XCTAssertNil(found["#　全角"], "a full-width space is not a heading, as in Read")
        XCTAssertNil(found["Body"])
        XCTAssertEqual(found.count, 3, "only the three headings; empty lines are the layout's job")
    }

    func testCodeBlocksAndFrontMatterAreLeftAlone() {
        let text = "---\ntitle: x\n# not\n\n---\n# Real\n\n```bash\n# comment\n\n```\n## After\n~~~\n# tilde\n~~~~\n### End\n"
        let found = kinds(text)
        XCTAssertNil(found["# not"])
        XCTAssertNil(found["# comment"])
        XCTAssertNil(found["# tilde"])
        XCTAssertEqual(found["# Real"], .heading(1))
        XCTAssertEqual(found["## After"], .heading(2))
        XCTAssertEqual(found["### End"], .heading(3))
        XCTAssertEqual(found.count, 3, "only the three real headings: \(found.keys.sorted())")
    }

    func testUnclosedFenceProtectsToTheEnd() {
        XCTAssertNil(kinds("```\n# a\n\n# b\n")["# b"])
    }

    func testCRLFAndBOM() {
        let found = kinds("\u{FEFF}# Title\r\n\r\n## Next\r\nBody\r\n")
        XCTAssertEqual(found["\u{FEFF}# Title"], .heading(1))
        XCTAssertEqual(found["## Next"], .heading(2))
    }

    func testScopeOnlyReportsLinesStartingInside() {
        let text = "# A\n\nbody\n## B\n" as NSString
        let scope = NSRange(location: 5, length: text.length - 5)
        let lines = MarkdownWriteLayout.lines(in: text, scope: scope, protected: [])
        XCTAssertEqual(lines.map(\.line), [.heading(2)])
    }

    func testFinalLineWithoutBreakAndEndOfText() {
        let ns = "body\n# Last" as NSString
        XCTAssertEqual(MarkdownWriteLayout.line(in: ns, at: ns.length, protected: [])?.line, .heading(1))
        let end = MarkdownWriteLayout.line(in: "body\n" as NSString, at: 5, protected: [])
        XCTAssertEqual(end?.range.length, 0, "the empty end of the text has no line to size")
        XCTAssertNil(end?.line)
    }

    /// The editor's per-edit check reads only near the edit: a line longer than the limit (a
    /// picture's data) is left to the pause pass, never searched.
    func testPerEditLineIsBoundedAndCodeAware() {
        let picture = String(repeating: "A", count: 10_000)
        let ns = "# Title\n![](data:image/png;base64,\(picture))\nafter\n```\n# comment\n```\n" as NSString
        let protected = MarkdownWriteLayout.protectedRanges(in: ns)
        XCTAssertEqual(MarkdownWriteLayout.line(in: ns, at: 2, protected: protected)?.line, .heading(1))
        XCTAssertNil(MarkdownWriteLayout.line(in: ns, at: 5_000, protected: protected, limit: 4096), "inside the long line")
        let after = ns.range(of: "after").location
        XCTAssertEqual(MarkdownWriteLayout.line(in: ns, at: after + 2, protected: protected)?.range,
                       NSRange(location: after, length: 6))
        let comment = ns.range(of: "# comment").location
        let inCode = MarkdownWriteLayout.line(in: ns, at: comment + 3, protected: protected)
        XCTAssertNotNil(inCode)
        XCTAssertNil(inCode?.line, "a comment in a code block stays body text")
    }

    /// A fenced sample inside the front matter is YAML, not a second block: the ranges stay apart,
    /// so an edit after the sample still grows the front matter (Fable, 2026-12-27).
    func testFenceInsideFrontMatterIsNotASeparateBlock() {
        let text = "---\nnote: |\n  ```\n  x\n  ```\n# yaml comment\n---\n# Title\n" as NSString
        let found = MarkdownWriteLayout.protectedRangesAndOpenEnd(in: text)
        let frontMatterEnd = text.range(of: "# Title").location
        XCTAssertEqual(found.ranges, [NSRange(location: 0, length: frontMatterEnd)])
        XCTAssertFalse(found.endsOpen)
        let typedAt = text.range(of: "# yaml").location
        XCTAssertEqual(MarkdownWriteLayout.shifted(found.ranges, editedRange: NSRange(location: typedAt, length: 1), changeInLength: 1),
                       [NSRange(location: 0, length: frontMatterEnd + 1)])
        let headings = MarkdownWriteLayout.lines(in: text, scope: NSRange(location: typedAt, length: text.length - typedAt),
                                                 protected: found.ranges)
        XCTAssertEqual(headings.map(\.range.location), [frontMatterEnd], "only the title after the front matter")
    }

    /// Code blocks move with an edit that touched no fence.
    func testProtectedRangesShiftWithAnEdit() {
        let ranges = [NSRange(location: 10, length: 20), NSRange(location: 50, length: 10)]
        // Two characters typed at 5, before both.
        XCTAssertEqual(MarkdownWriteLayout.shifted(ranges, editedRange: NSRange(location: 5, length: 2), changeInLength: 2),
                       [NSRange(location: 12, length: 20), NSRange(location: 52, length: 10)])
        // One typed at 15, inside the first.
        XCTAssertEqual(MarkdownWriteLayout.shifted(ranges, editedRange: NSRange(location: 15, length: 1), changeInLength: 1),
                       [NSRange(location: 10, length: 21), NSRange(location: 51, length: 10)])
        // An unclosed block runs to the end: text typed at the end joins it.
        XCTAssertEqual(MarkdownWriteLayout.shifted([NSRange(location: 10, length: 20)], editedRange: NSRange(location: 30, length: 3),
                                                   changeInLength: 3, endsOpen: true, textLength: 33),
                       [NSRange(location: 10, length: 23)])
        XCTAssertTrue(MarkdownWriteLayout.protectedRangesAndOpenEnd(in: "a\n```\ncode\n").endsOpen)
        XCTAssertFalse(MarkdownWriteLayout.protectedRangesAndOpenEnd(in: "a\n```\ncode\n```\n").endsOpen)
        XCTAssertTrue(MarkdownWriteLayout.isProtected(55, in: ranges))
        XCTAssertFalse(MarkdownWriteLayout.isProtected(30, in: ranges))
        XCTAssertFalse(MarkdownWriteLayout.isProtected(9, in: ranges))
    }

    /// Sized headings (bold, larger) settle like the base: the first
    /// typing pass after a full pass writes nothing, also for Japanese headings that fall back to
    /// other fonts, and typing into a heading settles after one pass.
    func testLaidOutPassWithLineLayoutSettles() {
        let body = String(repeating: "港に着いたとき潮は引いていて、船は泥の中に傾いていた。", count: 6)
        let text = "# 港の散歩 ☺︎\n\n\(body)\n\n## What we saw\n\n```\n# not\n```\n\n### 次回のメモ\n\n\(body)\n"
        let storage = NSTextStorage(string: text)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 393, height: CGFloat.greatestFiniteMagnitude))
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        let all = NSRange(location: 0, length: storage.length)
        MarkdownTokenStyler.apply(to: storage, profile: .original, tokenScope: all, writeLayout: true)
        layoutManager.ensureLayout(for: container)

        var edits = 0
        var rewritten: [String] = []
        let before = NSAttributedString(attributedString: storage)
        let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil) { _ in
            edits += 1
            let range = storage.editedRange
            let old = range.location + range.length <= before.length
                ? before.attributes(at: range.location, effectiveRange: nil) : [:]
            let new = storage.attributes(at: range.location, effectiveRange: nil)
            let changed = Set(old.keys.map(\.rawValue)).union(new.keys.map(\.rawValue)).filter { key in
                let k = NSAttributedString.Key(key)
                return !((old[k] as? NSObject)?.isEqual(new[k]) ?? (new[k] == nil))
            }
            let snippet = (storage.string as NSString).substring(with: range)
            rewritten.append("\(range) \(snippet.debugDescription) changed: \(changed.sorted()) old: \(old) new: \(new)")
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        // What the pass compares: the text as stored against the same text with its fallback
        // fonts undone and fixed again. A difference here is what makes it rewrite.
        let originalFont = NSAttributedString.Key("NSOriginalFont")
        let refixed = NSMutableAttributedString(attributedString: storage)
        refixed.enumerateAttribute(originalFont, in: all) { value, range, _ in
            if let value { refixed.addAttribute(.font, value: value, range: range) }
        }
        refixed.removeAttribute(originalFont, range: all)
        refixed.fixAttributes(in: all)
        var fontDiffs: [String] = []
        storage.enumerateAttribute(.font, in: all) { value, range, _ in
            var other: NSRange = NSRange(location: 0, length: 0)
            let mine = value as? PlatformFont
            let theirs = refixed.attribute(.font, at: range.location, effectiveRange: &other) as? PlatformFont
            if mine != theirs || other != range {
                fontDiffs.append("\(range) \((storage.string as NSString).substring(with: range).prefix(8).debugDescription): stored \(mine?.fontName ?? "nil") \(mine?.pointSize ?? 0) vs refixed \(theirs?.fontName ?? "nil") \(theirs?.pointSize ?? 0) \(other)")
            }
        }

        MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: all, writeLayout: true)
        XCTAssertEqual(edits, 0, "the first typing pass after a full pass rewrites nothing. Font runs that differ: \(fontDiffs.prefix(8)). Recorded original at the symbol: \(String(describing: storage.attribute(originalFont, at: 7, effectiveRange: nil)))")

        let headingSize = (storage.attribute(.font, at: 2, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 0
        XCTAssertGreaterThan(headingSize, 17)
        XCTAssertEqual(storage.attribute(.writeLine, at: 2, effectiveRange: nil) as? Int, 1)
        let comment = (storage.string as NSString).range(of: "# not")
        XCTAssertNil(storage.attribute(.writeLine, at: comment.location, effectiveRange: nil))

        let insertAt = (storage.string as NSString).range(of: "次回").location
        for typed in ["あ", "a", "漢"] {
            storage.replaceCharacters(in: NSRange(location: insertAt, length: 0), with: NSAttributedString(string: typed, attributes: MarkdownTextStyle.baseAttributes(for: .original)))
            layoutManager.ensureLayout(for: container)
            let scope = NSRange(location: 0, length: storage.length)
            edits = 0
            MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: scope, writeLayout: true)
            XCTAssertGreaterThan(edits, 0, "the typed \(typed) takes the heading size")
            layoutManager.ensureLayout(for: container)
            edits = 0
            MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: scope, writeLayout: true)
            XCTAssertEqual(edits, 0, "settles after typing \(typed)")
        }
    }

    /// Without the flag nothing changes (the Mac's Write).
    func testWithoutLineLayoutHeadingsKeepBodySize() {
        let storage = NSTextStorage(string: "# Title\n\nbody\n")
        MarkdownTokenStyler.apply(to: storage, profile: .original, tokenScope: nil)
        let font = storage.attribute(.font, at: 2, effectiveRange: nil) as? PlatformFont
        XCTAssertEqual(font?.pointSize, 17)
        XCTAssertNil(storage.attribute(.writeLine, at: 2, effectiveRange: nil))
    }

    /// An announced edit that never reached the storage can't vouch for a later, unannounced
    /// edit that reaches past the announced line: that one removed a fence, and the remembered
    /// code blocks must follow (Fable, 2026-12-27).
    func testAnnouncedEditVouchesOnlyForItsOwnLines() {
        let storage = NSMutableAttributedString(string: "```\nx\n```\n# H\n")
        let tracker = MarkdownWriteLineTracker()
        _ = tracker.protectedRanges(in: storage.string as NSString)
        // Typing at the start of "x" is announced, then refused: no storage edit.
        tracker.noteReplacing(NSRange(location: 4, length: 0), replacementLength: 1, in: storage.string as NSString)
        // A programmatic edit over the opening fence, same length change, covering that spot.
        storage.replaceCharacters(in: NSRange(location: 0, length: 5), with: "abcdef")
        tracker.storageDidProcessEditing(editedRange: NSRange(location: 0, length: 6), changeInLength: 1,
                                         textLength: storage.length, untracked: false)
        tracker.fix(storage, profile: .original, caret: 6)
        let text = storage.string as NSString
        XCTAssertEqual(tracker.protectedRanges(in: text), MarkdownWriteLayout.protectedRanges(in: text))
    }

    /// The AI review overlays restyle whole only when a decision's lines start like a fence or
    /// `---` (old lines in the old text, new lines in the new), never for a table's `|---|` row.
    func testTouchedLinesChangeBlocksReadsLineStartsOnly() {
        func changes(_ old: String, _ new: String) -> Bool {
            let o = old as NSString, n = new as NSString
            var prefix = 0
            while prefix < min(o.length, n.length), o.character(at: prefix) == n.character(at: prefix) { prefix += 1 }
            var suffix = 0
            while suffix < min(o.length, n.length) - prefix,
                  o.character(at: o.length - 1 - suffix) == n.character(at: n.length - 1 - suffix) { suffix += 1 }
            return MarkdownWriteLineTracker.touchedLinesChangeBlocks(o, in: NSRange(location: prefix, length: o.length - prefix - suffix))
                || MarkdownWriteLineTracker.touchedLinesChangeBlocks(n, in: NSRange(location: prefix, length: n.length - prefix - suffix))
        }
        XCTAssertTrue(changes("text\n``\n# H\n", "text\n```\n# H\n"), "two backticks to three")
        XCTAssertTrue(changes("a\n--\n# H\n", "a\n---\n# H\n"), "-- to ---")
        XCTAssertTrue(changes("```js\nx\n```\n# H\n", "````js\nx\n```\n# H\n"), "a longer fence")
        XCTAssertTrue(changes("a\n```\nx\n", "a ```\nx\n"), "a join pulls the fence line in")
        XCTAssertFalse(changes("| a | b |\n|---|---|\n| 1 | 2 |\n", "| a | b |\n|---|:--|\n| 1 | 2 |\n"), "a table row")
        XCTAssertFalse(changes("Wait --- then go.\n# H\n", "Wait --- then stop.\n# H\n"), "a dash in prose")
        XCTAssertFalse(changes("Use ```code``` here.\n", "Use ```code``` there.\n"), "inline backticks")
    }
}
