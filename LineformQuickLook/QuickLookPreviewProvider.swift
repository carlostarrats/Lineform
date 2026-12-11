import AppKit
import QuickLookUI

@MainActor
@preconcurrency
class PreviewViewController: NSViewController, QLPreviewingController {
    private var textView: NSTextView!

    override func loadView() {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false

        textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .textColor
        textView.font = NSFont.systemFont(ofSize: 17)
        textView.textContainerInset = NSSize(width: 40, height: 40)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0

        scrollView.documentView = textView
        self.view = scrollView
    }

    nonisolated func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping @Sendable (Error?) -> Void) {
        Task { @MainActor in
            do {
                // Read and render off the main actor (`QuickLookPreviewText` caps both); only
                // installing the result happens here.
                let preview = try await Task.detached(priority: .userInitiated) {
                    RenderedPreview(string: QuickLookPreviewText.render(try QuickLookPreviewText.load(at: url)))
                }.value
                textView.textStorage?.setAttributedString(preview.string)
                handler(nil)
            } catch {
                handler(error)
            }
        }
    }
}

// QuickLookMarkdownRenderer moved to QuickLookMarkdownRenderer.swift (AppKit-only, so it also
// compiles into LineformTests). This file keeps the QuickLookUI-dependent view controller.

/// A finished, never-mutated attributed string handed from the render task to the main actor.
private struct RenderedPreview: @unchecked Sendable {
    let string: NSAttributedString
}
