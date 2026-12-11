import AppKit
import SwiftUI

/// Lets the editor own an untitled tab's save panel while the coordinators retain the native
/// NSDocument save callback ordering. Returning false falls back to `NSDocument.save`.
typealias DocumentSaveOverride = (
    _ document: NSDocument,
    _ completion: @escaping (_ didSave: Bool) -> Void
) -> Bool

typealias TabDocumentSaveOverride = (
    _ tabID: UUID,
    _ document: NSDocument,
    _ completion: @escaping (_ didSave: Bool) -> Void
) -> Bool

/// One save of an `NSDocument` — through the editor's override when it takes the save (an
/// untitled tab's own panel), otherwise `NSDocument.save(withDelegate:…)` — reporting the result
/// once. The three coordinators below are this step plus a policy for what follows.
///
/// `completion` runs INSIDE AppKit's save callback, while its save serialization activity is
/// still active: closing a window, repointing the document or starting another save there
/// re-enters that activity and deadlocks the main thread. Whatever follows a save hops the main
/// queue first (each coordinator does). The step keeps itself alive until the callback comes.
@MainActor
final class DocumentSaveStep: NSObject {
    private var completion: ((_ document: NSDocument, _ didSave: Bool) -> Void)?
    private var retainedSelf: DocumentSaveStep?

    private init(completion: @escaping (_ document: NSDocument, _ didSave: Bool) -> Void) {
        self.completion = completion
        super.init()
    }

    static func start(
        _ document: NSDocument,
        saveOverride: DocumentSaveOverride?,
        completion: @escaping (_ document: NSDocument, _ didSave: Bool) -> Void
    ) {
        let step = DocumentSaveStep(completion: completion)
        step.retainedSelf = step
        if let saveOverride,
           saveOverride(document, { [weak document] didSave in
               guard let document else { return }
               step.finish(document, didSave: didSave)
           }) {
            return
        }
        document.save(
            withDelegate: step,
            didSave: #selector(document(_:didSave:contextInfo:)),
            contextInfo: nil
        )
    }

    @objc private func document(_ document: NSDocument, didSave: Bool, contextInfo: UnsafeMutableRawPointer?) {
        finish(document, didSave: didSave)
    }

    private func finish(_ document: NSDocument, didSave: Bool) {
        let callback = completion
        completion = nil
        retainedSelf = nil
        callback?(document, didSave)
    }
}

/// Coordinates a single Save-and-Close-Tab operation. Created for a specific tab and
/// window document, it triggers the save (or Save As for untitled documents) and closes
/// the tab only after the save succeeds. If the user cancels the save panel, the tab
/// stays open.
@MainActor
final class SaveAndCloseCoordinator {
    private let targetID: UUID
    private let tabStore: EditorTabStore
    private let closeSavedTab: (UUID) -> Void
    private let didSaveSource: () -> Void
    private let document: NSDocument
    private let saveOverride: DocumentSaveOverride?
    /// Cleared when the save chain ends, so the view can drop its reference. Without it this
    /// coordinator — and the `NSDocument` and `EditorTabStore` it holds STRONGLY — stayed alive
    /// in the view's `@State` until the next Save-and-Close, keeping a closed tab's document
    /// from ever deallocating.
    private var onFinish: (() -> Void)?

    init(
        targetID: UUID,
        tabStore: EditorTabStore,
        document: NSDocument,
        saveOverride: DocumentSaveOverride? = nil,
        closeSavedTab: @escaping (UUID) -> Void,
        didSaveSource: @escaping () -> Void = {},
        onFinish: (() -> Void)? = nil
    ) {
        self.targetID = targetID
        self.tabStore = tabStore
        self.document = document
        self.saveOverride = saveOverride
        self.closeSavedTab = closeSavedTab
        self.didSaveSource = didSaveSource
        self.onFinish = onFinish
    }

    func start() {
        DocumentSaveStep.start(document, saveOverride: saveOverride) { [self] document, didSave in
            // A cancelled save panel leaves the tab open — and still ends the chain, so the
            // coordinator is released rather than lingering for a callback that will never come.
            guard didSave else {
                finish()
                return
            }
            didSaveSource()
            // Closing synchronously waits on AppKit's still-active save activity and deadlocks
            // (`DocumentSaveStep`). Let it unwind, then use the container's ordinary close path,
            // which retains the final tab until DocumentGroup dismisses the scene and activates a
            // sibling for other closes.
            let savedURL = document.fileURL
            DispatchQueue.main.async { [self] in
                defer { finish() }
                tabStore.updateFileURL(savedURL, forTabID: targetID)
                closeSavedTab(targetID)
            }
        }
    }

    private func finish() {
        let callback = onFinish
        onFinish = nil
        callback?()
    }
}

/// Saves a queue of tabs (each made the window's backing document in turn) before closing the
/// window. Used when the user chooses "Save All" in the close-window confirmation so unsaved
/// non-active tabs are written rather than discarded. If the user cancels a save panel (an
/// untitled tab), the loop stops and the window stays open — nothing is lost.
@MainActor
final class SaveTabsBeforeCloseCoordinator {
    private var remaining: [UUID]
    /// Makes the tab the window's active/backing document and returns it (nil if unavailable).
    private let activateTab: (UUID) -> NSDocument?
    /// Records where a just-saved tab now lives. Required for a tab that was UNTITLED at save
    /// time: the save panel gives its `NSDocument` a fileURL, but the chain immediately activates
    /// the next tab, which overwrites `backingDocument.fileURL` before the view's async
    /// `currentFileURL` write-back can run. Without this the store keeps `fileURL == nil`, so the
    /// tab still counts as unsaved (re-prompting the close alert and opening a second save panel
    /// that writes a duplicate copy) and stays detached from its file for the rest of the session.
    private let didSaveTab: (UUID, URL?) -> Void
    private let didSaveSource: () -> Void
    private let saveOverride: TabDocumentSaveOverride?
    private weak var window: NSWindow?
    /// Retains self for the async save chain; cleared when the chain finishes or aborts.
    private var onFinish: (() -> Void)?

    init(
        tabIDs: [UUID],
        activateTab: @escaping (UUID) -> NSDocument?,
        didSaveTab: @escaping (UUID, URL?) -> Void,
        didSaveSource: @escaping () -> Void = {},
        saveOverride: TabDocumentSaveOverride? = nil,
        window: NSWindow?,
        onFinish: @escaping () -> Void
    ) {
        self.remaining = tabIDs
        self.activateTab = activateTab
        self.didSaveTab = didSaveTab
        self.didSaveSource = didSaveSource
        self.saveOverride = saveOverride
        self.window = window
        self.onFinish = onFinish
    }

    func start() { saveNext() }

    private func saveNext() {
        guard let nextID = remaining.first else {
            // Everything saved — closing now re-runs windowShouldClose, which finds no unsaved
            // tabs and lets the window close normally.
            window?.performClose(nil)
            finish()
            return
        }
        remaining.removeFirst()
        guard let document = activateTab(nextID) else {
            saveNext()
            return
        }
        let override: DocumentSaveOverride? = saveOverride.map { tabOverride in
            { document, completion in tabOverride(nextID, document, completion) }
        }
        DocumentSaveStep.start(document, saveOverride: override) { [self] document, didSave in
            guard didSave else {
                // User cancelled a save panel — abort the close and leave the window open.
                finish()
                return
            }
            didSaveSource()
            // Before activating the next tab, which clobbers `backingDocument.fileURL`.
            didSaveTab(nextID, document.fileURL)
            // Repointing/saving the same window document or closing its window from inside this
            // callback re-enters AppKit's still-active save serialization activity and can deadlock.
            DispatchQueue.main.async { [self] in saveNext() }
        }
    }

    private func finish() {
        let callback = onFinish
        onFinish = nil
        callback?()
    }
}

/// Saves the window's document and, only on success, runs a continuation. Used by the sidebar
/// switch prompt: the save may present a panel (an untitled tab), so the thing that happens
/// "after saving" cannot be sequenced synchronously. A cancelled panel runs nothing.
@MainActor
final class SaveThenContinueCoordinator {
    private let document: NSDocument
    private let onSaved: () -> Void
    private let didSaveSource: () -> Void
    private let saveOverride: DocumentSaveOverride?
    /// Cleared when the chain ends so the view can drop its reference — this object holds the
    /// NSDocument strongly, the same leak `SaveAndCloseCoordinator` documents.
    private var onFinish: (() -> Void)?

    init(
        document: NSDocument,
        saveOverride: DocumentSaveOverride? = nil,
        onSaved: @escaping () -> Void,
        didSaveSource: @escaping () -> Void = {},
        onFinish: (() -> Void)? = nil
    ) {
        self.document = document
        self.saveOverride = saveOverride
        self.onSaved = onSaved
        self.didSaveSource = didSaveSource
        self.onFinish = onFinish
    }

    func start() {
        DocumentSaveStep.start(document, saveOverride: saveOverride) { [self] _, didSave in
            guard didSave else {
                finish()
                return
            }
            didSaveSource()
            // The continuation may repoint this same NSDocument to a different file: unwind
            // AppKit's save activity first.
            DispatchQueue.main.async { [self] in
                onSaved()
                finish()
            }
        }
    }

    private func finish() {
        let callback = onFinish
        onFinish = nil
        callback?()
    }
}

/// The save flow a window is running (`EditorContainerView.activeSaveFlow`). Holding the
/// coordinator keeps it alive until its `onFinish` clears the flow.
@MainActor
enum ActiveSaveFlow {
    case switching(SaveThenContinueCoordinator)
    case closingTab(SaveAndCloseCoordinator)
    case savingAll(SaveTabsBeforeCloseCoordinator)

    /// True when no flow runs. Otherwise beeps and returns false: the request is refused and
    /// nothing changes (the tab stays open, the window stays open, the sidebar stays put).
    static func mayStart(_ active: ActiveSaveFlow?, beep: () -> Void = { NSSound.beep() }) -> Bool {
        guard active != nil else { return true }
        beep()
        return false
    }
}
