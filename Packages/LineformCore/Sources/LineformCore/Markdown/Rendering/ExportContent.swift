import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The document content an export writes, built once for both apps: the Styled render (PDF and
/// Print), the Normal raw source, RTF and HTML. The Mac's `DocumentExportRenderer` and the iPhone
/// exporter wrap these in their own page machinery; the content itself is the same definition.
///
/// Every renderer call here is the Mac's export call, argument for argument — tables shrink to the
/// page, code stays monochrome, a failed diagram never reaches the on-disk log, and RTF swaps math
/// and Mermaid for caption + source text because plain RTF cannot portably embed images.
@MainActor
public enum ExportContent {
    /// The app's marketing version, stamped into a diagram's failure caption.
    public static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    /// The Styled export: the document rendered the way Read mode draws it, wrapped to `paper`'s
    /// content width with `preset`'s typography, on a white page with dark ink.
    public static func styled(
        text: String,
        profile: ReadingProfile,
        paper: ExportPaperSize,
        preset: ExportTypographyPreset,
        documentDirectory: URL?,
        imageProvider: ImageAttachmentProviding,
        appVersion: String,
        displayMetrics: RenderDisplayMetrics
    ) -> NSAttributedString {
        let content = paper.contentSize(preset: preset)
        return MarkdownPreviewRenderer().render(
            text,
            profile: preset.exportReadingProfile(basedOn: profile),
            columnWidth: content.width,
            // Constructed per export: these carry caches sized for a long editing session, and an
            // export is a one-shot.
            mermaidProvider: MermaidImageProvider(),
            mathProvider: MathImageProvider(),
            // Export never writes to the diagram failure log — a failed diagram just prints its
            // captioned-source fallback.
            diagramLog: NullDiagramFailureLog(),
            appVersion: appVersion,
            // Tables shrink to fit the fixed page column rather than overflowing off the right edge.
            fitTablesToWidth: true,
            // Exported/printed code stays monochrome — a deliberate product decision.
            highlightsCode: false,
            documentDirectory: documentDirectory,
            imageProvider: imageProvider,
            headingScale: preset.exportHeadingScale(basedOn: profile),
            displayMetrics: displayMetrics
        )
    }

    /// The Normal export: the RAW markdown source laid out as a plain document — a monospaced face
    /// at the preset body size, dark ink on the white page, with the preset's line height. No
    /// markdown parsing: the `#`, `**`, backticks, etc. print verbatim, exactly as typed — with ONE
    /// exception for pictures EMBEDDED in the note (owner, 2026-11-30): a base64 payload prints as
    /// its Write chip text (`[image1 · PNG · 84 KB]`) and the embedded picture is drawn under its
    /// source line. Linked pictures are unchanged (their source line only).
    public static func rawSource(
        text: String,
        preset: ExportTypographyPreset,
        contentWidth: CGFloat? = nil,
        maxPictureHeight: CGFloat = 600,
        scale: CGFloat = 2
    ) -> NSAttributedString {
        let font = PlatformFont.monospacedSystemFont(ofSize: preset.bodyPointSize, weight: .regular)
        let paragraph = PlatformMutableParagraphStyle()
        paragraph.lineHeightMultiple = preset.lineHeightMultiple ?? 1.2
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: DiagramPalette.ink(isDark: false),
            .paragraphStyle: paragraph
        ]
        let ns = text as NSString
        let folds = EmbeddedImageFoldIndex(text: ns).folds
        // Pictures go after the END of their source line.
        let source = markdownSourceLines(in: text)
        var pictures: [(location: Int, image: PlatformImage)] = []
        let width = contentWidth ?? 468
        let embedded = EmbeddedImageProvider()
        for block in markdownBlocks(in: source.lines, lineRanges: source.ranges) {
            guard case let .image(_, path, _, lineIndex) = block else { continue }
            let box = CGSize(width: width, height: maxPictureHeight)
            let image: PlatformImage?
            if let picture = EmbeddedImageData(destination: path) {
                image = embedded.image(for: picture, maxSize: box, scale: scale)
            } else {
                image = nil
            }
            if let image { pictures.append((NSMaxRange(source.ranges[lineIndex]), image)) }
        }
        guard !folds.isEmpty || !pictures.isEmpty else {
            return NSAttributedString(string: text, attributes: attributes)
        }
        let output = NSMutableAttributedString()
        var cursor = 0
        var pictureIndex = 0
        func appendSource(upTo end: Int) {
            guard end > cursor else { return }
            output.append(NSAttributedString(string: ns.substring(with: NSRange(location: cursor, length: end - cursor)), attributes: attributes))
            cursor = end
        }
        func appendPictures(through location: Int) {
            while pictureIndex < pictures.count, pictures[pictureIndex].location <= location {
                appendSource(upTo: pictures[pictureIndex].location)
                let attachment = BlockRenderedAttachment()
                attachment.image = pictures[pictureIndex].image
                attachment.bounds = CGRect(origin: .zero, size: pictures[pictureIndex].image.size)
                output.append(NSAttributedString(string: "\n", attributes: attributes))
                let picture = NSMutableAttributedString(attachment: attachment)
                picture.addAttributes(attributes, range: NSRange(location: 0, length: picture.length))
                output.append(picture)
                pictureIndex += 1
            }
        }
        for fold in folds {
            appendPictures(through: fold.foldRange.location)
            appendSource(upTo: fold.foldRange.location)
            let chip = fold.chipText(fallbackName: String(localized: "Image", bundle: .module))
            output.append(NSAttributedString(string: "[\(chip)]", attributes: attributes))
            cursor = NSMaxRange(fold.foldRange)
        }
        appendPictures(through: ns.length)
        appendSource(upTo: ns.length)
        return output
    }

    /// The rendered export string for RTF: text (math and Mermaid become caption + source text;
    /// linked pictures stay their placeholder caption), plus pictures EMBEDDED in the note as
    /// attachments, which `rtfData` writes as `\pict` (owner, 2026-11-30).
    public static func rtfAttributedString(
        text: String,
        profile: ReadingProfile,
        paper: ExportPaperSize,
        preset: ExportTypographyPreset,
        appVersion: String
    ) -> NSAttributedString {
        let content = paper.contentSize(preset: preset)
        let rendered = MarkdownPreviewRenderer().render(
            text,
            profile: preset.exportReadingProfile(basedOn: profile),
            columnWidth: content.width,
            mermaidProvider: DisabledMermaidImageProvider(),
            mathProvider: DisabledMathImageProvider(),
            diagramLog: NullDiagramFailureLog(),
            appVersion: appVersion,
            fitTablesToWidth: true,
            imagesAsText: true,
            headingScale: preset.exportHeadingScale(basedOn: profile),
            displayMetrics: RenderDisplayMetrics(scale: 2, visibleViewportHeight: content.height)
        )
        return boldingLighterWeights(rendered)
    }

    /// RTF readers outside Apple know only regular and bold, and Cocoa writes `\b` only for a face
    /// that reports bold: Read's medium headings would arrive as large regular text. Every weighted
    /// run that isn't already bold becomes the face's bold in RTF.
    static func boldingLighterWeights(_ rendered: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: rendered)
        result.enumerateAttribute(.font, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            guard let font = value as? PlatformFont else { return }
            let traits = CTFontGetSymbolicTraits(font as CTFont)
            guard !traits.contains(.traitBold),
                  let weight = (CTFontCopyTraits(font as CTFont) as NSDictionary)[kCTFontWeightTrait] as? NSNumber,
                  weight.doubleValue > 0.1 else { return }
            result.addAttribute(.font, value: lineformFont(font, adding: .bold), range: range)
        }
        return result
    }

    /// The document as RTF data. Pure attributed-string serialization — no print subsystem.
    /// Cocoa's RTF writer drops attachments, so each picture is swapped for a marker, the RTF is
    /// written, and each marker is replaced by a standard `{\pict\pngblip …}` group (read by
    /// Word, Pages, Google Docs and TextEdit).
    public static func rtfData(
        text: String,
        profile: ReadingProfile,
        paper: ExportPaperSize,
        preset: ExportTypographyPreset,
        appVersion: String
    ) throws -> Data {
        let rendered = rtfAttributedString(text: text, profile: profile, paper: paper, preset: preset, appVersion: appVersion)
        let attributed = NSMutableAttributedString(attributedString: rendered)
        var groups: [String] = []
        var replacements: [(NSRange, String)] = []
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            guard let attachment = value as? BlockRenderedAttachment, attachment.appliesViewportHeightCap,
                  let image = attachment.image, let png = pngData(from: image) else { return }
            let marker = "LFRTFPICT\(groups.count)X"
            groups.append(rtfPictGroup(png: png, size: attachment.bounds.size))
            replacements.append((range, marker))
        }
        for (range, marker) in replacements.reversed() {
            let attributes = attributed.attributes(at: range.location, effectiveRange: nil).filter { $0.key != .attachment }
            attributed.replaceCharacters(in: range, with: NSAttributedString(string: marker, attributes: attributes))
        }
        let data = try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        guard !groups.isEmpty else { return data }
        var rtf = String(decoding: data, as: UTF8.self)
        for (index, group) in groups.enumerated() {
            rtf = rtf.replacingOccurrences(of: "LFRTFPICT\(index)X", with: group)
        }
        return Data(rtf.utf8)
    }

    /// `{\pict\pngblip\picwN\pichN\picwgoalN\pichgoalN <hex>}` at `size` points (twips = pt × 20).
    static func rtfPictGroup(png: Data, size: CGSize) -> String {
        let hex = png.map { String(format: "%02x", $0) }.joined()
        let w = Int((size.width * 20).rounded())
        let h = Int((size.height * 20).rounded())
        return "{\\pict\\pngblip\\picw\(Int(size.width))\\pich\(Int(size.height))\\picwgoal\(w)\\pichgoal\(h) \(hex)}"
    }

    /// The document as a standalone HTML file.
    ///
    /// `MarkdownHTMLRenderer` is pure and passes every user-authored path through untouched; the
    /// ONLY bytes produced here are the math and mermaid pictures, which have no path to preserve.
    /// (A picture embedded in the note is already a `data:` URI and is emitted as written.)
    /// Nothing on disk is read and the network is never touched.
    public static func htmlData(text: String, title: String) -> Data {
        // Constructed per export: these carry caches sized for a long editing session, and an
        // export is a one-shot.
        let mathProvider = MathImageProvider()
        let mermaidProvider = MermaidImageProvider()
        let ink = DiagramPalette.ink(isDark: false)

        let html = MarkdownHTMLRenderer.html(for: text, title: title) { generated in
            let image: PlatformImage
            switch generated {
            case let .math(latex):
                guard case let .image(rendered, _) = mathProvider.outcome(
                    latex: latex, style: .display, foreground: ink, pointSize: 16, scale: 2
                ) else { return nil }
                image = rendered
            case let .mermaid(source):
                guard case let .image(rendered) = mermaidProvider.outcome(
                    source: source, background: .white, foreground: ink, scale: 2
                ) else { return nil }
                image = rendered
            }
            return pngData(from: image)
        }
        return Data(html.utf8)
    }

    /// PNG bytes for a rendered diagram/equation, or nil so the emitter falls back to the source.
    static func pngData(from image: PlatformImage) -> Data? {
        #if os(macOS)
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
        #else
        return image.pngData()
        #endif
    }
}
