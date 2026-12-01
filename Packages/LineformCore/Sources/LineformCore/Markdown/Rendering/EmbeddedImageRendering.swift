import Foundation
import ImageIO
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Turns an `EmbeddedImageData` (base64 in the document) into a fitted picture. On the device
/// only: base64 → bytes → ImageIO. Nothing is fetched. SVG goes only through the system image
/// decoder (`NSImage(data:)` / `UIImage(data:)`), never a web view or anything that runs script;
/// where that returns nothing, the caller shows the placeholder.
public enum EmbeddedImageDecoder {
    /// The decompression-bomb guard: a picture whose header claims more pixels than this is never
    /// decoded.
    public static let maxPixels = 100_000_000

    /// The picture fitted inside `maxSize` points (aspect kept, never enlarged), drawn for `scale`
    /// pixels per point, or nil when it is malformed, too big, or not decodable here.
    public static func image(for picture: EmbeddedImageData, maxSize: CGSize, scale: CGFloat) -> PlatformImage? {
        guard let bytes = picture.decodedBytes() else { return nil }
        return image(fromBytes: bytes, maxSize: maxSize, scale: scale)
    }

    /// Same, from raw bytes (also used for linked pictures in exports and Embed in Note).
    public static func image(fromBytes bytes: Data, maxSize: CGSize, scale: CGFloat) -> PlatformImage? {
        let scale = max(scale, 1)
        if let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
           CGImageSourceGetCount(source) > 0,
           let pixelSize = pixelSize(of: source) {
            guard pixelSize.width * pixelSize.height <= CGFloat(maxPixels) else { return nil }
            // Points at native density: a 2x screenshot is still drawn at its pixel size / 1
            // (as `NSImage(contentsOf:)` does for an untagged PNG), then fitted.
            let fitted = ImageFit.size(for: pixelSize, in: maxSize)
            guard fitted.width > 0, fitted.height > 0 else { return nil }
            let maxPixel = ceil(max(fitted.width, fitted.height) * scale)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            #if os(macOS)
            return NSImage(cgImage: cgImage, size: fitted)
            #else
            return UIImage(cgImage: cgImage, scale: CGFloat(cgImage.width) / fitted.width, orientation: .up)
            #endif
        }
        return systemDecoded(bytes, maxSize: maxSize, scale: scale)
    }

    /// The source's oriented pixel size from its header (no decode).
    private static func pixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Formats ImageIO does not read (SVG): the platform's own image decoder, then fitted.
    private static func systemDecoded(_ bytes: Data, maxSize: CGSize, scale: CGFloat) -> PlatformImage? {
        #if os(macOS)
        guard let decoded = NSImage(data: bytes), decoded.size.width > 0, decoded.size.height > 0 else { return nil }
        let fitted = ImageFit.size(for: decoded.size, in: maxSize)
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        let out = NSImage(size: fitted)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        decoded.draw(in: CGRect(origin: .zero, size: fitted), from: .zero, operation: .copy, fraction: 1)
        out.unlockFocus()
        return out
        #else
        guard let decoded = UIImage(data: bytes), decoded.size.width > 0, decoded.size.height > 0 else { return nil }
        let fitted = ImageFit.size(for: decoded.size, in: maxSize)
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: fitted, format: format).image { _ in
            decoded.draw(in: CGRect(origin: .zero, size: fitted))
        }
        #endif
    }
}

/// The renderer's seam for embedded pictures (mirrors `ImageAttachmentProviding`).
public protocol EmbeddedImageProviding: AnyObject {
    /// The fitted picture, or nil to show the placeholder (failed — or, for a background provider,
    /// not decoded YET: it calls back when it is).
    func image(for picture: EmbeddedImageData, maxSize: CGSize, scale: CGFloat) -> PlatformImage?
}

/// Decodes embedded pictures and keeps the SMALL fitted raster in an `NSCache` (never the base64,
/// never the full-size picture), with a failure cache like `ImageAttachmentProvider`.
///
/// `.synchronous` decodes during the call — exports (they are off-screen and must be complete).
/// `.background` decodes a picture whose base64 is at most `inlineDecodeLimit` during the call
/// (a few ms, so opening a note never flashes a placeholder), and bigger ones on a background
/// queue: the call returns nil (placeholder) and `onDecoded` runs on the main queue once the
/// picture is cached, so the view re-renders once.
public final class EmbeddedImageProvider: EmbeddedImageProviding, @unchecked Sendable {
    public enum Mode {
        case synchronous
        case background(onDecoded: @MainActor @Sendable () -> Void)
    }

    /// Base64 characters decoded inline even in `.background` mode (~750 KB of picture).
    public static let inlineDecodeLimit = 1_000_000

    private let mode: Mode
    private let cache = NSCache<NSString, PlatformImage>()
    private let failures = NSCache<NSString, NSNumber>()
    private let lock = NSLock()
    private var inFlight: Set<String> = []
    private let queue = DispatchQueue(label: "app.lineform.embedded-images", qos: .userInitiated, attributes: .concurrent)

    public init(mode: Mode = .synchronous) {
        self.mode = mode
        cache.countLimit = ImageCacheBudget.countLimit
        cache.totalCostLimit = ImageCacheBudget.totalCostLimitBytes
        failures.countLimit = 200
    }

    public func image(for picture: EmbeddedImageData, maxSize: CGSize, scale: CGFloat) -> PlatformImage? {
        let key = Self.key(picture, maxSize: maxSize, scale: scale)
        if let cached = cache.object(forKey: key as NSString) { return cached }
        if failures.object(forKey: key as NSString) != nil { return nil }

        switch mode {
        case .synchronous:
            return decodeAndStore(picture, key: key, maxSize: maxSize, scale: scale)
        case .background(let onDecoded):
            if picture.base64.utf16.count <= Self.inlineDecodeLimit {
                return decodeAndStore(picture, key: key, maxSize: maxSize, scale: scale)
            }
            lock.lock()
            let started = inFlight.insert(key).inserted
            lock.unlock()
            guard started else { return nil }
            queue.async { [self] in
                _ = decodeAndStore(picture, key: key, maxSize: maxSize, scale: scale)
                lock.lock()
                inFlight.remove(key)
                lock.unlock()
                DispatchQueue.main.async { MainActor.assumeIsolated { onDecoded() } }
            }
            return nil
        }
    }

    private func decodeAndStore(_ picture: EmbeddedImageData, key: String, maxSize: CGSize, scale: CGFloat) -> PlatformImage? {
        guard let image = EmbeddedImageDecoder.image(for: picture, maxSize: maxSize, scale: scale) else {
            failures.setObject(true as NSNumber, forKey: key as NSString)
            return nil
        }
        cache.setObject(image, forKey: key as NSString, cost: RasterImageCost.bytes(for: image))
        return image
    }

    /// Length + a hash of the WHOLE payload (two pictures differing only mid-payload must not
    /// share a raster), the fit box and the scale. In memory only, so the per-process hash seed
    /// is fine.
    static func key(_ picture: EmbeddedImageData, maxSize: CGSize, scale: CGFloat) -> String {
        var hasher = Hasher()
        hasher.combine(picture.base64)
        return "\(picture.format.rawValue):\(picture.base64.utf16.count):\(hasher.finalize()):\(maxSize.width)x\(maxSize.height)@\(scale)"
    }
}
