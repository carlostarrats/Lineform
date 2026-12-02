import Foundation
import LineformCore

/// The keyboard at launch (owner, 2026-12-02): opening Lineform onto the blank page is opening it
/// to write, so the caret is in the page and the keyboard is up without a tap. Only that launch:
/// a document reopened after iOS ended the app, a file opened from Files, a widget or Shortcuts,
/// or a scene restored into Read or Preview comes up as before, with the whole page to read.
///
/// Owed once per launch and decided once. It waits behind anything that holds the screen at
/// launch (What's New, an announcement, an open in flight) and is dropped the moment the launch
/// stops being a blank page in Write: nothing brings it back later in the session. First run
/// never owes it: Start Writing still lands on the page without the keyboard (owner, 2026-11-24).
enum LaunchKeyboard {
    enum Decision: Equatable {
        /// Something holds the screen, or the launch restore has not finished: ask again.
        case wait
        /// Put the caret in the page now.
        case raise
        /// This launch is not a blank page in Write (any more): never raise it.
        case drop
    }

    /// What the page looks like at the moment of asking.
    struct Page: Equatable {
        /// The launch restore has run, so a reopened document is in by now.
        var isPrepared = false
        var isSceneActive = false
        var hasFile = false
        var hasText = false
        var mode: EditorDisplayMode = .write
        /// An open or an iCloud download is in flight, or one just failed.
        var isOpening = false
        /// The word menu, the Styling sheet or History mode took the screen.
        var hasLeftThePage = false
        /// What's New is owed or up, or an announcement sheet is up.
        var isShowingPrompt = false
        /// The keyboard is already up (the writer tapped first).
        var isKeyboardUp = false
    }

    /// Whether this launch owes the keyboard at all: a real launch that does not show first run.
    static func isOwed(isRunningUnderTests: Bool, showsFirstRun: Bool) -> Bool {
        !isRunningUnderTests && !showsFirstRun
    }

    static func decide(_ page: Page) -> Decision {
        if page.hasFile || page.hasText || page.mode != .write || page.hasLeftThePage || page.isKeyboardUp {
            return .drop
        }
        if !page.isPrepared || !page.isSceneActive || page.isOpening || page.isShowingPrompt {
            return .wait
        }
        return .raise
    }
}
