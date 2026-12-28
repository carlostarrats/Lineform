import LineformCore
import UIKit

/// Keeps the reading position across a Write / Read / Preview switch, the Mac's
/// `onChange(of: displayMode)` rule (`EditorContainerView.swift`): the source location at the top
/// of the surface being left is recorded at the switch, and one runloop tick later, once the new
/// surface is made and sized, and only if the switch is still the current one, the new surface
/// scrolls it to the top. Write re-asserts it for a few ticks
/// (`LineformTextView.scrollCharacterRangeToTopPersistently`); Read waits for its render.
///
/// In Preview the editor is the writing surface and owns the position: entering Preview scrolls
/// the editor and, while the panes are linked, Preview follows it (`SplitScrollJumpPlan`).
///
/// It also moves the keyboard focus with the mode: Read takes first responder (so a shake or ⌘Z
/// reaches the document's undo for a checkbox or a Reconnect) and the editor gives it up. A burst
/// of switches that ends back in Write gives the editor its focus back when it had it at the
/// first switch, and a scene restored straight into Read gives Read the focus.
@MainActor
final class ModePositionKeeper {
    weak var editor: LineformTextView? {
        didSet { if editor !== oldValue { applyAwaitedRestore() } }
    }
    weak var reader: LineformReadView? {
        didSet {
            guard reader !== oldValue else { return }
            // Made by a switch into Read: hidden until the kept place lands, so it never shows
            // the note's start first.
            if let reader, currentMode == .read, pendingTarget != nil || awaitedRestore?.target != nil {
                reader.hideUntilPositioned()
            }
            focusAdoptedReaderIfNeeded()
            applyAwaitedRestore()
        }
    }
    /// Whether Preview's panes are linked (`LinkedScroll.isLinked`); nil reads as linked.
    var isPreviewLinked: () -> Bool = { true }

    /// The mode the last switch went to.
    private(set) var currentMode: EditorDisplayMode = .write
    /// A target recorded by a switch whose restore has not run yet. A second switch in the same
    /// tick keeps it: the surface it would read from has not been laid out yet.
    private(set) var pendingTarget: Int?
    private var generation = 0
    /// A restore whose tick came before SwiftUI made the new surface; it runs when the surface
    /// registers (`editor`, `reader`), if its switch is still the current one.
    private var awaitedRestore: (target: Int?, mode: EditorDisplayMode, generation: Int)?
    /// Whether the editor had the focus at the first switch of the burst being restored.
    private var editorHadFocus = false
    /// Set from a burst's first switch until its tick runs.
    private var isInBurst = false
    /// Read was adopted (a restored scene) and has not taken the focus yet.
    private var readerAwaitsAdoptedFocus = false
    /// The selection carried across a Write ↔ Read switch, in source coordinates (owner,
    /// 2026-11-28): Write's shows in Read, and Read's comes back to Write.
    private(set) var keptSelection: NSRange?
    /// Told when a kept selection is back in Write, so its selection row rises.
    var onSelectionRestored: (() -> Void)?

    /// The mode shown when the screen appears (a restored scene, a test); no restore. Read takes
    /// the focus, now or once its view registers, so a shake undoes there.
    func adopt(_ mode: EditorDisplayMode) {
        currentMode = mode
        readerAwaitsAdoptedFocus = mode == .read
        focusAdoptedReaderIfNeeded()
    }

    private func focusAdoptedReaderIfNeeded() {
        guard readerAwaitsAdoptedFocus, currentMode == .read, let reader else { return }
        readerAwaitsAdoptedFocus = false
        reader.takeFocusWhenInWindow()
    }

    /// The source location at the top of the surface the reader is looking at in `mode`.
    func topSourceLocation(in mode: EditorDisplayMode) -> Int? {
        switch mode {
        case .write, .split:
            editor?.topVisibleSourceLocation()
        case .read:
            reader?.sourceLocationAtTopOfViewport()
        }
    }

    /// Call as the mode changes from `old` to `new`, before the views update.
    func switchMode(from old: EditorDisplayMode, to new: EditorDisplayMode) {
        guard old != new else { return }
        if !isInBurst {
            // The first switch of a burst (switches inside one tick): remember who had the focus.
            isInBurst = true
            editorHadFocus = editor?.isFirstResponder ?? false
        }
        readerAwaitsAdoptedFocus = false
        // Read's focus request is Read's alone: leaving it drops one still waiting for a window.
        if new != .read { reader?.cancelPendingFocus() }
        // A page showing its very top stays at its very top in the new mode (the name and the
        // first line where they were): restoring "the top paragraph" instead put that paragraph
        // under the mode control and the page jumped up (owner review 4).
        let target = pendingTarget ?? (isAtPageTop(old) ? Self.pageTop : topSourceLocation(in: old))
        pendingTarget = target
        currentMode = new
        generation += 1
        let switchGeneration = generation
        if old != .read, new == .read {
            let range = editor?.selectedRange ?? NSRange(location: 0, length: 0)
            keptSelection = range.length > 0 ? range : nil
        } else if old == .read, new != .read {
            keptSelection = reader?.sourceSelection ?? keptSelection
        }
        if new == .read { editor?.resignFirstResponder() }
        awaitedRestore = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, switchGeneration == self.generation, self.currentMode == new else { return }
            self.isInBurst = false
            self.pendingTarget = nil
            self.awaitedRestore = (target, new, switchGeneration)
            self.applyAwaitedRestore()
        }
    }

    /// Runs the awaited restore once every surface `mode` shows is there.
    private func applyAwaitedRestore() {
        guard let awaited = awaitedRestore else { return }
        guard awaited.generation == generation, awaited.mode == currentMode else {
            awaitedRestore = nil
            return
        }
        switch awaited.mode {
        case .write: guard editor != nil else { return }
        case .read: guard reader != nil else { return }
        case .split: guard editor != nil, reader != nil else { return }
        }
        awaitedRestore = nil
        if awaited.mode == .read {
            reader?.takeFocusWhenInWindow()
            if let kept = keptSelection { reader?.showSourceSelection(kept) }
        }
        if awaited.mode == .write, let editor {
            let kept = keptSelection.flatMap { NSMaxRange($0) <= editor.textStorage.length ? $0 : nil }
            if (editorHadFocus || kept != nil), !editor.isFirstResponder { editor.becomeFirstResponder() }
            if let kept {
                editor.selectedRange = kept
                onSelectionRestored?()
            }
            keptSelection = nil
        }
        editorHadFocus = false
        if let target = awaited.target { restore(target, in: awaited.mode) }
    }

    /// The restore target meaning "the page's very top", not a source location.
    static let pageTop = -1

    /// Whether the surface `mode` shows (the editor for Write and Preview) is scrolled to its top.
    private func isAtPageTop(_ mode: EditorDisplayMode) -> Bool {
        let view: UIScrollView? = mode == .read ? reader : editor
        guard let view else { return false }
        return view.contentOffset.y <= -view.adjustedContentInset.top + 1
    }

    /// A jump (Outline, Search): as `restore`, but in Read with Line focus on the line lands in
    /// the band, not above it in the wash.
    func jump(to location: Int, in mode: EditorDisplayMode) {
        guard mode == .read, location != Self.pageTop else { return restore(location, in: mode) }
        reader?.scrollSourceLocationToTop(max(0, location), intoLineFocus: true)
    }

    /// Scrolls the surfaces of `mode` so `location` is at the top (`pageTop`: the page's top).
    func restore(_ location: Int, in mode: EditorDisplayMode) {
        if location == Self.pageTop {
            switch mode {
            case .write: editor?.scrollToPageTopPersistently()
            case .read: reader?.scrollSourceLocationToTop(Self.pageTop)
            case .split:
                editor?.scrollToPageTopPersistently()
                if isPreviewLinked() { reader?.scrollSourceLocationToTop(Self.pageTop) }
            }
            return
        }
        let range = NSRange(location: max(0, location), length: 0)
        switch mode {
        case .write:
            editor?.scrollCharacterRangeToTopPersistently(range)
        case .read:
            reader?.scrollSourceLocationToTop(range.location)
        case .split:
            let plan = SplitScrollJumpPlan(range: range, isLinked: isPreviewLinked())
            editor?.scrollCharacterRangeToTopPersistently(plan.editorRange)
            if let preview = plan.previewRange {
                reader?.scrollSourceLocationToTop(preview.location)
            }
        }
    }
}
