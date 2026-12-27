import AppKit
import XCTest
@testable import Lineform
@testable import LineformCore

/// "Before" numbers for the styled Write change on the Mac
/// (`docs/research/2026-12-26-styled-write-plan.md`): open, keystrokes, turning a line into a
/// heading and a font-size restyle, over the worst-case notes, in a real window. Prints one
/// `[perf] styled-write` line per fixture; recorded in `docs/notes/styled-write-speed-baseline.md`,
/// never asserted (the machine is shared). Hosted plan only: it needs a real window.
@MainActor
final class StyledWriteSpeedHostedTests: XCTestCase {
    func testStyledWriteBaselineCorpus() { measureStyledWrite(0) }
    func testStyledWriteBaselineHeadingDense() { measureStyledWrite(1) }
    func testStyledWriteBaselineChinese() { measureStyledWrite(2) }
    func testStyledWriteBaselineJapanese() { measureStyledWrite(3) }
    func testStyledWriteBaselineCRLFBOM() { measureStyledWrite(4) }

    private func measureStyledWrite(_ fixture: Int) {
        let profile = ReadingProfile.original
        do {
            let (name, text) = StyledWriteFixtures.all(corpus: Self.corpus())[fixture]
            let typed = StyledWriteFixtures.typedCharacter(for: name)
            let length = (text as NSString).length

            var open: [TimeInterval] = []
            for _ in 0..<3 {
                var rig: Rig?
                open.append(Self.time { rig = Rig(profile: profile, text: text) })
                rig?.close()
            }

            let rig = Rig(profile: profile, text: text)
            rig.moveCaret(to: length)

            var body: [TimeInterval] = []
            for _ in 0..<10 { body.append(Self.time { rig.type(typed) }) }

            rig.moveCaret(to: StyledWriteFixtures.lastHeadingEnd(in: rig.editor.string))
            var inHeading: [TimeInterval] = []
            for _ in 0..<10 { inHeading.append(Self.time { rig.type(typed) }) }

            var makeHeading: [TimeInterval] = []
            for _ in 0..<5 {
                rig.moveCaret(to: StyledWriteFixtures.lastBodyLineStart(in: rig.editor.string))
                makeHeading.append(Self.time { rig.type("## ") })
            }

            var restyle: [TimeInterval] = []
            var sized = profile
            for step in 0..<3 {
                sized.fontSize = step.isMultiple(of: 2) ? 18 : 17
                restyle.append(Self.time {
                    rig.editor.applyTypography(sized)
                    rig.editor.refreshMarkdownHighlighting()
                    rig.settle()
                })
            }
            rig.close()

            let ms = { (values: [TimeInterval]) in values.isEmpty ? 0 : Self.median(values) * 1000 }
            print(String(format: "[perf] styled-write mac %@ (%d KB): open %.1f ms · keystroke body %.2f ms · keystroke in heading %.2f ms · type \"## \" %.2f ms · font-size restyle %.1f ms",
                         name, length / 1024, ms(open), ms(body), ms(inHeading), ms(makeHeading), ms(restyle)))
        }
    }

    /// An editor as the app builds it (`MarkdownTextViewRepresentable.makeNSView`), in a window.
    @MainActor
    final class Rig {
        let window: NSWindow
        let editor = LineformTextView()

        /// Built in `makeNSView`'s order: text, typography, highlight, then into the scroll view.
        init(profile: ReadingProfile, text: String = "") {
            let frame = NSRect(x: 0, y: 0, width: 1100, height: 800)
            let scrollView = LineformEditorScrollView(frame: frame)
            scrollView.contentView = LineformEditorClipView()
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.drawsBackground = false
            editor.string = text
            editor.applyTypography(profile)
            editor.refreshMarkdownHighlighting()
            scrollView.documentView = editor
            editor.updateScrollBoundsObservation()
            window = NSWindow(contentRect: frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = scrollView
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(editor)
            settle()
        }

        /// What a frame costs: layout of what's on screen, then drawing it.
        func settle() {
            window.contentView?.layoutSubtreeIfNeeded()
            if let layoutManager = editor.layoutManager, let container = editor.textContainer {
                layoutManager.ensureLayout(forBoundingRect: editor.visibleRect, in: container)
            }
            window.displayIfNeeded()
        }

        func moveCaret(to location: Int) {
            editor.setSelectedRange(NSRange(location: location, length: 0))
            editor.scrollRangeToVisible(editor.selectedRange())
            settle()
        }

        /// A keystroke as the editor takes it, then the typing-pause token pass and a frame.
        func type(_ characters: String) {
            editor.insertText(characters, replacementRange: editor.selectedRange())
            editor.refreshMarkdownHighlightingAfterTypingDelay()
            settle()
        }

        func close() { window.close() }
    }

    /// About 1 MB of Markdown, the same shape as the iPhone's `StylingPerformanceTests.largeDocument()`.
    static func corpus() -> String {
        var parts: [String] = ["---", "title: Large Fixture", "---", ""]
        var index = 0
        var size = 0
        while size < 1_024 * 1_024 {
            index += 1
            let block: [String]
            switch index % 12 {
            case 0: block = ["```swift", "let isRichText = false", "func doThing() {}", "```", ""]
            case 3: block = ["- a bullet about calm writing", "- another bullet with *emphasis*", "1. a numbered step", ""]
            case 5: block = ["$$", "a = b", "$$", ""]
            case 7: block = ["See [the docs](/Users/qa/notes/file-\(index).md) and `NSTextView`.", ""]
            case 8: block = ["> A quoted line that runs long enough to wrap on a phone screen at the default size.", ""]
            case 9: block = ["## Section \(index)", ""]
            default: block = ["the quick brown fox jumps over the lazy dog writing calm markdown, and then a little more prose so the paragraph wraps", ""]
            }
            parts += block
            size += block.reduce(0) { $0 + $1.utf16.count + 1 }
        }
        return parts.joined(separator: "\n")
    }

    static func time(_ body: () -> Void) -> TimeInterval {
        let start = DispatchTime.now().uptimeNanoseconds
        body()
        return TimeInterval(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
    }

    static func median(_ values: [TimeInterval]) -> TimeInterval {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}

/// Worst-case notes for the styled Write speed gate. Shared shape on Mac and iPhone (each test
/// target keeps its own copy; neither links a test-support module).
enum StyledWriteFixtures {
    static let target = 1_024 * 1_024

    static func all(corpus: String) -> [(String, String)] {
        [("corpus", corpus), ("heading-dense", headingDense()), ("chinese", cjk(chinese)),
         ("japanese", cjk(japanese)), ("crlf-bom", "\u{FEFF}" + corpus.replacingOccurrences(of: "\n", with: "\r\n"))]
    }

    /// Every other line a heading, levels 1 to 6 in turn.
    static func headingDense() -> String {
        var parts: [String] = []
        var size = 0
        var index = 0
        while size < target {
            index += 1
            let line = String(repeating: "#", count: index % 6 + 1) + " Heading \(index) about the harbour survey"
            let body = "The tide came in slowly and the water rose by a hand's width every ten minutes."
            parts += [line, body]
            size += line.utf16.count + body.utf16.count + 2
        }
        return parts.joined(separator: "\n")
    }

    static let chinese = "满潮之前，我们沿着东边的码头走了一遍，把每一个护舷的磨损情况都记了下来。船坞闸门的漏水比预想的少。"
    static let japanese = "満潮の前に東の岸壁を歩き、防舷材の傷み具合を一つずつ記録した。乾ドックの門扉からの漏水は、思ったより少なかった。"

    /// About 1 MB (UTF-16) of CJK prose, a heading every ten paragraphs.
    static func cjk(_ sentence: String) -> String {
        var parts: [String] = ["---", "title: CJK Fixture", "---", ""]
        var size = 0
        var index = 0
        while size < target {
            index += 1
            let block = index % 10 == 0 ? ["## 第\(index)節", ""] : [sentence + sentence, ""]
            parts += block
            size += block.reduce(0) { $0 + $1.utf16.count + 1 }
        }
        return parts.joined(separator: "\n")
    }

    /// What a writer of each note types: a kana or hanzi in the CJK notes (a fallback-font
    /// character), a letter elsewhere.
    static func typedCharacter(for fixture: String) -> String {
        switch fixture {
        case "japanese": return "あ"
        case "chinese": return "字"
        default: return "a"
        }
    }

    /// The end of the last heading line's text (where a caret typing in a heading sits).
    static func lastHeadingEnd(in text: String) -> Int {
        let ns = text as NSString
        var location = ns.length
        while location > 0 {
            let line = ns.lineRange(for: NSRange(location: location - 1, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: .newlines)
            if content.hasPrefix("#") { return line.location + (content as NSString).length }
            location = line.location
        }
        return ns.length
    }

    /// The start of the last plain prose line (where typing "## " turns it into a heading).
    static func lastBodyLineStart(in text: String) -> Int {
        let ns = text as NSString
        var location = ns.length
        while location > 0 {
            let line = ns.lineRange(for: NSRange(location: location - 1, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: CharacterSet.newlines.union(["\u{FEFF}"]))
            if let first = content.first, first.isLetter { return line.location }
            location = line.location
        }
        return 0
    }
}
