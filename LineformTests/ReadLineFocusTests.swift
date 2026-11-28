import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// Mac Line focus draws only in Read, washes all but whole lines, and ↓ moves the page by one line.
@MainActor
final class ReadLineFocusTests: XCTestCase {
    func testBandWashAndStep() throws {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        scrollView.hasVerticalScroller = true
        let view = MarkdownPreviewTextView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        scrollView.documentView = view
        var profile = ReadingProfile.original
        profile.lineFocus = .one
        let text = (0..<80).map { "Line \($0) of the document." }.joined(separator: "\n\n")
        view.apply(text: text, profile: profile)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.sizeToFit()

        view.updateLineFocus()
        XCTAssertNil(view.lineFocusOverlay, "Split's preview draws no band")
        view.isReadMode = true
        let overlay = try XCTUnwrap(view.lineFocusOverlay)
        XCTAssertFalse(overlay.isHidden)
        XCTAssertEqual(overlay.washRects.count, 2, "above and below the band")
        let gap = overlay.washRects[1].minY - overlay.washRects[0].maxY
        let firstLine = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: 0, layoutManager: view.layoutManager!))
        XCTAssertEqual(gap, firstLine.height, accuracy: 0.5, "the band is one whole line")

        let before = scrollView.contentView.bounds.minY
        XCTAssertTrue(view.stepLineFocus(by: 1))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5)) // the move animates unless Reduce Motion
        XCTAssertGreaterThan(scrollView.contentView.bounds.minY, before, "↓ moved the page")

        profile.lineFocus = .off
        view.apply(text: text, profile: profile)
        XCTAssertTrue(overlay.isHidden)
        XCTAssertFalse(view.stepLineFocus(by: 1), "off: the key does its usual job")
    }
}

/// The Mac word highlight: the spoken word lands on its own word in Read, never in Split's
/// preview, and stale text stops it.
@MainActor
final class ReadSpokenWordTests: XCTestCase {
    final class WordFake: SpeechSynthesizing {
        var onFinish: (() -> Void)?
        var onPause: (() -> Void)?
        var onContinue: (() -> Void)?
        var onWillSpeak: ((NSRange) -> Void)?
        var isSpeaking = false
        var isPaused = false
        func speak(_ text: String, languageCode: String?) { isSpeaking = true }
        func pause() {}
        func continueSpeaking() {}
        func stop() { isSpeaking = false }
    }

    func testTheSpokenWordIsHighlightedInReadOnly() throws {
        let text = "The cat sat.\n\nThe cat ran."
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let view = MarkdownPreviewTextView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        scrollView.documentView = view
        var profile = ReadingProfile.original
        profile.wordHighlightEnabled = true
        view.apply(text: text, profile: profile)
        let fake = WordFake()
        let controller = SpeechController(synthesizer: fake)
        view.speechController = controller
        let map = SpeechTextExtractor.mapped(from: text)
        controller.startSpeaking(map, documentText: text)

        let spoken = map.text as NSString
        let secondCat = spoken.range(of: "cat", options: [], range: NSRange(location: 6, length: spoken.length - 6))
        fake.onWillSpeak?(spoken.range(of: "cat"))
        view.updateSpokenWord()
        XCTAssertNil(view.spokenWord.wordRange, "Split's preview draws no highlight")

        view.isReadMode = true
        fake.onWillSpeak?(spoken.range(of: "cat"))
        view.updateSpokenWord()
        fake.onWillSpeak?(secondCat)
        view.updateSpokenWord()
        let shown = try XCTUnwrap(view.spokenWord.wordRange)
        let rendered = view.string as NSString
        XCTAssertEqual(rendered.substring(with: shown), "cat")
        XCTAssertGreaterThan(shown.location, rendered.range(of: "ran").location - 6, "the second cat, in order")
        XCTAssertFalse(view.spokenWord.lines.isEmpty, "drawn on the highlighter")

        view.apply(text: text + " Edited.", profile: profile)
        fake.onWillSpeak?(secondCat)
        view.updateSpokenWord()
        XCTAssertNil(view.spokenWord.wordRange, "stale text stops highlighting")
    }

    /// Dyslexia draws the band; Listening draws the band and the word, and the band follows the
    /// voice to a line far down the page.
    func testPresetsDrawTheBandAndListeningFollowsTheVoice() throws {
        // The Accessibility group in panel order: Low vision, Dyslexia, Listening.
        func preset(_ name: String) throws -> ReadingProfile {
            let order = ["Low vision", "Dyslexia", "Listening"]
            let presets = ReadingPreset.accessibility
            XCTAssertEqual(presets.count, order.count)
            return presets[try XCTUnwrap(order.firstIndex(of: name))].profile
        }
        XCTAssertEqual(try preset("Dyslexia").lineFocus, .one)
        // The highlight is on by default in every profile (2026-11-28).
        XCTAssertTrue(try preset("Dyslexia").wordHighlightEnabled)
        let listening = try preset("Listening")
        XCTAssertEqual(listening.lineFocus, .one)
        XCTAssertTrue(listening.wordHighlightEnabled)

        let text = (0..<80).map { "Line \($0) of the document." }.joined(separator: "\n\n")
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let view = MarkdownPreviewTextView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        scrollView.documentView = view
        view.isReadMode = true
        view.apply(text: text, profile: listening)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.sizeToFit()
        view.updateLineFocus()
        XCTAssertFalse(try XCTUnwrap(view.lineFocusOverlay).isHidden, "Listening draws the band")

        let fake = WordFake()
        let controller = SpeechController(synthesizer: fake)
        view.speechController = controller
        let map = SpeechTextExtractor.mapped(from: text)
        controller.startSpeaking(map, documentText: text)
        let target = (map.text as NSString).range(of: "40")
        fake.onWillSpeak?(target)
        view.updateSpokenWord()
        XCTAssertNotNil(view.spokenWord.wordRange, "before the move")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let shown = try XCTUnwrap(view.spokenWord.wordRange)
        XCTAssertEqual((view.string as NSString).substring(with: shown), "40")
        let line = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: shown.location, layoutManager: view.layoutManager!))
        let bandTop = scrollView.contentView.bounds.minY + view.lineFocusBandTop - view.textContainerOrigin.y
        XCTAssertEqual(bandTop, line.minY, accuracy: 0.5, "the band followed the voice")
    }
}
