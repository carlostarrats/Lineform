import UIKit
import XCTest

/// Captures the screen back to back through the transitions the owner checks by eye on a real
/// iPhone: the word menu opening with the keyboard up, Files, ← to the words, and Write ↔ Read.
/// It asserts nothing: the screenshots come back in the result bundle and are measured frame by
/// frame on the Mac (a jump or a flash shows as a frame that moves or changes colour, then moves
/// back). Runs only on a device and only when asked
/// (`TEST_RUNNER_LINEFORM_DEVICE_CAPTURE=1`), so no test plan runs it by accident.
@MainActor
final class PhoneTransitionCaptureUITests: XCTestCase {
    func testCaptureTransitions() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("A device capture")
        #else
        guard ProcessInfo.processInfo.environment["LINEFORM_DEVICE_CAPTURE"] == "1" else {
            throw XCTSkip("Asked for only")
        }
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += ["-LineformiOSFirstRunCompleted.v1", "YES"]
        app.launchArguments += ["-Lineform.settings.checksForAnnouncements", "NO"]
        app.launch()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        if app.buttons["Not now"].waitForExistence(timeout: 2) { app.buttons["Not now"].tap() }

        // A long note of its own, so the runs never touch the writer's notes.
        open(app, "Files")
        let existing = app.staticTexts["Device check"].firstMatch
        if existing.waitForExistence(timeout: 3) {
            // The note an earlier run made: opened again, never a new one.
            existing.tap()
            Thread.sleep(forTimeInterval: 1.5)
        } else {
            let add = app.buttons["files.add.device"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5), "Files' + never showed")
            add.tap()
            // Where the camera works, + is a Document / Scan pop-up.
            let document = app.buttons["Document"].firstMatch
            if document.waitForExistence(timeout: 2) { document.tap() }
            Thread.sleep(forTimeInterval: 1.5)
            editor.tap()
            Thread.sleep(forTimeInterval: 1)
            var text = "# Device check\n\n"
            for i in 1...12 {
                text += "## Section \(i)\n\nParagraph \(i), long enough to wrap across a few lines on a phone so the page has to keep its place.\n\n- item \(i)\n\n"
            }
            editor.typeText(text)
            Thread.sleep(forTimeInterval: 2)
        }

        for round in 1...3 {
            // The page scrolled into the middle, the keyboard up.
            editor.swipeUp(); editor.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
            editor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            Thread.sleep(forTimeInterval: 1.2)
            capture("r\(round)-1-menu-open") { app.buttons["Menu"].firstMatch.tap() }
            capture("r\(round)-2-files") { app.buttons["Files"].firstMatch.tap() }
            // The ← at the bottom left, by its place (a hidden Esc button shares its label).
            capture("r\(round)-3-back") { app.coordinate(withNormalizedOffset: CGVector(dx: 0.107, dy: 0.91)).tap() }
            closeMenu(app)
            Thread.sleep(forTimeInterval: 1)
            capture("r\(round)-4-read") { app.buttons["Read"].firstMatch.tap() }
            capture("r\(round)-5-write") { app.buttons["Write"].firstMatch.tap() }
        }
        #endif
    }

    private func open(_ app: XCUIApplication, _ section: String) {
        app.buttons["Menu"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons[section].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// The page strip on the right closes the menu (a hidden Esc button shares its label).
    private func closeMenu(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// Screenshots back to back from just before `action` until well after it settles.
    private func capture(_ name: String, _ action: () -> Void) {
        let burst = ScreenBurst()
        burst.start()
        Thread.sleep(forTimeInterval: 0.25)
        action()
        Thread.sleep(forTimeInterval: 1.4)
        let shots = burst.stop()
        for (index, shot) in shots.enumerated() {
            let attachment = XCTAttachment(screenshot: shot.image)
            attachment.name = String(format: "%@-%03d-%05d", name, index, Int(shot.time * 1000))
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

/// Takes screenshots on a background thread while the test thread taps (a tap waits for the app
/// to settle, so screenshots taken after it would miss the move).
private final class ScreenBurst: @unchecked Sendable {
    private let lock = NSLock()
    private var running = false
    private var shots: [(time: TimeInterval, image: XCUIScreenshot)] = []
    private let done = DispatchSemaphore(value: 0)

    func start() {
        running = true
        let start = Date()
        Thread.detachNewThread { [self] in
            while isRunning {
                let image = XCUIScreen.main.screenshot()
                lock.lock(); shots.append((Date().timeIntervalSince(start), image)); lock.unlock()
            }
            done.signal()
        }
    }

    private var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }

    func stop() -> [(time: TimeInterval, image: XCUIScreenshot)] {
        lock.lock(); running = false; lock.unlock()
        done.wait()
        lock.lock(); defer { lock.unlock() }
        return shots
    }
}
