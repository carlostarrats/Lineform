import LineformCore
import UIKit

/// A note whose embedded images add up to `LargeEmbeddedImages.threshold` (mockup
/// `Lineform-mobile/docs/mockups/large-pictures-notice.html`, owner-approved 2026-11-30):
///
/// - While it opens, "Loading images…" in a small pill: `MarkdownEditor` empties the page, shows
///   the pill and puts the text in on a later turn, so the pill is on screen before the long
///   layout blocks the main thread.
/// - Once it is open, the system alert "Load this note faster?" offers Convert to Linked Images.
///   Not Now is remembered for that note (`LargeImagesDecline`). An untitled note gets no alert:
///   there is no folder to put the images in.
/// - Convert writes every embedded picture into `images/` beside the note (the paste path's
///   writer) and rewrites the note as ONE edit, so it is laid out once and undone in one step.
///   The word menu's Convert to Linked Images runs the same thing.
extension LineformTextView {
    // MARK: - Loading

    /// The page is empty and read-only, with the loader up, until `endLargeDocumentLoad`.
    func beginLargeDocumentLoad() {
        if state.editableBeforeLargeLoad == nil { state.editableBeforeLargeLoad = isEditable }
        isEditable = false
        setDocumentText("", isNewDocument: true)
        let pill = state.largeImagesLoader ?? {
            let made = LargeImagesLoaderPill()
            addSubview(made)
            state.largeImagesLoader = made
            return made
        }()
        pill.configure(theme: Theme.theme(for: profile))
        pill.isHidden = false
        placeLargeImagesLoader()
    }

    /// The text is in: the loader goes, editing comes back, and the alert is offered.
    func endLargeDocumentLoad() {
        cancelLargeDocumentLoad()
        offerConvertingLargeImages()
    }

    /// The loader goes and editing comes back, without the alert (another text replaced it).
    func cancelLargeDocumentLoad() {
        state.largeImagesLoader?.isHidden = true
        if let editable = state.editableBeforeLargeLoad { isEditable = editable }
        state.editableBeforeLargeLoad = nil
    }

    /// Centered, just above the ⋯ button's row, in the visible part of the page.
    func placeLargeImagesLoader() {
        guard let pill = state.largeImagesLoader, !pill.isHidden else { return }
        let size = pill.intrinsicContentSize
        let bottom = contentOffset.y + bounds.height - adjustedContentInset.bottom
        pill.frame = CGRect(x: (bounds.width - size.width) / 2, y: bottom - size.height - Self.largeImagesLoaderBottomGap,
                            width: size.width, height: size.height).integral
        bringSubviewToFront(pill)
    }

    /// Room under the loader: clears the ⋯ button (44 pt) and its margin.
    static let largeImagesLoaderBottomGap: CGFloat = 76

    // MARK: - The alert

    /// The note's "Not Now" key: its folder and name. Nil for an untitled note.
    var largeImagesNoteKey: String? {
        guard let directory = imageInsertionHost?.imageDocumentDirectory, let name = state.documentName else { return nil }
        return directory.appendingPathComponent(name).standardizedFileURL.path
    }

    func offerConvertingLargeImages() {
        guard isEditable, let key = largeImagesNoteKey, !LargeImagesDecline.contains(key),
              let presenter = Self.topPresenter(from: window?.rootViewController) else { return }
        let alert = UIAlertController(
            title: String(localized: "Load this note faster?"),
            message: String(localized: "Its embedded images slow it down."),
            preferredStyle: .alert
        )
        let convert = UIAlertAction(title: String(localized: "Convert to Linked Images"), style: .default) { [weak self] _ in
            self?.convertAllEmbeddedImagesToLinked()
        }
        alert.addAction(convert)
        alert.addAction(UIAlertAction(title: String(localized: "Not Now"), style: .cancel) { _ in
            LargeImagesDecline.insert(key)
        })
        alert.preferredAction = convert
        presenter.present(alert, animated: true)
    }

    private static func topPresenter(from root: UIViewController?) -> UIViewController? {
        var top = root
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    // MARK: - Convert

    /// True when the note holds an embedded picture Convert would write (the live fold index:
    /// no scan of the text).
    var hasEmbeddedImagesToLink: Bool {
        embeddedImageFolds.folds.contains { $0.kind != .loose }
    }

    /// Writes every embedded picture into `images/` beside the note and links it, as one undo
    /// step. A picture that cannot be written leaves the note exactly as it was (and no files).
    func convertAllEmbeddedImagesToLinked() {
        guard isEditable, markedTextRange == nil, !refusesEditForAI(), let host = imageInsertionHost else { return }
        let identity = host.imageInsertionDocumentIdentity
        let snapshot = textStorage.string
        let previous = state.embeddedImageTask
        state.embeddedImageTask = Task { [weak self] in
            await previous?.value
            let pictures = await Task.detached(priority: .userInitiated) {
                ImageEmbedding.embeddedPicturesToLink(in: snapshot as NSString)
            }.value
            guard !pictures.isEmpty, let folder = await host.folderForInsertedImage() else { return }
            let imagesFolder = folder.appendingPathComponent("images", isDirectory: true)
            let createdFolder = FileManager.default.fileExists(atPath: imagesFolder.path) ? nil : imagesFolder
            var paths: [Int: String] = [:]
            var written: [URL] = []
            for picture in pictures {
                let trimmed = picture.name.trimmingCharacters(in: .whitespaces)
                let name = trimmed.isEmpty ? Self.pastedImageBaseName : trimmed
                let bytes = await Task.detached(priority: .userInitiated) { ImageEmbedEncoder.fileBytes(for: picture.data) }.value
                guard let bytes, let file = await Self.writeImage(
                    bytes, imagesFolderNextTo: folder, preferredName: name, ext: picture.data.format.fileExtension
                ) else {
                    LinkedImageFiles(files: written, createdFolder: createdFolder).discard()
                    if host.imageInsertionDocumentIdentity == identity { host.imageCouldNotBeSaved() }
                    return
                }
                written.append(file.url)
                paths[picture.destinationRange.location] = ImageLinkRewrite.markdownDestination(for: file.link)
            }
            guard let self, host.imageInsertionDocumentIdentity == identity,
                  self.applyLinkAll(pictures: pictures, paths: paths, snapshot: snapshot, written: LinkedImageFiles(files: written, createdFolder: createdFolder)) else {
                // Nothing changed in the note: no orphan files are left behind.
                LinkedImageFiles(files: written, createdFolder: createdFolder).discard()
                return
            }
            await host.imageLinkInserted()
        }
    }

    /// The rewrite as ONE edit, when the note is still exactly `snapshot`. Its undo step also takes
    /// the `written` files away (and Redo puts them back), so Undo leaves no files behind.
    private func applyLinkAll(
        pictures: [ImageEmbedding.EmbeddedPictureToLink], paths: [Int: String], snapshot: String, written: LinkedImageFiles
    ) -> Bool {
        guard isEditable, markedTextRange == nil, !refusesEditForAI(), textStorage.string == snapshot else { return false }
        let text = snapshot as NSString
        guard let edit = ImageEmbedding.mergedEdit(ImageEmbedding.linkAllEdits(for: pictures, paths: paths, in: text), in: text)
        else { return false }
        let caret = selectedRange.location <= edit.range.location ? selectedRange : NSRange(location: edit.range.location, length: 0)
        let manager = undoManager
        manager?.beginUndoGrouping()
        defer { manager?.endUndoGrouping() }
        guard applyRuleEdit(replacing: edit.range, with: edit.replacement, selecting: caret, revealsSelection: false)
        else { return false }
        if let manager { written.registerUndo(with: manager) }
        return true
    }
}

/// "Loading images…": a small capsule with a spinner, one line, centered (the mockup's pill).
final class LargeImagesLoaderPill: UIView {
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let label = UILabel()
    private static let spinnerScale: CGFloat = 0.7

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 4)
        spinner.transform = CGAffineTransform(scaleX: Self.spinnerScale, y: Self.spinnerScale)
        spinner.startAnimating()
        label.text = String(localized: "Loading images…")
        label.font = UIFont.preferredFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        addSubview(spinner)
        addSubview(label)
        isAccessibilityElement = true
        accessibilityLabel = label.text
        accessibilityTraits = .updatesFrequently
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(theme: Theme) {
        let style = EmbeddedImageChipStyle(theme: theme)
        backgroundColor = theme.backgroundColor
        layer.borderColor = style.border.cgColor
        label.textColor = style.ink
        spinner.color = style.ink
        UIAccessibility.post(notification: .announcement, argument: label.text)
    }

    private var spinnerSide: CGFloat { 20 * Self.spinnerScale }

    override var intrinsicContentSize: CGSize {
        let text = label.intrinsicContentSize
        return CGSize(width: 12 + spinnerSide + 7 + ceil(text.width) + 14, height: max(28, ceil(text.height) + 14))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        spinner.center = CGPoint(x: 12 + spinnerSide / 2, y: bounds.midY)
        let text = label.intrinsicContentSize
        label.frame = CGRect(x: 12 + spinnerSide + 7, y: (bounds.height - text.height) / 2, width: ceil(text.width), height: ceil(text.height))
    }
}
