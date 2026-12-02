import Combine
import Foundation

@MainActor
public final class DocumentSaveStatus: ObservableObject {
    public static let shared = DocumentSaveStatus()

    public enum SaveKind: Equatable { case manual, autosave }

    public struct SaveEvent: Equatable {
        public let documentID: UUID
        public let kind: SaveKind
        let sequence: Int
    }

    @Published private var savedAtByDocumentID: [UUID: Date] = [:]
    private var savedTextByDocumentID: [UUID: String] = [:]
    /// Hash of the last text written, for a document whose saved text was pruned
    /// (`pruneSavedTexts`): dirty detection has no live fallback, so without it an open
    /// document would silently stop showing "Unsaved changes". Made when the text is pruned,
    /// never at a save: hashing the text on the main thread at every autosave cost 12–15 ms at
    /// 280K characters. While the saved text is kept, `isDirty` compares against it directly.
    private var savedTextHashByDocumentID: [UUID: Int] = [:]
    /// UTF-16 length of the last text written: a constant-time read on the text view's own
    /// string, which is what a document holds after its first keystroke.
    private var savedTextLengthByDocumentID: [UUID: Int] = [:]

    /// A transient signal published for each real write so the status bar can flash
    /// a green "Saved"/"Autosaved" confirmation. Distinct `sequence` per event so
    /// `.onChange` fires even for repeated kinds.
    @Published public private(set) var lastSaveEvent: SaveEvent?
    /// Set when the user invokes Save / Save As, cleared when consumed by a write or
    /// invalidated by an edit (see `noteUserEdit`). A one-shot flag rather than a timed
    /// window so it survives a slow `NSSavePanel` interaction (Save As, first save of an
    /// untitled doc) without misclassifying the resulting write as an autosave.
    private var pendingManualSave = false
    private var writeSequence = 0
    private init() {}

    public func savedAt(for documentID: UUID) -> Date? {
        savedAtByDocumentID[documentID]
    }

    /// True when the live text differs from the last text written to disk. Untitled
    /// documents (no recorded save) are never "dirty" — their state is shown as
    /// "Not saved yet" instead.
    public func isDirty(documentID: UUID, currentText: String) -> Bool {
        guard savedAtByDocumentID[documentID] != nil else { return false }
        // Length first: this runs on every status-bar and tab-bar render, and hashing a
        // multi-megabyte note (embedded pictures) per keystroke cost seconds.
        if let savedLength = savedTextLengthByDocumentID[documentID],
           savedLength != (currentText as NSString).length {
            return true
        }
        // Then the saved text itself. A clean document holds the very string that was saved, so
        // this answers at once; the hash it replaced walked the whole text on every render of a
        // clean document (each clean tab, on every keystroke in another).
        if let saved = savedTextByDocumentID[documentID] {
            return !TextIdentity.same(saved, currentText)
        }
        guard let savedHash = savedTextHashByDocumentID[documentID] else { return false }
        return savedHash != currentText.hashValue
    }

    /// Records that the user just invoked Save / Save As, so the next real write is
    /// attributed to the user ("Saved") rather than an autosave ("Autosaved").
    public func noteManualSaveIntent() {
        pendingManualSave = true
    }

    /// Called when the user edits the document. A pending manual-save intent that has
    /// not yet produced a write is cleared, because the next write will be an autosave
    /// of this new edit — not the earlier ⌘S/Save As. (During a modal save panel the
    /// document can't be edited, so a legitimate panel save keeps its intent.)
    public func noteUserEdit() {
        pendingManualSave = false
    }

    private func consumeManualSaveIntent() -> Bool {
        let manual = pendingManualSave
        pendingManualSave = false
        return manual
    }

    /// Called from the document write path for a real save. Updates the saved
    /// date/text baseline and publishes a classified event for the status flash.
    public func recordWrite(documentID: UUID, text: String) {
        let manual = consumeManualSaveIntent()
        markSaved(documentID: documentID, at: Date(), text: text)
        writeSequence += 1
        lastSaveEvent = SaveEvent(documentID: documentID, kind: manual ? .manual : .autosave, sequence: writeSequence)
    }

    /// The exact text that was written by the save this `savedAt` describes. The live reload
    /// baseline uses this instead of the live document text, which may already contain
    /// keystrokes typed after the save snapshot was taken.
    public func savedText(for documentID: UUID) -> String? {
        savedTextByDocumentID[documentID]
    }

    public func markSaved(documentID: UUID, at date: Date = Date(), text: String? = nil) {
        if let text {
            savedTextByDocumentID[documentID] = text
            savedTextHashByDocumentID[documentID] = nil
            savedTextLengthByDocumentID[documentID] = (text as NSString).length
        }
        savedAtByDocumentID[documentID] = date
        pruneSavedTexts(keeping: documentID)
    }

    /// Saved texts are full document contents; don't retain them for every document ever
    /// touched in the session. Keep the most recently saved few — enough for every open
    /// window in normal use — and let a fallback (the live text) cover the rest.
    private func pruneSavedTexts(keeping documentID: UUID) {
        let cap = 8
        guard savedTextByDocumentID.count > cap else { return }
        let byAge = savedTextByDocumentID.keys.sorted {
            (savedAtByDocumentID[$0] ?? .distantPast) < (savedAtByDocumentID[$1] ?? .distantPast)
        }
        for staleID in byAge where staleID != documentID {
            guard savedTextByDocumentID.count > cap else { break }
            // Dirty detection outlives the text: its hash stands in from here on.
            if let stale = savedTextByDocumentID.removeValue(forKey: staleID) {
                savedTextHashByDocumentID[staleID] = stale.hashValue
            }
        }
    }
}

#if DEBUG
extension DocumentSaveStatus {
    /// Isolated instance for tests so they don't mutate the shared singleton.
    static func testInstance() -> DocumentSaveStatus { DocumentSaveStatus() }
}
#endif
