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
                // The read happens off the main actor; a file over the cap is read only up to it.
                let file = try await Task.detached(priority: .userInitiated) {
                    try QuickLookPreviewText.load(at: url)
                }.value
                let attributedString = file.isTruncated
                    ? QuickLookPreviewText.plain(file.text)
                    : QuickLookMarkdownRenderer.render(file.text)
                textView.textStorage?.setAttributedString(attributedString)
                handler(nil)
            } catch {
                handler(error)
            }
        }
    }
}

// QuickLookMarkdownRenderer moved to QuickLookMarkdownRenderer.swift (AppKit-only, so it also
// compiles into LineformTests). This file keeps the QuickLookUI-dependent view controller.
