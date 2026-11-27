import CoreText
import Foundation

public enum BundledFontRegistrar {
    static let fontFileNames = [
        // Atkinson Hyperlegible Next: variable roman and italic (weights 200–800), named as the
        // upstream release names them.
        "AtkinsonHyperlegibleNext[wght].ttf",
        "AtkinsonHyperlegibleNext-Italic[wght].ttf",
        "OpenDyslexic-Regular.otf",
        "OpenDyslexic-Bold.otf",
        "OpenDyslexic-Italic.otf",
        "OpenDyslexic-BoldItalic.otf",
    ]

    public static func registerFonts(bundle: Bundle = .main) {
        for fileName in fontFileNames {
            guard let url = bundle.url(forResource: fileName, withExtension: nil, subdirectory: "Fonts") else {
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
