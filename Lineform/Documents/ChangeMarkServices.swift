import AppKit
import LineformCore
import os
import Observation

/// The app's change-mark records (`ChangeMarkRecords`: the per-device last-seen records, the synced
/// save/seen fingerprints and the dot scanner), made on FIRST USE, never at launch: the first
/// document seen with a file, the first write, or the Files tab on screen.
///
/// Home is `NSHomeDirectory()` (the app container), so the records sit beside History in
/// Application Support. The iCloud key-value store is used only in Release (which alone carries its
/// entitlement) and never under XCTest; Debug and tests keep the fingerprints in memory (with the
/// local mirror). The first make also flushes the latest records when the app resigns active or
/// quits.
enum MacChangeMarks {
    /// Release, and not a test run.
    static var syncsWithICloud: Bool {
        #if DEBUG
        return false
        #else
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        #endif
    }

    private static let lock = OSAllocatedUnfairLock<ChangeMarkRecords?>(initialState: nil)

    /// The app's one set of records, made on first use.
    static var records: ChangeMarkRecords {
        lock.withLock { state in
            if let state { return state }
            let made = ChangeMarkRecords.live(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                                              syncsWithICloud: syncsWithICloud)
            state = made
            for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                    made.flushNow()
                }
            }
            return made
        }
    }

    /// The records if something already made them (a flush with nothing recorded does nothing).
    static var existing: ChangeMarkRecords? { lock.withLock { $0 } }

    /// Lineform wrote `text` (its exact bytes: the codec is one-to-one) into `url`.
    static func noteWrite(_ text: String, to url: URL?) {
        guard let url else { return }
        records.noteWrite(MarkdownFileCodec.encode(text), to: url)
    }

    /// The writer saw `text` as the content of `url` (open, applied reload, close).
    static func noteSeen(_ text: String, at url: URL?) {
        guard let url else { return }
        records.noteSeen(text, at: url)
    }
}

/// Told when a document's marks changed, so it redraws them.
@MainActor
protocol ChangeMarksDisplaying: AnyObject {
    func changeMarksDidChange()
}

/// One open document's marks (change-marks spec §2.2, §2.6): the orange runs a reload changed and
/// the lighter AI ink, as ranges in the text of UTF-16 length `textLength`. Never in the text
/// storage's string, never saved, never in undo. Kept per document by `ChangeMarksStore`, so a
/// tab switch keeps them and closing the tab loses them.
///
/// - **Typing shifts them** (`applyEdit`, from `LineformTextView.shouldChangeText`): typed text is
///   never orange, an edit inside an AI word drops that word.
/// - **A reload** replaces them with the diff's (`EditorContainerView.applyReload`).
/// - **Any other change of length** (a write no editor reported) clears them: a mark is dropped,
///   never drawn on the wrong text.
/// Observable (as the iPhone's), so the AI drawer's change navigator follows the marks.
@MainActor
@Observable
final class DocumentChangeMarks {
    private(set) var changed = TextMarks()
    private(set) var ai = AIAuthorshipMarks()
    /// The UTF-16 length of the text the marks describe.
    @ObservationIgnored private(set) var textLength = 0
    /// Bumped by every reload, so a diff that finishes after a newer one is dropped.
    @ObservationIgnored private(set) var reloadGeneration = 0
    /// The editor and the Read/Split preview showing these marks.
    @ObservationIgnored weak var editor: (any ChangeMarksDisplaying)?
    @ObservationIgnored weak var preview: (any ChangeMarksDisplaying)?

    var isEmpty: Bool { changed.isEmpty && ai.isEmpty }

    /// The marks for a text of `length`, or none when the text is not the one they describe.
    func marks(forTextLength length: Int) -> (changed: TextMarks, ai: TextMarks) {
        guard length == textLength else { return (TextMarks(), TextMarks()) }
        return (changed, ai.marks)
    }

    /// A reload started: no marks until its diff arrives; returns the generation to hand back.
    func beginReload(textLength length: Int) -> Int {
        reloadGeneration += 1
        clear(textLength: length)
        return reloadGeneration
    }

    func clear(textLength length: Int) {
        textLength = length
        guard !isEmpty else { return }
        changed = TextMarks()
        ai = AIAuthorshipMarks()
        notify()
    }

    /// A reload's diff, for the text of `length`. Dropped when a newer reload started.
    func set(changed newChanged: TextMarks, ai newAI: TextMarks, textLength length: Int, generation: Int) {
        guard generation == reloadGeneration else { return }
        textLength = length
        changed = newChanged.clamped(toLength: length)
        ai = AIAuthorshipMarks(newAI.clamped(toLength: length))
        notify()
    }

    /// An AI accept landed: `ranges` (in the text after it, of `length`) are AI ink now.
    func addAI(_ ranges: TextMarks, textLength length: Int) {
        if length != textLength { clear(textLength: length) }
        var marks = ai
        for range in ranges.clamped(toLength: length).ranges { marks.add(range) }
        guard marks != ai else { return }
        ai = marks
        notify()
    }

    /// The writer's edit: `editedRange` (in the text before it) replaced by `replacementLength`
    /// units, giving `newText`.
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
        let aiChanged = newAI != ai
        changed = newChanged
        ai = newAI
        // The editor redraws the lines it edits itself; the preview re-maps on its next render.
        if aiChanged { editor?.changeMarksDidChange() }
        preview?.changeMarksDidChange()
    }

    private func notify() {
        editor?.changeMarksDidChange()
        preview?.changeMarksDidChange()
    }

    /// `editedRange` replaced by `replacement`, trimmed to the span that really changed: NSTextView
    /// sends formatting, Find & Replace and whole-text commands as ONE document-spanning edit, and
    /// untrimmed that would wipe every mark (the same trim History uses).
    static func minimalEdit(in editedRange: NSRange, replacement: String, of text: NSString) -> (range: NSRange, replacementLength: Int) {
        let new = replacement as NSString
        guard editedRange.length > 0, new.length > 0, NSMaxRange(editedRange) <= text.length else {
            return (editedRange, new.length)
        }
        var prefix = 0
        let shorter = min(editedRange.length, new.length)
        while prefix < shorter, text.character(at: editedRange.location + prefix) == new.character(at: prefix) { prefix += 1 }
        var suffix = 0
        let maxSuffix = shorter - prefix
        while suffix < maxSuffix,
              text.character(at: NSMaxRange(editedRange) - 1 - suffix) == new.character(at: new.length - 1 - suffix) {
            suffix += 1
        }
        // Never split a surrogate pair at either cut.
        func cutsAPair(_ string: NSString, at index: Int) -> Bool {
            index > 0 && index < string.length && UTF16.isTrailSurrogate(string.character(at: index))
        }
        while prefix > 0, cutsAPair(new, at: prefix) || cutsAPair(text, at: editedRange.location + prefix) {
            prefix -= 1
        }
        while suffix > 0, cutsAPair(new, at: new.length - suffix) || cutsAPair(text, at: NSMaxRange(editedRange) - suffix) {
            suffix -= 1
        }
        return (NSRange(location: editedRange.location + prefix, length: editedRange.length - prefix - suffix),
                new.length - prefix - suffix)
    }
}

/// One window's change marks, one `DocumentChangeMarks` per open document (keyed by the
/// document's id, so the Files sidebar swapping a tab to another file starts clean). Marks for a
/// document whose tab closed are dropped.
@MainActor
final class ChangeMarksStore {
    private var byDocument: [UUID: DocumentChangeMarks] = [:]

    func marks(for documentID: UUID) -> DocumentChangeMarks {
        if let existing = byDocument[documentID] { return existing }
        let made = DocumentChangeMarks()
        byDocument[documentID] = made
        return made
    }

    /// Keeps only the marks of `liveDocumentIDs` (the open tabs).
    func retain(_ liveDocumentIDs: Set<UUID>) {
        guard byDocument.keys.contains(where: { !liveDocumentIDs.contains($0) }) else { return }
        byDocument = byDocument.filter { liveDocumentIDs.contains($0.key) }
    }
}
