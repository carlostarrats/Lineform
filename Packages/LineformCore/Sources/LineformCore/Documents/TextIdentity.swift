import Foundation

/// "Is this the same text?" for a whole document, answered unit for unit.
///
/// Swift's `==` on strings compares by Unicode canonical equivalence. On the strings a text view
/// hands back (bridged `NSString`s) that walks and normalises both texts whenever either holds a
/// character outside ASCII: about 38 ms for 1 MB (measured, Release, 2026-12-02), on every
/// keystroke and every save that asked. This compares lengths first, then the UTF-16 units as they
/// are: 0.25 ms for the same 1 MB (1.6 ms when one side came from a file read).
///
/// It is also the right question for a document: precomposed "é" and "e" + a combining accent are
/// different bytes in the file, so they are different text here, where `==` calls them equal.
public enum TextIdentity {
    public static func same(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs as NSString
        return left.length == (rhs as NSString).length && left.isEqual(to: rhs)
    }

    /// `text` as a native Swift string. After the first keystroke a document's text is the text
    /// view's own `NSString`, and Swift-native work on it (counting characters, walking scalars)
    /// runs many times slower than on a native string: counting 280K characters took 19 ms
    /// against 0.25 ms. One copy (about 0.4 ms at that size) before whole-text derived work buys
    /// that back. A string that is native already is returned as it is. Same UTF-16 length as
    /// the input, so ranges found in the copy hold in the original.
    public static func native(_ text: String) -> String {
        if text.utf8.withContiguousStorageIfAvailable({ _ in true }) == true { return text }
        let bridged = text as NSString
        let length = bridged.length
        guard length > 0 else { return "" }
        var units = [unichar](repeating: 0, count: length)
        bridged.getCharacters(&units, range: NSRange(location: 0, length: length))
        return String(decoding: units, as: UTF16.self)
    }

    public static func same(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): same(lhs, rhs)
        case (nil, nil): true
        default: false
        }
    }
}
