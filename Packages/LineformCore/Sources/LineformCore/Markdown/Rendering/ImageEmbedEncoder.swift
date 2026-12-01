import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pixel side of Embed in Note and Save as File and Link. Off the main thread is the
/// caller's job (it is synchronous). Never touches the network.
///
/// Embed shrinks first: longest side at most `maxEmbedPixels` (never enlarged); PNG stays PNG when
/// the picture came in as PNG (screenshots) or has transparency, everything else becomes JPEG at
/// `jpegQuality` (photos, HEIC). SVG is kept as SVG bytes, never rasterised.
public enum ImageEmbedEncoder {
    public static let maxEmbedPixels: CGFloat = 2048
    public static let jpegQuality: CGFloat = 0.8

    public struct Encoded: Equatable, Sendable {
        public let format: EmbeddedImageData.Format
        public let bytes: Data
        public var dataURI: String { EmbeddedImageData.dataURI(format: format, bytes: bytes) }
    }

    /// The picture at `url` ready to embed, or nil when it cannot be read or decoded.
    public static func encodeForEmbedding(fileAt url: URL) -> Encoded? {
        guard let bytes = try? Data(contentsOf: url) else { return nil }
        return encodeForEmbedding(bytes: bytes, pathExtension: url.pathExtension)
    }

    public static func encodeForEmbedding(bytes: Data, pathExtension: String = "") -> Encoded? {
        guard !bytes.isEmpty, bytes.count <= EmbeddedImageData.maxDecodedBytes * 4 else { return nil }
        if pathExtension.lowercased() == "svg" || looksLikeSVG(bytes) {
            guard bytes.count <= EmbeddedImageData.maxDecodedBytes else { return nil }
            return Encoded(format: .svg, bytes: bytes)
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0, width * height <= Double(EmbeddedImageDecoder.maxPixels)
        else { return nil }

        let sourceType = (CGImageSourceGetType(source) as String?) ?? ""
        let isPNG = sourceType == UTType.png.identifier
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let longest = max(width, height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(longest, Double(maxEmbedPixels))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let format: EmbeddedImageData.Format = (isPNG || hasAlpha) ? .png : .jpeg
        let type = (format == .png ? UTType.png : UTType.jpeg).identifier as CFString
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type, 1, nil) else { return nil }
        let destinationOptions: [CFString: Any] = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: jpegQuality] : [:]
        CGImageDestinationAddImage(destination, image, destinationOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination), out.length > 0 else { return nil }
        return Encoded(format: format, bytes: out as Data)
    }

    /// Save as File and Link writes the embedded bytes AS THEY ARE (no re-encoding: the writer's
    /// picture is not degraded twice). Nil when the base64 is malformed or over the cap.
    public static func fileBytes(for picture: EmbeddedImageData) -> Data? {
        picture.decodedBytes()
    }

    private static func looksLikeSVG(_ bytes: Data) -> Bool {
        let head = String(decoding: bytes.prefix(512), as: UTF8.self).lowercased()
        return head.contains("<svg")
    }
}
