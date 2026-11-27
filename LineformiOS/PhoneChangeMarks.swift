import Foundation
import LineformCore
import Observation
import os

/// The app's change-mark records (`ChangeMarkRecords`: the per-device last-seen records, the synced
/// save/seen fingerprints and the dot scanner), made on FIRST USE, never at launch: the first
/// document opened with a file, the first write, or Files on screen.
///
/// Home is History's (`PhoneHistoryController.makeLiveStore`'s `NSHomeDirectory()`), so the records
/// sit beside History in the app container's Application Support. The iCloud key-value store is
/// used only in Release (which alone carries its entitlement) and never under XCTest; Debug and
/// tests keep the fingerprints in memory (with the local mirror).
enum PhoneChangeMarks {
    /// Release, and not a test run.
    static var syncsWithICloud: Bool {
        #if DEBUG
        return false
        #else
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        #endif
    }

    /// The app's one set of records.
    static let shared = LazyChangeMarkRecords {
        ChangeMarkRecords.live(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                               syncsWithICloud: syncsWithICloud)
    }
}

/// `ChangeMarkRecords`, made by `make` the first time `records` is read. `existing` never makes
/// them (a background flush with nothing recorded does nothing).
final class LazyChangeMarkRecords: @unchecked Sendable {
    private let make: @Sendable () -> ChangeMarkRecords
    private let lock = OSAllocatedUnfairLock<ChangeMarkRecords?>(initialState: nil)

    init(_ make: @escaping @Sendable () -> ChangeMarkRecords) {
        self.make = make
    }

    /// Tests: records that already exist.
    init(_ records: ChangeMarkRecords) {
        self.make = { records }
        lock.withLock { $0 = records }
    }

    var records: ChangeMarkRecords {
        lock.withLock { state in
            if let state { return state }
            let made = make()
            state = made
            return made
        }
    }

    /// The records if something already made them.
    var existing: ChangeMarkRecords? { lock.withLock { $0 } }
}

/// Told when the open document's marks changed, so it redraws them (the editor).
@MainActor
protocol ChangeMarksDisplaying: AnyObject {
    func changeMarksDidChange()
}

/// The open document's marks (change-marks spec §2.2, §2.6): the orange runs a reload changed and
/// the lighter AI ink, as ranges in the text of UTF-16 length `textLength`. Owned by
/// `OpenDocument`; never in the text, never saved, never in undo.
///
/// - **Typing shifts them** (`applyEdit`, from the editor's storage hook): typed text is never
///   orange, an edit inside an AI word drops that word.
/// - **A reload** replaces them with the diff's (`OpenDocument.applyExternalChange`); **a swap**
///   (another file, New Document) clears them.
/// - **Any other change of length** (an edit no editor reported) clears them: a mark is dropped,
///   never put on the wrong text.
@MainActor
@Observable
final class DocumentChangeMarks {
    /// The orange runs: text changed outside Lineform while the file was open.
    private(set) var changed = TextMarks()
    /// The lighter ink: text accepted from an AI suggestion.
    private(set) var ai = AIAuthorshipMarks()
    /// The UTF-16 length of the text the marks describe.
    @ObservationIgnored private(set) var textLength = 0
    /// The editor showing them, told about each change.
    @ObservationIgnored weak var display: (any ChangeMarksDisplaying)?

    var isEmpty: Bool { changed.isEmpty && ai.isEmpty }

    /// The marks for a text of `length`: what the drawing uses, never past the text's end, and
    /// none when the text is not the one the marks describe.
    func marks(forTextLength length: Int) -> (changed: TextMarks, ai: TextMarks) {
        guard length == textLength else { return (TextMarks(), TextMarks()) }
        return (changed, ai.marks)
    }

    /// No marks, for a text of `length` (a swap, a reload before its diff arrives, an edit no
    /// editor reported).
    func clear(textLength length: Int) {
        textLength = length
        guard !isEmpty else { return }
        changed = TextMarks()
        ai = AIAuthorshipMarks()
        display?.changeMarksDidChange()
    }

    /// A reload's diff arrived for the text of `length`.
    func set(changed newChanged: TextMarks, ai newAI: TextMarks, textLength length: Int) {
        textLength = length
        let clamped = newChanged.clamped(toLength: length)
        let clampedAI = AIAuthorshipMarks(newAI.clamped(toLength: length))
        guard clamped != changed || clampedAI != ai else { return }
        changed = clamped
        ai = clampedAI
        display?.changeMarksDidChange()
    }

    /// An AI accept landed: `ranges` (in the text after it, of `length`) are AI ink now.
    func addAI(_ ranges: TextMarks, textLength length: Int) {
        guard length == textLength else {
            // The text moved on in a way the marks did not follow: start over from this text.
            clear(textLength: length)
            return addAI(ranges, textLength: length)
        }
        var marks = ai
        for range in ranges.clamped(toLength: length).ranges { marks.add(range) }
        guard marks != ai else { return }
        ai = marks
        display?.changeMarksDidChange()
    }

    /// The writer's edit: `editedRange` (in the text before it) replaced by `replacementLength`
    /// units, giving `newText`. Marks before the edit stay, marks after it shift, typed text is
    /// never marked, and an edit in an AI word drops that word.
    func applyEdit(in editedRange: NSRange, replacementLength: Int, newText: NSString) {
        let delta = replacementLength - editedRange.length
        guard textLength + delta == newText.length, NSMaxRange(editedRange) <= textLength else {
            clear(textLength: newText.length)
            return
        }
        textLength = newText.length
        guard !isEmpty else { return }
        let newChanged = changed.applyingEdit(in: editedRange, replacementLength: replacementLength)
        var newAI = ai
        newAI.applyEdit(in: editedRange, replacementLength: replacementLength, newText: newText)
        if newChanged != changed { changed = newChanged }
        if newAI != ai { ai = newAI }
    }
}
