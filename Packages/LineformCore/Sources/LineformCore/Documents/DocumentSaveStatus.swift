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
    /// Hash of the last text written per document, used for dirty detection. Kept
    /// separately from `savedTextByDocumentID` (which is capped for memory and only
    /// feeds the reload baseline) because dirty detection has no live fallback: if it
    /// were pruned, an open document would silently stop showing "Unsaved changes".
    /// This map is tiny (one Int per doc) and shares `savedAt`'s never-pruned lifetime.
    private var savedTextHashByDocumentID: [UUID: Int] = [:]
    private var savedTextUTF8CountByDocumentID: [UUID: Int] = [:]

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
        guard let savedHash = savedTextHashByDocumentID[documentID] else { return false }
        // UTF-8 length first (O(1) on native strings): this runs on every status-bar render, and
        // hashing a multi-megabyte note (embedded pictures) per keystroke cost seconds.
        if let savedLength = savedTextUTF8CountByDocumentID[documentID], savedLength != currentText.utf8.count {
            return true
        }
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
            savedTextHashByDocumentID[documentID] = text.hashValue
            savedTextUTF8CountByDocumentID[documentID] = text.utf8.count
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
            savedTextByDocumentID.removeValue(forKey: staleID)
        }
    }
}

#if DEBUG
extension DocumentSaveStatus {
    /// Isolated instance for tests so they don't mutate the shared singleton.
    static func testInstance() -> DocumentSaveStatus { DocumentSaveStatus() }
}
#endif
