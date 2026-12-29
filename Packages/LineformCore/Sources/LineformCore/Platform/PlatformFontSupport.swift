import CoreText
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum PlatformFontTrait: Sendable {
    case bold
    case italic
}

/// `font` with `trait` added.
///
/// macOS: `NSFontManager.shared.convert(_:toHaveTrait:)`, the call the Mac renderer has always
/// made. iOS: the font's descriptor with the trait added to its existing symbolic traits, or
/// `font` itself when no such face exists.
///
/// Atkinson Hyperlegible Next is variable: a face built with a weight variation no longer converts
/// through `NSFontManager` (its bold stays the varied regular, and italic does not follow), so a
/// Next font is rebuilt from its traits instead (`AtkinsonNextFace`), at its own size and weight
/// step, on both platforms.
public func lineformFont(_ font: PlatformFont, adding trait: PlatformFontTrait) -> PlatformFont {
    if AtkinsonNextFace.isNext(font) {
        let traits = AtkinsonNextFace.traits(of: font)
        return AtkinsonNextFace.font(
            size: font.pointSize,
            bold: traits.bold || trait == .bold,
            italic: traits.italic || trait == .italic
        ) ?? font
    }
    #if os(macOS)
    return NSFontManager.shared.convert(font, toHaveTrait: trait == .bold ? .boldFontMask : .italicFontMask)
    #else
    let added: UIFontDescriptor.SymbolicTraits = trait == .bold ? .traitBold : .traitItalic
    let traits = font.fontDescriptor.symbolicTraits.union(added)
    // A medium/semibold system face (a Read heading) loses its weight to `withSymbolicTraits`
    // on New York and SF Mono: rebuild it from the system font at that weight, then add italic.
    let family = CTFontCopyFamilyName(font as CTFont) as String
    // CoreText keeps the weight where `withSymbolicTraits` does not (checked on the simulator for
    // SF Pro, New York and SF Mono at medium and semibold).
    if trait == .italic, systemDesign(forFamily: family) != nil,
       let italic = CTFontCreateCopyWithSymbolicTraits(font as CTFont, font.pointSize, nil, .traitItalic, .traitItalic) {
        return italic as UIFont
    }
    guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
    return UIFont(descriptor: descriptor, size: font.pointSize)
    #endif
}

/// `font` at a semibold weight, keeping its face, size and italic: the weight Read uses for
/// headings and bold text (owner, 2026-12-29: full bold read too heavy). Faces with a real
/// semibold (SF Pro, New York, SF Mono) and Atkinson Next (variable, 600) get it; a face without
/// one (OpenDyslexic, Comic Sans) keeps its bold, so it never comes out regular.
public func lineformSemibold(_ font: PlatformFont) -> PlatformFont {
    lineformWeighted(font, systemWeight: 0.3)
}

/// `font` at its family's bold. A system face (SF Pro, New York, SF Mono) is rebuilt at the bold
/// weight: `lineformFont(adding: .bold)` returned SF Pro Medium unchanged. Used where only
/// regular and bold survive (RTF).
public func lineformBold(_ font: PlatformFont) -> PlatformFont {
    let family = CTFontCopyFamilyName(font as CTFont) as String
    guard systemDesign(forFamily: family) != nil else { return lineformFont(font, adding: .bold) }
    return lineformWeighted(font, systemWeight: 0.4)
}

/// A heading's weight: medium where the face has one (owner, 2026-12-29: semibold headings in
/// SF Pro, New York and SF Mono still read thick). Atkinson stays at its 600 title weight (the
/// owner's favourite as it is); faces without a medium fall back like `lineformSemibold`.
public func lineformHeadingWeight(_ font: PlatformFont) -> PlatformFont {
    lineformWeighted(font, systemWeight: 0.23)
}

/// `font` at `systemWeight` (the `NSFont.Weight` scale: medium 0.23, semibold 0.3) when its family
/// has that exact face; Atkinson Next at 600; otherwise the face's bold.
private func lineformWeighted(_ font: PlatformFont, systemWeight: CGFloat) -> PlatformFont {
    if AtkinsonNextFace.isNext(font) {
        let traits = AtkinsonNextFace.traits(of: font)
        return AtkinsonNextFace.font(
            size: font.pointSize, baseWeight: AtkinsonNextFace.titleWeight, italic: traits.italic
        ) ?? lineformFont(font, adding: .bold)
    }
    let family = CTFontCopyFamilyName(font as CTFont) as String
    #if os(macOS)
    let weightTraits: [NSFontDescriptor.TraitKey: Any] = [.weight: systemWeight]
    // System faces (SF Pro, New York, SF Mono) ignore a weight added to their named descriptor
    // (New York stayed Regular, so headings fell back to Bold): rebuild them from the system font
    // at that weight in the same design.
    let descriptor: NSFontDescriptor
    if let design = systemDesign(forFamily: family),
       let designed = NSFont.systemFont(ofSize: font.pointSize, weight: NSFont.Weight(systemWeight))
        .fontDescriptor.withDesign(design) {
        descriptor = designed
    } else {
        descriptor = NSFontDescriptor(fontAttributes: [.family: family, .traits: weightTraits])
    }
    let candidate = NSFont(descriptor: descriptor, size: font.pointSize)
    #else
    let weightTraits: [UIFontDescriptor.TraitKey: Any] = [.weight: systemWeight]
    let descriptor: UIFontDescriptor
    if let design = systemDesign(forFamily: family),
       let designed = UIFont.systemFont(ofSize: font.pointSize, weight: UIFont.Weight(systemWeight))
        .fontDescriptor.withDesign(design) {
        descriptor = designed
    } else {
        descriptor = UIFontDescriptor(fontAttributes: [.family: family, .traits: weightTraits])
    }
    let candidate: UIFont? = UIFont(descriptor: descriptor, size: font.pointSize)
    #endif
    // Only a true face of that weight in the same family counts; anything else keeps the bold.
    if let candidate,
       (CTFontCopyFamilyName(candidate as CTFont) as String) == family,
       let weight = (CTFontCopyTraits(candidate as CTFont) as NSDictionary)[kCTFontWeightTrait] as? NSNumber,
       abs(CGFloat(weight.doubleValue) - systemWeight) < 0.04 {
        // The upright face first, then italic through `lineformFont`, which keeps the weight
        // (adding italic to the weighted descriptor gave SF Pro's Bold Italic on the Mac).
        #if os(macOS)
        let isItalic = font.fontDescriptor.symbolicTraits.contains(.italic)
        #else
        let isItalic = font.fontDescriptor.symbolicTraits.contains(.traitItalic)
        #endif
        return isItalic ? lineformFont(candidate, adding: .italic) : candidate
    }
    return lineformFont(font, adding: .bold)
}

#if os(macOS)
private typealias PlatformSystemDesign = NSFontDescriptor.SystemDesign
#else
private typealias PlatformSystemDesign = UIFontDescriptor.SystemDesign
#endif

/// The system design behind a system font family name, or nil for any other family.
private func systemDesign(forFamily family: String) -> PlatformSystemDesign? {
    guard family.hasPrefix(".AppleSystemUIFont") || family.hasPrefix(".SF") || family == "New York" else { return nil }
    if family.contains("Serif") || family == "New York" { return .serif }
    if family.contains("Mono") { return .monospaced }
    if family.contains("Rounded") { return .rounded }
    return .default
}

/// `font` at `size`, keeping its face. For Atkinson Hyperlegible Next the face is rebuilt at the
/// new size so its weight step follows the size it is drawn at.
public func lineformFont(_ font: PlatformFont, resizedTo size: CGFloat) -> PlatformFont {
    if AtkinsonNextFace.isNext(font) {
        let traits = AtkinsonNextFace.traits(of: font)
        return AtkinsonNextFace.font(size: size, bold: traits.bold, italic: traits.italic) ?? font
    }
    #if os(macOS)
    return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
    #else
    return UIFont(descriptor: font.fontDescriptor, size: size)
    #endif
}

/// Atkinson Hyperlegible Next, built from its two variable files (roman and italic) by PostScript
/// name with an explicit weight (`FontWeightStep`): regular 400 and bold 700 up to 24 pt, a little
/// lighter above. Verified on both platforms (Build 1 spike): the four combinations resolve to
/// true faces (bold reports bold, italic reports italic) at every weight.
public enum AtkinsonNextFace {
    public static let familyName = "Atkinson Hyperlegible Next"
    public static let romanPostScriptName = "AtkinsonHyperlegibleNext-Regular"
    public static let italicPostScriptName = "AtkinsonHyperlegibleNext-Italic"
    /// The OpenType `wght` axis tag.
    private static let weightAxis = NSNumber(value: 0x7767_6874)

    /// The face at `size`, or nil when the font is not registered.
    public static func font(size: CGFloat, bold: Bool = false, italic: Bool = false) -> PlatformFont? {
        font(size: size, baseWeight: bold ? FontWeightStep.bold : FontWeightStep.regular, italic: italic)
    }

    /// A single-# title's weight: Atkinson's bold read too heavy at title size (owner,
    /// 2026-11-28); 600 still reports bold.
    public static let titleWeight: CGFloat = 600

    /// The face at `size` and an explicit base weight (stepped lighter above 24 pt).
    public static func font(size: CGFloat, baseWeight: CGFloat, italic: Bool = false) -> PlatformFont? {
        let name = italic ? italicPostScriptName : romanPostScriptName
        let weight = FontWeightStep.weight(base: baseWeight, pointSize: size)
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontNameAttribute: name,
            kCTFontVariationAttribute: [weightAxis: NSNumber(value: Double(weight))],
        ] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        // An unregistered name falls back to another family: report it as unavailable.
        guard (CTFontCopyFamilyName(font) as String) == familyName else { return nil }
        return font as PlatformFont
    }

    static func isNext(_ font: PlatformFont) -> Bool {
        (CTFontCopyFamilyName(font as CTFont) as String) == familyName
    }

    /// Bold and italic as the face reports them. A varied weight reports bold from about 600 up,
    /// so 640 (the stepped bold) still reads as bold.
    static func traits(of font: PlatformFont) -> (bold: Bool, italic: Bool) {
        let traits = CTFontGetSymbolicTraits(font as CTFont)
        // macOS doesn't report bold for a varied weight: the weight axis says it (a resize
        // otherwise rebuilt every bold heading at 400).
        let bold = traits.contains(.traitBold) || (weight(of: font).map { $0 >= 550 } ?? false)
        return (bold, traits.contains(.traitItalic))
    }

    /// The `wght` the face was built with, or nil.
    static func weight(of font: PlatformFont) -> CGFloat? {
        let descriptor = CTFontCopyFontDescriptor(font as CTFont)
        guard let variation = CTFontDescriptorCopyAttribute(descriptor, kCTFontVariationAttribute) as? NSDictionary,
              let value = variation[weightAxis] as? NSNumber else { return nil }
        return CGFloat(value.doubleValue)
    }
}
