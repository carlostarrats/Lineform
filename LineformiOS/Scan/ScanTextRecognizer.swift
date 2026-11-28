import CoreGraphics
import Foundation
import LineformCore
import Vision

/// Reads one scanned page's text. The live one is Vision on the phone; tests inject pages.
protocol ScanTextRecognizing: Sendable {
    /// Page `index` of `source` as recognized text, read off the main thread. Nil when the page
    /// has no photo to read. The photo is released before this returns.
    func recognizePage(_ index: Int, of source: any ScanPageSource) async throws -> ScanPage?
}

/// Vision's document recognition (`RecognizeDocumentsRequest`, iOS 26), on the device: nothing is
/// uploaded and no model is downloaded. It gives the page's title, its paragraphs in reading
/// order with each line's box, and its lists with their markers (checked against the iOS 26 SDK,
/// scan spec §3.3); `ScanLayout` makes headings, lists and paragraphs from that.
struct VisionScanTextRecognizer: ScanTextRecognizing {
    func recognizePage(_ index: Int, of source: any ScanPageSource) async throws -> ScanPage? {
        try await Task.detached(priority: .userInitiated) {
            // The photo lives only inside this scope.
            guard let image = source.image(at: index) else { return nil }
            try Task.checkCancellation()
            var request = RecognizeDocumentsRequest()
            request.textRecognitionOptions.automaticallyDetectLanguage = true
            request.textRecognitionOptions.useLanguageCorrection = true
            let hints = Self.languageHints(supported: request.supportedRecognitionLanguages)
            if !hints.isEmpty { request.textRecognitionOptions.recognitionLanguages = hints }
            let observations = try await request.perform(on: image)
            try Task.checkCancellation()
            return Self.page(from: observations)
        }.value
    }

    /// The writer's preferred languages that Vision can read, as hints beside detection.
    static func languageHints(supported: [Locale.Language], preferred: [String] = Locale.preferredLanguages) -> [Locale.Language] {
        var hints: [Locale.Language] = []
        for identifier in preferred {
            let wanted = Locale.Language(identifier: identifier)
            let match = supported.first { $0.maximalIdentifier == wanted.maximalIdentifier }
                ?? supported.first { $0.languageCode == wanted.languageCode && $0.script == wanted.script }
                ?? supported.first { $0.languageCode == wanted.languageCode }
            if let match, !hints.contains(match) { hints.append(match) }
        }
        return hints
    }

    static func page(from observations: [DocumentObservation]) -> ScanPage {
        var blocks: [ScanTextBlock] = []
        for observation in observations {
            let document = observation.document
            var items = document.lists.flatMap(\.items)
            var titleTaken = false
            let title = document.title
            if let title, !document.paragraphs.contains(where: { $0.transcript == title.transcript }) {
                blocks.append(ScanTextBlock(lines: lines(of: title), isTitle: true))
                titleTaken = true
            }
            for paragraph in document.paragraphs {
                let isTitle = !titleTaken && title?.transcript == paragraph.transcript
                if isTitle { titleTaken = true }
                var marker: String?
                let text = paragraph.transcript.trimmingCharacters(in: .whitespaces)
                if let itemIndex = items.firstIndex(where: { item in
                    let markerText = item.markerString.trimmingCharacters(in: .whitespaces)
                    return !markerText.isEmpty && text.hasPrefix(markerText) && text.contains(item.itemString)
                }) {
                    marker = items[itemIndex].markerString
                    items.remove(at: itemIndex)
                }
                blocks.append(ScanTextBlock(lines: lines(of: paragraph), isTitle: isTitle, listMarker: marker))
            }
        }
        return ScanPage(blocks: blocks)
    }

    private static func lines(of text: DocumentObservation.Container.Text) -> [ScanLine] {
        let lines = text.lines.map { line in
            let box = line.boundingBox
            return ScanLine(text: line.transcript, box: ScanBox(
                x: Double(box.origin.x), y: Double(box.origin.y),
                width: Double(box.width), height: Double(box.height)
            ))
        }
        if !lines.isEmpty { return lines }
        let box = text.boundingRegion.boundingBox
        return [ScanLine(text: text.transcript, box: ScanBox(
            x: Double(box.origin.x), y: Double(box.origin.y), width: Double(box.width), height: Double(box.height)
        ))]
    }
}
