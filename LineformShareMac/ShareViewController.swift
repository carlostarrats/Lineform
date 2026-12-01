import AppKit
import LineformCore

/// Lineform in the Mac's Share menu. No compose sheet: the note is written first
/// (`ShareNoteSaving`, off the main thread), and only then the extension's small view shows a
/// check symbol over "Saved to Lineform" for about a second before it closes (mockup approved
/// 2026-12-01). A failure says "Couldn't save" with one line of why and an OK button, and stays
/// until OK.
///
/// Built from system parts only (SF Symbol `checkmark`, the system material, the system font). It
/// is custom (Apple has no public "Copied" HUD) and is listed in
/// `docs/architecture/custom-ui-register.md`.
final class ShareViewController: NSViewController {
    /// How long the "Saved" view stays.
    private static let savedDuration: TimeInterval = 1.0
    /// With VoiceOver on, the time the announcement is given before the view closes.
    private static let voiceOverDuration: TimeInterval = 3.0
    /// The box's one size. The share session shows the view at the size it has when it is first
    /// presented and ignores every later change (the view's frame, `preferredContentSize` and the
    /// window's own size were all tried by hand, 2026-12-01: a failure reason was cut off). So the
    /// box starts big enough for the longest failure: title, a two-line reason and OK.
    private static let boxSize = NSSize(width: 260, height: 140)
    private static let sideInset: CGFloat = 28

    private let stack = NSStackView()
    private var hasStarted = false

    override func loadView() {
        // A definite frame: the share session lays the view out at its own frame, and a view with
        // no frame stays 0×0 and draws nothing (found by hand, 2026-12-01).
        let material = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.boxSize))
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .followsWindowActiveState
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        material.addSubview(stack)
        NSLayoutConstraint.activate([
            // Centred in the fixed box (see `boxSize`).
            stack.centerYAnchor.constraint(equalTo: material.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: material.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: material.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: Self.sideInset),
            stack.trailingAnchor.constraint(equalTo: material.trailingAnchor, constant: -Self.sideInset),
        ])
        view = material
        preferredContentSize = Self.boxSize
    }

    // The save starts when the view loads, not when it appears: on the Mac the share session can
    // hold the view without ever calling `viewDidAppear` until it has a size, and the text must not
    // wait on presentation (found by hand, 2026-12-01: nothing was written and the sharing window
    // stayed dimmed).
    override func viewDidLoad() {
        super.viewDidLoad()
        guard !hasStarted else { return }
        hasStarted = true
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        Task { @MainActor in
            let failure = await ShareNoteSaving.save(items)
            if let failure { showFailure(failure) } else { showSaved() }
        }
    }

    // MARK: - Saved

    private func showSaved() {
        let message = String(localized: "Saved to Lineform")
        let symbol = NSImageView()
        symbol.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(textStyle: .largeTitle))
        symbol.contentTintColor = .labelColor
        stack.addArrangedSubview(symbol)
        stack.addArrangedSubview(label(message, style: .headline, color: .labelColor))
        announce(message)

        let duration = NSWorkspace.shared.isVoiceOverEnabled ? Self.voiceOverDuration : Self.savedDuration
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    // MARK: - Failure

    private func showFailure(_ failure: SharedNoteError) {
        let title = String(localized: "Couldn't save")
        stack.addArrangedSubview(label(title, style: .headline, color: .labelColor))
        stack.addArrangedSubview(label(failure.reason, style: .subheadline, color: .secondaryLabelColor))
        let ok = NSButton(title: String(localized: "OK"), target: self, action: #selector(dismissFailure))
        ok.bezelStyle = .push
        ok.keyEquivalent = "\r"
        stack.setCustomSpacing(14, after: stack.arrangedSubviews[stack.arrangedSubviews.count - 1])
        stack.addArrangedSubview(ok)
        view.window?.makeFirstResponder(ok)
        // Never goes away by itself.
        announce("\(title). \(failure.reason)")
    }

    @objc private func dismissFailure() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    // MARK: - Parts

    private func label(_ text: String, style: NSFont.TextStyle, color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.preferredFont(forTextStyle: style)
        label.textColor = color
        label.alignment = .center
        label.preferredMaxLayoutWidth = Self.boxSize.width - 2 * Self.sideInset
        return label
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: NSApp.mainWindow ?? view, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}
