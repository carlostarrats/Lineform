import LineformCore
import UIKit

/// VoiceOver's Headings, Links and Lists rotors (system types, so VoiceOver names them) and the
/// "Changed text" rotor over the orange runs, for the editor and the Read view (small-builds spec
/// §3.2, change-marks spec §8). The Mac's twin is `Lineform/Editor/TextNavigationRotors.swift`;
/// both step with `MarkdownNavigationItems.rotorTarget`.
///
/// The ranges are read each time the rotor moves, from `NavigationItemsCache` (worked out when
/// VoiceOver asks, kept until the text or render changes). Landing on an item never moves the
/// caret, and nothing is announced over VoiceOver's own speech.
enum TextNavigationRotors {
    static var changedTextRotorName: String { String(localized: "Changed text") }

    /// Headings, Links and Lists over `items`, then Changed text when `changed` has runs now.
    @MainActor
    static func rotors(
        for view: UITextView,
        items: @escaping @MainActor (UITextView) -> MarkdownNavigationItems,
        changed: @escaping @MainActor (UITextView) -> [NSRange],
        start: @escaping @MainActor (UITextView) -> Int = { $0.selectedRange.location }
    ) -> [UIAccessibilityCustomRotor] {
        var rotors = [
            rotor(for: view, systemType: .heading, start: start) { items($0).headings },
            rotor(for: view, systemType: .link, start: start) { items($0).links },
            rotor(for: view, systemType: .list, start: start) { items($0).lists },
        ]
        if !changed(view).isEmpty {
            rotors.append(rotor(for: view, name: changedTextRotorName, start: start, ranges: changed))
        }
        return rotors
    }

    @MainActor
    private static func rotor(
        for view: UITextView,
        systemType: UIAccessibilityCustomRotor.SystemRotorType? = nil,
        name: String? = nil,
        start: @escaping @MainActor (UITextView) -> Int,
        ranges: @escaping @MainActor (UITextView) -> [NSRange]
    ) -> UIAccessibilityCustomRotor {
        let search: UIAccessibilityCustomRotor.Search = { [weak view] predicate in
            guard let view else { return nil }
            return MainActor.assumeIsolated {
                var current: NSRange?
                if let item = predicate.currentItem.targetRange, predicate.currentItem.targetElement === view {
                    current = NSRange(location: view.offset(from: view.beginningOfDocument, to: item.start),
                                      length: view.offset(from: item.start, to: item.end))
                }
                guard let target = MarkdownNavigationItems.rotorTarget(
                    in: ranges(view), from: current, caret: start(view),
                    forward: predicate.searchDirection == .next, textLength: view.textStorage.length
                ), let textRange = textRange(for: target, in: view) else { return nil }
                return UIAccessibilityCustomRotorItemResult(targetElement: view, targetRange: textRange)
            }
        }
        if let systemType { return UIAccessibilityCustomRotor(systemType: systemType, itemSearch: search) }
        return UIAccessibilityCustomRotor(name: name ?? "", itemSearch: search)
    }

    /// The first character at the top of the visible page (Read, whose selection is not a
    /// reading position).
    @MainActor
    static func visibleTop(of view: UITextView) -> Int {
        let point = CGPoint(x: view.textContainerInset.left, y: view.contentOffset.y + view.textContainerInset.top)
        guard let position = view.closestPosition(to: point) else { return 0 }
        return view.offset(from: view.beginningOfDocument, to: position)
    }

    /// The text range of `range`; nil when it falls outside the text.
    @MainActor
    static func textRange(for range: NSRange, in view: UITextView) -> UITextRange? {
        guard range.location != NSNotFound, NSMaxRange(range) <= view.textStorage.length,
              let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let end = view.position(from: start, offset: range.length) else { return nil }
        return view.textRange(from: start, to: end)
    }
}
