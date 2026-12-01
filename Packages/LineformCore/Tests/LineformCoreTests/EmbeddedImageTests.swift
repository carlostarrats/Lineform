import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LineformCore

/// Pictures embedded in a note as base64 (Codex / Google Docs exports) and the Linked ⇄ Embedded
/// rewrites. Spec: docs/superpowers/specs/2026-11-30-embedded-images-design.md.
final class EmbeddedImageTests: XCTestCase {

    // MARK: Fixtures

    /// A real image encoded by ImageIO (`type` is a UTType identifier).
    static func imageBytes(width: Int, height: Int, alpha: Bool, type: UTType = .png) -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: alpha ? 0.5 : 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = context.makeImage()!
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return out as Data
    }

    static var smallPNGBase64: String { imageBytes(width: 8, height: 6, alpha: false).base64EncodedString() }

    // MARK: Definitions

    func testDefinitionShapes() {
        let plain = MarkdownReferenceDefinition.parse("[image1]: data:image/png;base64,AAAA")
        XCTAssertEqual(plain?.label, "image1")
        XCTAssertEqual(plain?.destination, "data:image/png;base64,AAAA")
        XCTAssertEqual(plain?.destinationRange, NSRange(location: 10, length: 26))

        // Google Docs writes angle brackets; the fold covers them, the destination does not.
        let google = MarkdownReferenceDefinition.parse("[image1]: <data:image/png;base64,AAAA>")
        XCTAssertEqual(google?.destination, "data:image/png;base64,AAAA")
        XCTAssertEqual(google?.destinationRange, NSRange(location: 10, length: 28))

        XCTAssertEqual(MarkdownReferenceDefinition.parse("   [a]: x.png \"Title\"")?.destination, "x.png")
        XCTAssertNil(MarkdownReferenceDefinition.parse("    [a]: x.png"), "four spaces is code")
        XCTAssertNil(MarkdownReferenceDefinition.parse("[^1]: footnote"), "footnotes are not definitions")
        XCTAssertNil(MarkdownReferenceDefinition.parse("[a]: two words"))
        XCTAssertNil(MarkdownReferenceDefinition.parse("text [a]: x"))
    }

    func testDefinitionToleratesCRLFAndBOM() {
        XCTAssertEqual(MarkdownReferenceDefinition.parse("[a]: data:image/png;base64,AA\r")?.destination, "data:image/png;base64,AA")
        XCTAssertEqual(MarkdownReferenceDefinition.parse("[a]: data:image/png;base64,AA\r\n")?.destination, "data:image/png;base64,AA")
        let bom = MarkdownReferenceDefinition.parse("\u{FEFF}[a]: x.png")
        XCTAssertEqual(bom?.destination, "x.png")
        XCTAssertEqual(bom?.destinationRange.location, 6, "range counts the BOM so it maps back onto the raw line")
    }

    func testLabelsMatchCaseInsensitivelyAndFirstWins() {
        let lines = ["![][Image 1]", "", "[image  1]: data:image/png;base64,FIRST", "[IMAGE 1]: data:image/png;base64,SECOND"]
        XCTAssertEqual(MarkdownReferenceDefinition.collect(lines: lines)["image 1"], "data:image/png;base64,FIRST")
    }

    func testDefinitionsInsideFencesOrContinuingAParagraphDoNotCount() {
        let fenced = ["```", "[a]: data:image/png;base64,AA", "```"]
        XCTAssertTrue(MarkdownReferenceDefinition.collect(lines: fenced).isEmpty)
        let paragraph = ["Some prose", "[a]: data:image/png;base64,AA"]
        XCTAssertTrue(MarkdownReferenceDefinition.collect(lines: paragraph).isEmpty)
    }

    // MARK: Data URIs

    func testDataURIParsing() {
        XCTAssertEqual(EmbeddedImageData(destination: "data:image/png;base64,AAAA")?.format, .png)
        XCTAssertEqual(EmbeddedImageData(destination: "DATA:IMAGE/JPEG;BASE64,AAAA")?.format, .jpeg)
        XCTAssertEqual(EmbeddedImageData(destination: "data:image/svg+xml;base64,AAAA")?.format, .svg)
        XCTAssertEqual(EmbeddedImageData(destination: "data:image/png;name=a.png;base64,AAAA")?.format, .png)
        XCTAssertNil(EmbeddedImageData(destination: "data:image/png,rawbytes"), "not base64")
        XCTAssertNil(EmbeddedImageData(destination: "data:image/tiff-x;base64,AAAA"), "unsupported type")
        XCTAssertNil(EmbeddedImageData(destination: "data:text/html;base64,AAAA"))
        XCTAssertTrue(EmbeddedImageData.isDataImage("data:image/whatever"))
        XCTAssertFalse(EmbeddedImageData.isDataImage("images/data:image.png"))
    }

    func testDecodingToleratesWhitespaceAndMissingPadding() throws {
        let bytes = Data([1, 2, 3, 4, 5])
        let encoded = bytes.base64EncodedString()           // "AQIDBAU="
        let wrapped = EmbeddedImageData(format: .png, base64: "AQID\n BAU")
        XCTAssertEqual(wrapped.decodedBytes(), bytes)
        XCTAssertEqual(EmbeddedImageData(format: .png, base64: encoded).estimatedByteCount, 5)
        XCTAssertNil(EmbeddedImageData(format: .png, base64: "!!!!").decodedBytes(), "malformed")
        XCTAssertNil(EmbeddedImageData(format: .png, base64: "").decodedBytes())
    }

    func testOversizedPictureIsRefusedBeforeDecoding() {
        let huge = EmbeddedImageData(format: .png, base64: String(repeating: "A", count: 4 * (EmbeddedImageData.maxDecodedBytes / 3 + 2)))
        XCTAssertGreaterThan(huge.estimatedByteCount, EmbeddedImageData.maxDecodedBytes)
        XCTAssertNil(huge.decodedBytes())
        XCTAssertNil(EmbeddedImageDecoder.image(for: huge, maxSize: CGSize(width: 100, height: 100), scale: 1))
    }

    func testDecoderFitsAValidPictureAndRejectsGarbage() throws {
        let picture = try XCTUnwrap(EmbeddedImageData(destination: "data:image/png;base64,\(Self.imageBytes(width: 400, height: 200, alpha: false).base64EncodedString())"))
        let image = try XCTUnwrap(EmbeddedImageDecoder.image(for: picture, maxSize: CGSize(width: 100, height: 500), scale: 2))
        XCTAssertEqual(image.size.width, 100, accuracy: 0.5)
        XCTAssertEqual(image.size.height, 50, accuracy: 0.5)
        let garbage = EmbeddedImageData(format: .png, base64: Data(repeating: 7, count: 64).base64EncodedString())
        XCTAssertNil(EmbeddedImageDecoder.image(for: garbage, maxSize: CGSize(width: 100, height: 100), scale: 1))
    }

    /// A header claiming 20000 × 20000 pixels is never decoded (decompression-bomb guard).
    func testPixelCapIsReadFromTheHeader() {
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var ihdr = Data("IHDR".utf8)
        for value in [UInt32(20000), UInt32(20000)] { withUnsafeBytes(of: value.bigEndian) { ihdr.append(contentsOf: $0) } }
        ihdr.append(contentsOf: [8, 2, 0, 0, 0])
        withUnsafeBytes(of: UInt32(13).bigEndian) { png.append(contentsOf: $0) }
        png.append(ihdr)
        withUnsafeBytes(of: Self.crc32(ihdr).bigEndian) { png.append(contentsOf: $0) }
        XCTAssertNil(EmbeddedImageDecoder.image(fromBytes: png, maxSize: CGSize(width: 100, height: 100), scale: 1))
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1))) }
        }
        return ~crc
    }

    // MARK: Block grouping

    func testReferencePictureBecomesAnImageBlockAndItsDefinitionIsHidden() {
        let text = "Intro\n\n![][image1]\n\n[image1]: data:image/png;base64,\(Self.smallPNGBase64)"
        let source = markdownSourceLines(in: text)
        let blocks = markdownBlocks(in: source.lines, lineRanges: source.ranges)
        XCTAssertTrue(blocks.contains { if case let .image(_, path, _, 2) = $0 { return path.hasPrefix("data:image/png") } else { return false } })
        XCTAssertTrue(blocks.contains { if case .imageDefinition(4) = $0 { return true } else { return false } })
    }

    func testCollapsedAndShortcutReferences() {
        let text = "![chart][]\n\n![chart]\n\n[Chart]: data:image/png;base64,AAAA"
        let blocks = markdownBlocks(in: markdownSourceLines(in: text).lines)
        XCTAssertEqual(blocks.filter { if case .image = $0 { return true } else { return false } }.count, 2)
    }

    func testMissingDefinitionStaysText() {
        let blocks = markdownBlocks(in: ["![][image9]"])
        XCTAssertFalse(blocks.contains { if case .image = $0 { return true } else { return false } })
    }

    func testCRLFDocumentGroupsTheSame() {
        let text = "![][a]\r\n\r\n[a]: data:image/png;base64,AAAA\r\n"
        let source = markdownSourceLines(in: text)
        let blocks = markdownBlocks(in: source.lines, lineRanges: source.ranges)
        XCTAssertTrue(blocks.contains { if case .image = $0 { return true } else { return false } })
        XCTAssertTrue(blocks.contains { if case .imageDefinition = $0 { return true } else { return false } })
    }

    func testOrdinaryURLDefinitionIsNotHidden() {
        let blocks = markdownBlocks(in: ["[site]: https://example.com"])
        XCTAssertFalse(blocks.contains { if case .imageDefinition = $0 { return true } else { return false } })
    }

    func testDefinitionIsProtectedStructureForAI() {
        XCTAssertEqual(MarkdownStructureMap.protection(of: .imageDefinition(lineIndex: 0)), .whole)
    }

    // MARK: HTML export

    func testHTMLEmitsReferencePictureAndDropsItsDefinition() {
        let text = "![shot][image1]\n\n[image1]: data:image/png;base64,AAAA"
        let html = MarkdownHTMLRenderer.body(for: text) { _ in nil }
        XCTAssertTrue(html.contains("<img src=\"data:image/png;base64,AAAA\" alt=\"shot\">"))
        XCTAssertFalse(html.contains("[image1]"))
    }

    func testHTMLKeepsLinkedPicturePathsAsWritten() {
        // Linked pictures are unchanged in export (owner, 2026-11-30): one-to-one.
        let html = MarkdownHTMLRenderer.body(for: "![a](images/a.jpg)\n\n![b](missing.png)\n\n![c](https://x.test/c.png)") { _ in nil }
        XCTAssertTrue(html.contains("src=\"images/a.jpg\""))
        XCTAssertTrue(html.contains("src=\"missing.png\""))
        XCTAssertTrue(html.contains("src=\"https://x.test/c.png\""), "remote is never fetched")
    }

    // MARK: Write: spell check and folds

    func testSpellCheckSkipsADefinitionDestination() {
        let text = "Teh note\n\n[image1]: data:image/png;base64,iVBORw0KGgoAAAANSUhEUg" as NSString
        let ranges = MarkdownSpellCheckRegions.checkableRanges(in: text, enclosing: NSRange(location: 0, length: text.length))
        let payload = text.range(of: "data:image")
        XCTAssertFalse(ranges.contains { NSIntersectionRange($0, payload).length > 0 })
        XCTAssertTrue(ranges.contains { NSLocationInRange(0, $0) }, "prose is still checked")
    }

    func testFoldsOnDefinitionAndInlinePictures() throws {
        let text = "Intro\n![chart](data:image/jpeg;base64,AAAAAAAA) end\n\n[image1]: <data:image/png;base64,AAAA>" as NSString
        let folds = EmbeddedImageFoldIndex(text: text).folds
        XCTAssertEqual(folds.count, 2)
        let inline = try XCTUnwrap(folds.first)
        XCTAssertEqual(inline.kind, .inline)
        XCTAssertEqual(text.substring(with: inline.foldRange), "data:image/jpeg;base64,AAAAAAAA")
        XCTAssertEqual(text.substring(with: inline.removalRange), "![chart](data:image/jpeg;base64,AAAAAAAA)")
        XCTAssertEqual(inline.chipText(fallbackName: "Image"), "chart · JPEG · \(ByteCountFormatter.string(fromByteCount: 6, countStyle: .file))")
        let definition = try XCTUnwrap(folds.last)
        XCTAssertEqual(text.substring(with: definition.foldRange), "<data:image/png;base64,AAAA>")
        XCTAssertEqual(text.substring(with: definition.removalRange), "\n[image1]: <data:image/png;base64,AAAA>", "last line takes the preceding newline")
    }

    func testFoldRemovalCoversCRLF() throws {
        let text = "[a]: data:image/png;base64,AAAA\r\nNext" as NSString
        let fold = try XCTUnwrap(EmbeddedImageFoldIndex(text: text).folds.first)
        XCTAssertEqual(text.substring(with: fold.removalRange), "[a]: data:image/png;base64,AAAA\r\n")
        XCTAssertEqual(text.substring(with: fold.foldRange), "data:image/png;base64,AAAA")
    }

    func testFoldIndexFollowsEditsWithoutLosingFolds() {
        let original = "Top\n\nMiddle\n\n[a]: data:image/png;base64,AAAA\n" as NSString
        var index = EmbeddedImageFoldIndex(text: original)
        // Type "XY" at the start of "Middle".
        let edited = NSMutableString(string: original)
        edited.insert("XY", at: 5)
        index.apply(editedRange: NSRange(location: 5, length: 2), changeInLength: 2, text: edited)
        XCTAssertEqual(index, EmbeddedImageFoldIndex(text: edited))
        // Delete the definition's line ending and the line before it.
        let shortened = NSMutableString(string: edited)
        shortened.deleteCharacters(in: NSRange(location: 0, length: 4))
        index.apply(editedRange: NSRange(location: 0, length: 0), changeInLength: -4, text: shortened)
        XCTAssertEqual(index, EmbeddedImageFoldIndex(text: shortened))
        // Typing inside the definition line re-reads it.
        let typed = NSMutableString(string: shortened)
        typed.insert("B", at: typed.length - 1)
        index.apply(editedRange: NSRange(location: typed.length - 2, length: 1), changeInLength: 1, text: typed)
        XCTAssertEqual(index, EmbeddedImageFoldIndex(text: typed))
        XCTAssertNotNil(index.fold(containing: typed.range(of: "data:").location))
    }

    // MARK: Linked ⇄ Embedded

    func testPictureStateOnALine() throws {
        let text = "![ridge](images/ridge.jpg)\n![x](https://a.test/x.png)\n![][i]\n\n[i]: data:image/png;base64,AAAA" as NSString
        let linked = try XCTUnwrap(ImageEmbedding.picture(at: 3, in: text))
        XCTAssertEqual(linked.state, .linked(path: "images/ridge.jpg"))
        XCTAssertNil(ImageEmbedding.picture(at: 30, in: text), "remote pictures get no pill")
        let reference = try XCTUnwrap(ImageEmbedding.picture(at: text.range(of: "![][i]").location, in: text))
        guard case .embedded(let data) = reference.state else { return XCTFail() }
        XCTAssertEqual(data.format, .png)
        XCTAssertEqual(reference.referenceLabel, "i")
    }

    func testSaveAsFileRewritesAReferencePictureAndDropsAnUnsharedDefinition() throws {
        let text = "![shot][i]\n\nAfter.\n\n[i]: data:image/png;base64,AAAA" as NSString
        let picture = try XCTUnwrap(ImageEmbedding.picture(at: 0, in: text))
        let result = NSMutableString(string: text)
        for edit in ImageEmbedding.linkEdits(for: picture, path: "images/shot.png", in: text) {
            result.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        XCTAssertEqual(result, "![shot](images/shot.png)\n\nAfter.\n")
    }

    func testSharedDefinitionStays() throws {
        let text = "![a][i]\n\n![b][i]\n\n[i]: data:image/png;base64,AAAA" as NSString
        let picture = try XCTUnwrap(ImageEmbedding.picture(at: 0, in: text))
        let edits = ImageEmbedding.linkEdits(for: picture, path: "p.png", in: text)
        XCTAssertEqual(edits.count, 1)
    }

    func testEmbedKeepsAltAndCRLFAndStaleLinesAreRefused() throws {
        let text = "Before\r\n  ![my alt](images/a.png)  \r\nAfter" as NSString
        let picture = try XCTUnwrap(ImageEmbedding.picture(at: 10, in: text))
        let edits = ImageEmbedding.embedEdits(for: picture, dataURI: "data:image/png;base64,QQ==", in: text)
        let result = NSMutableString(string: text)
        for edit in edits { result.replaceCharacters(in: edit.range, with: edit.replacement) }
        XCTAssertEqual(result, "Before\r\n  ![my alt](data:image/png;base64,QQ==)  \r\nAfter")
        XCTAssertTrue(ImageEmbedding.isCurrent(picture, in: text))
        XCTAssertFalse(ImageEmbedding.isCurrent(picture, in: result))
    }

    // MARK: Shrinking

    func testEmbedShrinksLongSideAndPicksTheFormat() throws {
        let photo = Self.imageBytes(width: 3000, height: 1500, alpha: false, type: .jpeg)
        let encoded = try XCTUnwrap(ImageEmbedEncoder.encodeForEmbedding(bytes: photo))
        XCTAssertEqual(encoded.format, .jpeg)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(encoded.bytes as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual((properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 2048)

        let screenshot = Self.imageBytes(width: 300, height: 200, alpha: false, type: .png)
        XCTAssertEqual(ImageEmbedEncoder.encodeForEmbedding(bytes: screenshot)?.format, .png, "PNG stays PNG")
        let small = try XCTUnwrap(ImageEmbedEncoder.encodeForEmbedding(bytes: screenshot))
        let smallSource = try XCTUnwrap(CGImageSourceCreateWithData(small.bytes as CFData, nil))
        let smallProps = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(smallSource, 0, nil) as? [CFString: Any])
        XCTAssertEqual((smallProps[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 300, "never enlarged")
        XCTAssertEqual(ImageEmbedEncoder.encodeForEmbedding(bytes: Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8))?.format, .svg)
    }

    // MARK: Exports

    @MainActor
    func testNormalPDFSourceFoldsTheBase64AndDrawsThePicture() {
        let text = "![][image1]\n\n[image1]: data:image/png;base64,\(Self.smallPNGBase64)"
        let raw = ExportContent.rawSource(text: text, preset: .standard)
        XCTAssertFalse(raw.string.contains(Self.smallPNGBase64))
        XCTAssertTrue(raw.string.contains("[image1 · PNG · "))
        var attachments = 0
        raw.enumerateAttribute(.attachment, in: NSRange(location: 0, length: raw.length)) { value, _, _ in
            if value != nil { attachments += 1 }
        }
        XCTAssertEqual(attachments, 1)
    }

    @MainActor
    func testRTFCarriesThePicture() throws {
        let text = "Hello\n\n![][image1]\n\n[image1]: data:image/png;base64,\(Self.smallPNGBase64)"
        let data = try ExportContent.rtfData(text: text, profile: .original, paper: .usLetter, preset: .standard, appVersion: "t")
        let rtf = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(rtf.contains("{\\pict\\pngblip"))
        XCTAssertFalse(rtf.contains(Self.smallPNGBase64))
        XCTAssertFalse(rtf.contains("LFRTFPICT"))
    }

    // MARK: Fold index matches a rebuild after any edit (owner data: never a misplaced chip)

    func testFoldIndexMatchesRebuildAcrossSeededEdits() {
        let pieces = ["word ", "\n", "\r\n", "[image1]: data:image/png;base64,AAAA", "![a](data:image/jpeg;base64,BBBB)", "x", "[id]: <data:image/gif;base64,CC>", "", "(", ")", "data:image/png;base64," + String(repeating: "Z", count: 300)]
        var generator = SystemRandomNumberGenerator.Seeded(seed: 7)
        for _ in 0..<40 {
            let text = NSMutableString(string: "Intro\n[image1]: data:image/png;base64,AAAA\nmid\r\n![a](data:image/jpeg;base64,BBBB)\n[z]: data:image/png;base64,ZZ")
            var index = EmbeddedImageFoldIndex(text: text)
            for _ in 0..<30 {
                let start = Int(generator.next() % UInt64(text.length + 1))
                let length = min(Int(generator.next() % 6), text.length - start)
                let insert = pieces[Int(generator.next() % UInt64(pieces.count))]
                text.replaceCharacters(in: NSRange(location: start, length: length), with: insert)
                let inserted = (insert as NSString).length
                index.apply(editedRange: NSRange(location: start, length: inserted), changeInLength: inserted - length, text: text)
                XCTAssertEqual(index.folds, EmbeddedImageFoldIndex(text: text).folds, "after editing to \(String(reflecting: text as String))")
            }
        }
    }

    func testWordCountLeavesOutEmbeddedPicturePayloads() {
        let payload = String(repeating: "ab+cd/ef", count: 500)
        let stats = DocumentStatistics(text: "Two words\n\n[image1]: data:image/png;base64,\(payload)\n![x](data:image/png;base64,\(payload))")
        XCTAssertEqual(stats.wordCount, DocumentStatistics(text: "Two words\n\n[image1]: \n![x]()").wordCount)
        XCTAssertLessThan(stats.characterCount, 100)
    }

    func testABrokenPictureStillFoldsItsLongPayload() {
        let payload = String(repeating: "QUJD", count: 100)
        // `(` deleted, text typed after a definition, and prose that only MENTIONS a data URI.
        let text = "![chart]data:image/png;base64,\(payload))\n[image1]: data:image/png;base64,\(payload) oops\nUse data:image/png;base64,AAAA here." as NSString
        let folds = EmbeddedImageFoldIndex(text: text).folds
        XCTAssertEqual(folds.count, 2, "the two long payloads fold; the short mention does not")
        XCTAssertEqual(folds.map(\.kind), [.loose, .loose])
        for fold in folds {
            XCTAssertTrue(text.substring(with: fold.foldRange).hasPrefix("data:image/png;base64,"))
            XCTAssertTrue(text.substring(with: fold.foldRange).hasSuffix(payload))
            XCTAssertEqual(fold.removalRange, fold.foldRange)
        }
    }

    func testTypingPassLeavesALargeHiddenPayloadsAttributesAlone() {
        let payload = String(repeating: "A", count: 5_000)
        let text = "Hi **there**\n[image1]: data:image/png;base64,\(payload)\nafter `code`"
        let storage = NSTextStorage(string: text)
        let ns = text as NSString
        let payloadRange = ns.range(of: "data:image/png;base64,\(payload)")
        let sentinel = NSAttributedString.Key("lineform.test.sentinel")
        storage.addAttribute(sentinel, value: 1, range: payloadRange)
        MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: NSRange(location: 0, length: storage.length))
        var untouched = true
        storage.enumerateAttribute(sentinel, in: payloadRange) { value, _, _ in if value == nil { untouched = false } }
        XCTAssertTrue(untouched, "the hidden payload is not restyled per typing pause")
        // Everything around it is still styled exactly as a pass without the payload styles it.
        let reference = NSTextStorage(string: text)
        MarkdownTokenStyler.apply(to: reference, profile: .original, tokenScope: nil)
        for probe in [ns.range(of: "there"), ns.range(of: "[image1]:"), ns.range(of: "code")] {
            XCTAssertEqual(storage.attributedSubstring(from: probe), reference.attributedSubstring(from: probe))
        }
    }

    /// A second typing pass over unchanged text must not mark the payload's paragraph edited:
    /// restyling `[image1]: ` made TextKit regenerate glyphs for the whole multi-megabyte line.
    func testRepeatTypingPassLeavesAPayloadParagraphUnedited() {
        let payload = String(repeating: "A", count: 5_000)
        let text = "Hi **there**\n[image1]: data:image/png;base64,\(payload)\nafter `code`"
        let storage = NSTextStorage(string: text)
        let scope = NSRange(location: 0, length: storage.length)
        MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: scope)
        let recorder = EditRecorder()
        storage.delegate = recorder
        MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: scope)
        let paragraph = (text as NSString).paragraphRange(for: (text as NSString).range(of: "[image1]"))
        XCTAssertFalse(recorder.edited.contains { NSIntersectionRange($0, paragraph).length > 0 },
                       "edited \(recorder.edited), payload paragraph \(paragraph)")
        // Nothing changed, so nothing at all is written (each write makes UIKit re-measure the
        // text view to its end).
        XCTAssertEqual(recorder.edited, [], "an unchanged pass writes nothing")
        // A real change on that line is still written.
        storage.delegate = nil
        storage.addAttribute(.foregroundColor, value: PlatformColor.red, range: NSRange(location: paragraph.location, length: 3))
        MarkdownTokenStyler.applyTokens(to: storage, profile: .original, scope: scope)
        let reference = NSTextStorage(string: text)
        MarkdownTokenStyler.apply(to: reference, profile: .original, tokenScope: nil)
        let prefix = NSRange(location: paragraph.location, length: 9)
        XCTAssertEqual(storage.attributedSubstring(from: prefix), reference.attributedSubstring(from: prefix))
    }
}

extension EmbeddedImageTests {
    /// Spell check never reads picture data: base64 is not prose, and checking megabytes of it
    /// stalled the iPhone after every pause.
    func testSpellCheckSkipsEmbeddedPictureData() {
        let text = "Helo world\n[image1]: data:image/png;base64,QUJDREVGR0g=\n![x](data:image/png;base64,SUpLTE1O)\nmore wrods" as NSString
        let regions = MarkdownSpellCheckRegions.checkableRanges(in: text, enclosing: NSRange(location: 0, length: text.length))
        let checked = regions.map { text.substring(with: $0) }.joined(separator: "|")
        XCTAssertFalse(checked.contains("base64"), checked)
        XCTAssertFalse(checked.contains("QUJD"), checked)
        XCTAssertTrue(checked.contains("Helo"), checked)
        XCTAssertTrue(checked.contains("wrods"), checked)
    }
}

#if os(macOS)
private typealias StorageEditActions = NSTextStorageEditActions
#else
private typealias StorageEditActions = NSTextStorage.EditActions
#endif

private final class EditRecorder: NSObject, NSTextStorageDelegate {
    var edited: [NSRange] = []
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: StorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        edited.append(editedRange)
    }
}

private extension SystemRandomNumberGenerator {
    /// SplitMix64: a seeded, reproducible stream for the edit fuzz.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}

// MARK: - Convert to Linked Images (the large-images alert)

final class ConvertToLinkedImagesTests: XCTestCase {
    private let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg=="

    private func convert(_ text: String, path: (ImageEmbedding.EmbeddedPictureToLink) -> String) -> String {
        let ns = text as NSString
        let pictures = ImageEmbedding.embeddedPicturesToLink(in: ns)
        var paths: [Int: String] = [:]
        for picture in pictures { paths[picture.destinationRange.location] = path(picture) }
        let result = NSMutableString(string: text)
        for edit in ImageEmbedding.linkAllEdits(for: pictures, paths: paths, in: ns) {
            result.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return result as String
    }

    func testGoogleDocsReferencePicturesBecomeInlineLinksAndDefinitionsGo() {
        let text = "# Notes\n\n![][image1]\n\nText.\n\n![][image2]\n\n[image1]: <data:image/png;base64,\(png)>\n[image2]: data:image/png;base64,\(png)\n"
        let out = convert(text) { "images/\($0.name).png" }
        XCTAssertEqual(out, "# Notes\n\n![](images/image1.png)\n\nText.\n\n![](images/image2.png)\n\n")
    }

    func testInlinePictureKeepsItsAltText() {
        let out = convert("Before\n\n![chart](data:image/png;base64,\(png))\n\nAfter\n") { _ in "images/chart.png" }
        XCTAssertEqual(out, "Before\n\n![chart](images/chart.png)\n\nAfter\n")
    }

    func testADefinitionAnotherReferenceStillUsesPointsAtTheFile() {
        let text = "![][shot]\n\nSee [the shot][shot].\n\n[shot]: data:image/png;base64,\(png)\n"
        let out = convert(text) { _ in "images/shot.png" }
        XCTAssertEqual(out, "![](images/shot.png)\n\nSee [the shot][shot].\n\n[shot]: images/shot.png\n")
    }

    func testPicturesInsideACodeFenceAreLeftAlone() {
        let text = "```\n![x](data:image/png;base64,\(png))\n```\n"
        XCTAssertTrue(ImageEmbedding.embeddedPicturesToLink(in: text as NSString).isEmpty)
    }

    func testAPictureWithNoPathStaysEmbedded() {
        let text = "![a](data:image/png;base64,\(png))\n"
        XCTAssertEqual(convert(text) { _ in "" }.isEmpty, false)
        let ns = text as NSString
        XCTAssertTrue(ImageEmbedding.linkAllEdits(for: ImageEmbedding.embeddedPicturesToLink(in: ns), paths: [:], in: ns).isEmpty)
    }

    func testMergedEditGivesTheSameTextAsTheSeparateEdits() {
        let text = "# Notes\n\n![][image1]\n\nMiddle ![x](data:image/png;base64,\(png)) words.\n\n[image1]: data:image/png;base64,\(png)\n"
        let ns = text as NSString
        let pictures = ImageEmbedding.embeddedPicturesToLink(in: ns)
        var paths: [Int: String] = [:]
        for picture in pictures { paths[picture.destinationRange.location] = "images/\(picture.name).png" }
        let edits = ImageEmbedding.linkAllEdits(for: pictures, paths: paths, in: ns)
        let separate = NSMutableString(string: text)
        for edit in edits { separate.replaceCharacters(in: edit.range, with: edit.replacement) }
        let merged = try! XCTUnwrap(ImageEmbedding.mergedEdit(edits, in: ns))
        let once = NSMutableString(string: text)
        once.replaceCharacters(in: merged.range, with: merged.replacement)
        XCTAssertEqual(once as String, separate as String)
        XCTAssertEqual(once as String, "# Notes\n\n![](images/image1.png)\n\nMiddle ![x](images/x.png) words.\n\n")
    }

    func testTheThresholdCountsTheTotalOfEveryPicture() {
        let chunk = String(repeating: "A", count: 160_000)
        let twenty = (1...20).map { _ in "![](data:image/png;base64,\(chunk))" }.joined(separator: "\n\n")
        XCTAssertTrue(LargeEmbeddedImages.isLarge(twenty as NSString), "20 × 160k = 3.2 M characters")
        let small = (1...10).map { _ in "![](data:image/png;base64,\(chunk))" }.joined(separator: "\n\n")
        XCTAssertFalse(LargeEmbeddedImages.isLarge(small as NSString))
        let words = String(repeating: "word ", count: 700_000)
        XCTAssertFalse(LargeEmbeddedImages.isLarge(words as NSString), "a long note with no pictures")
    }
}
