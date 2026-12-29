import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// How a slide is drawn, on both apps: Read's renderer and providers, the writer's theme and font,
/// bigger. Each slide renders on its own (plus its neighbours, kept by `SlideRenderCache`), so a
/// long deck costs one slide at a time, never the whole note.
@MainActor
public enum SlideRendering {
    /// The type scale for a slide area `width` points wide: bigger than Read, growing with the
    /// screen. A design value, checked in the owner's review (never pinned in tests).
    public static func scale(forWidth width: CGFloat) -> CGFloat {
        min(max(width / 620, 1.25), 2.6)
    }

    /// The side margin, as a fraction of the slide's width (the mockup's 12 %; 9 % on a phone).
    public static func sideMarginFraction(isCompact: Bool) -> CGFloat {
        isCompact ? 0.09 : 0.12
    }

    /// `profile`, bigger for a slide area `width` wide. Only the size changes: the theme, the font,
    /// Increase Contrast and the rest stay the writer's.
    public static func slideProfile(_ profile: ReadingProfile, width: CGFloat) -> ReadingProfile {
        var slide = profile
        slide.fontSize = profile.fontSize * Double(scale(forWidth: width))
        return slide
    }

    /// The rendered slide. Read-only by construction: the caller's view has no checkbox, copy or
    /// Reconnect handling. Wide tables fit the slide's column.
    public static func render(
        _ slide: MarkdownSlide,
        in text: String,
        profile: ReadingProfile,
        areaWidth: CGFloat,
        columnWidth: CGFloat,
        providers: SlideRenderProviders,
        documentDirectory: URL?,
        displayMetrics: RenderDisplayMetrics
    ) -> NSAttributedString {
        let scale = scale(forWidth: areaWidth)
        let rendered = MarkdownPreviewRenderer().render(
            slide.renderText(in: text),
            profile: slideProfile(profile, width: areaWidth),
            columnWidth: columnWidth,
            mermaidProvider: providers.mermaid,
            mathProvider: providers.math,
            diagramLog: providers.diagramLog,
            appVersion: providers.appVersion,
            fitTablesToWidth: true,
            documentDirectory: documentDirectory,
            imageProvider: providers.image,
            headingScale: scale,
            displayMetrics: displayMetrics
        )
        return tighteningBlockGaps(rendered, bodySize: CGFloat(slideProfile(profile, width: areaWidth).fontSize))
    }

    /// The fraction of the slide's body size an empty line between blocks is allowed to take.
    static let blockGapFraction: CGFloat = 0.5

    /// Read separates blocks with an empty line at the body size (plus the line height); at a
    /// slide's size that is two lines of air under every heading. The mockup keeps about one, so
    /// on a slide the empty separator lines are capped at half the body size. Read is unchanged.
    static func tighteningBlockGaps(_ rendered: NSAttributedString, bodySize: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: rendered)
        let string = result.string as NSString
        let cap = max(1, bodySize * blockGapFraction)
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byParagraphs, .substringNotRequired]) { _, range, enclosing, _ in
            guard range.length == 0, enclosing.length > 0 else { return }
            let current = result.attribute(.paragraphStyle, at: enclosing.location, effectiveRange: nil) as? NSParagraphStyle
            let style = (current?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            style.lineHeightMultiple = 1
            style.minimumLineHeight = 0
            style.maximumLineHeight = cap
            style.paragraphSpacingBefore = 0
            style.paragraphSpacing = 0
            result.addAttribute(.paragraphStyle, value: style, range: enclosing)
        }
        // Read's room above headings (2026-12-29) would push slide titles down; slides keep
        // their own tight rhythm.
        // Headings only: table rows use the same field for their padding.
        result.enumerateAttribute(.headingSourceRange, in: NSRange(location: 0, length: result.length)) { marker, headingRange, _ in
            guard marker != nil else { return }
            result.enumerateAttribute(.paragraphStyle, in: headingRange) { value, range, _ in
                guard let current = value as? NSParagraphStyle, current.paragraphSpacingBefore > 0,
                      let style = current.mutableCopy() as? NSMutableParagraphStyle else { return }
                style.paragraphSpacingBefore = 0
                result.addAttribute(.paragraphStyle, value: style, range: range)
            }
        }
        return result
    }
}

/// Read's providers, one set per presentation.
@MainActor
public final class SlideRenderProviders {
    public let mermaid = MermaidImageProvider()
    public let math = MathImageProvider()
    public let image = ImageAttachmentProvider()
    public let diagramLog = DiagramLogStore()
    public let appVersion: String

    public init(appVersion: String) {
        self.appVersion = appVersion
    }
}

/// The rendered slides near the one on screen: the current slide and its neighbours. Everything
/// else is dropped, and any change of text, profile or size starts over.
@MainActor
public final class SlideRenderCache {
    public struct Key: Equatable {
        public var text: String
        public var profile: ReadingProfile
        public var width: CGFloat
        public var documentDirectory: URL?

        public init(text: String, profile: ReadingProfile, width: CGFloat, documentDirectory: URL?) {
            self.text = text
            self.profile = profile
            self.width = width
            self.documentDirectory = documentDirectory
        }
    }

    private var key: Key?
    private var rendered: [Int: NSAttributedString] = [:]

    public init() {}

    /// The slide at `index` for `key`, rendered by `render` when it is not kept; keeps only
    /// `index` and its two neighbours afterwards.
    public func slide(at index: Int, key: Key, render: (Int) -> NSAttributedString) -> NSAttributedString {
        if self.key != key {
            self.key = key
            rendered = [:]
        }
        let result = rendered[index] ?? render(index)
        rendered[index] = result
        rendered = rendered.filter { abs($0.key - index) <= 1 }
        return result
    }

    /// Renders the neighbours of `index` ahead of time, when they are not kept yet.
    public func prefetch(around index: Int, count: Int, key: Key, render: (Int) -> NSAttributedString) {
        guard self.key == key else { return }
        for neighbour in [index + 1, index - 1] where neighbour >= 0 && neighbour < count && rendered[neighbour] == nil {
            rendered[neighbour] = render(neighbour)
        }
    }
}
