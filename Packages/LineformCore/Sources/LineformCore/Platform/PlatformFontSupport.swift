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
    guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
    return UIFont(descriptor: descriptor, size: font.pointSize)
    #endif
}

/// `font` at a semibold weight, keeping its face, size and italic: the weight Read uses for
/// headings and bold text (owner, 2026-12-29: full bold read too heavy). Faces with a real
/// semibold (SF Pro, New York, SF Mono) and Atkinson Next (variable, 600) get it; a face without
/// one (OpenDyslexic, Comic Sans) keeps its bold, so it never comes out regular.
public func lineformSemibold(_ font: PlatformFont) -> PlatformFont {
    if AtkinsonNextFace.isNext(font) {
        let traits = AtkinsonNextFace.traits(of: font)
        return AtkinsonNextFace.font(
            size: font.pointSize, baseWeight: AtkinsonNextFace.titleWeight, italic: traits.italic
        ) ?? lineformFont(font, adding: .bold)
    }
    let family = CTFontCopyFamilyName(font as CTFont) as String
    #if os(macOS)
    let weightTraits: [NSFontDescriptor.TraitKey: Any] = [.weight: NSFont.Weight.semibold.rawValue]
    var descriptor = font.fontDescriptor.addingAttributes([.traits: weightTraits])
    if font.fontDescriptor.symbolicTraits.contains(.italic) {
        descriptor = descriptor.withSymbolicTraits(.italic)
    }
    let candidate = NSFont(descriptor: descriptor, size: font.pointSize)
    #else
    let weightTraits: [UIFontDescriptor.TraitKey: Any] = [.weight: UIFont.Weight.semibold.rawValue]
    var descriptor = font.fontDescriptor.addingAttributes([.traits: weightTraits])
    if font.fontDescriptor.symbolicTraits.contains(.traitItalic),
       let italic = descriptor.withSymbolicTraits(.traitItalic) {
        descriptor = italic
    }
    let candidate: UIFont? = UIFont(descriptor: descriptor, size: font.pointSize)
    #endif
    // Only a true semibold of the same family counts; anything else keeps the face's bold.
    if let candidate,
       (CTFontCopyFamilyName(candidate as CTFont) as String) == family,
       let weight = (CTFontCopyTraits(candidate as CTFont) as NSDictionary)[kCTFontWeightTrait] as? NSNumber,
       (0.2...0.4).contains(CGFloat(weight.doubleValue)) {
        return candidate
    }
    return lineformFont(font, adding: .bold)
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
