import SwiftUI
import LineformCore

struct DebouncedMarkdownPreviewView: View {
    let text: String
    let profile: ReadingProfile
    var onCheckboxToggle: (NSRange) -> Void = { _ in }
    var onImageReconnect: (NSRange) -> Void = { _ in }
    var onVisibleTopRangeChanged: ((NSRange) -> Void)?
    var splitScrollSynchronizer: SplitScrollSynchronizer?
    /// The open document's containing folder, used to resolve relative local image paths.
    var documentDirectory: URL?
    /// One-shot scroll request (in SOURCE coordinates), forwarded to the underlying preview.
    @Binding var requestedScrollToTopRange: NSRange?
    /// Read (true) or Split's preview (false).
    var isReadMode = false
    /// Read only: the window's read-aloud, for the word highlight.
    var speechController: SpeechController?
    /// The document's change marks, and whether they show (not in History mode).
    var changeMarks: DocumentChangeMarks? = nil
    var showsChangeMarks = true
    @State private var previewText = ""
    @State private var pendingUpdate: DispatchWorkItem?

    var body: some View {
        MarkdownPreviewViewRepresentable(
            text: resolvedPreviewText,
            profile: profile,
            onCheckboxToggle: onCheckboxToggle,
            onImageReconnect: onImageReconnect,
            onVisibleTopRangeChanged: onVisibleTopRangeChanged,
            documentDirectory: documentDirectory,
            requestedScrollToTopRange: $requestedScrollToTopRange,
            splitScrollSynchronizer: splitScrollSynchronizer,
            isReadMode: isReadMode,
            speechController: speechController,
            changeMarks: changeMarks,
            liveText: text,
            showsChangeMarks: showsChangeMarks
        )
        .accessibilityLabel("Markdown read view")
            .onAppear {
                previewText = text
            }
            .onChange(of: text) { _, newValue in
                pendingUpdate?.cancel()
                let workItem = DispatchWorkItem {
                    previewText = newValue
                }
                pendingUpdate = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
            }
            .onDisappear {
                pendingUpdate?.cancel()
            }
    }

    private var resolvedPreviewText: String {
        previewText.isEmpty && !text.isEmpty ? text : previewText
    }
}
