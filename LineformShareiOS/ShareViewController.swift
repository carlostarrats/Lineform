import LineformCore
import UIKit

/// Lineform in the iPhone share sheet. No compose sheet: the note is written first
/// (`ShareNoteSaving`, off the main thread), and only then a small box says "Saved to Lineform"
/// for about a second before the extension closes; the writer stays in the app they shared from.
/// A failure says "Couldn't save" with one line of why, and stays until OK.
///
/// The box is custom (Apple has no public "Copied" HUD) and is built only from system parts: the
/// SF Symbol `checkmark`, the system material, the system font with Dynamic Type. It is listed in
/// `docs/architecture/custom-ui-register.md`.
final class ShareViewController: UIViewController {
    /// How long the "Saved" box stays.
    private static let savedDuration: TimeInterval = 1.0
    /// With VoiceOver on, the longest the box waits for its announcement to finish.
    private static let announcementTimeout: TimeInterval = 5.0

    private var hasStarted = false

    override init(nibName: String?, bundle: Bundle?) {
        super.init(nibName: nibName, bundle: bundle)
        // Over the sharing app, not a sheet of its own: only the box is drawn.
        modalPresentationStyle = .overFullScreen
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        modalPresentationStyle = .overFullScreen
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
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
        let box = makeBox()
        let symbol = UIImageView(image: UIImage(systemName: "checkmark",
                                                withConfiguration: UIImage.SymbolConfiguration(textStyle: .largeTitle)))
        symbol.tintColor = .label
        symbol.contentMode = .center
        box.stack.addArrangedSubview(symbol)
        box.stack.addArrangedSubview(label(message, style: .headline, color: .label))
        box.container.isAccessibilityElement = true
        box.container.accessibilityLabel = message
        present(box.container)

        Task { @MainActor in
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: message)
                await waitForAnnouncement()
            } else {
                try? await Task.sleep(for: .seconds(Self.savedDuration))
            }
            await fadeOut(box.container)
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    /// Returns when VoiceOver finished reading the announcement, or after the timeout.
    private func waitForAnnouncement() async {
        let finished = NotificationCenter.default.notifications(named: UIAccessibility.announcementDidFinishNotification)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in finished { return } }
            group.addTask { try? await Task.sleep(for: .seconds(Self.announcementTimeout)) }
            await group.next()
            group.cancelAll()
        }
    }

    // MARK: - Failure

    private func showFailure(_ failure: SharedNoteError) {
        let title = String(localized: "Couldn't save")
        let box = makeBox()
        box.stack.addArrangedSubview(label(title, style: .headline, color: .label))
        box.stack.addArrangedSubview(label(failure.reason, style: .subheadline, color: .secondaryLabel))
        var configuration = UIButton.Configuration.plain()
        configuration.title = String(localized: "OK")
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .headline)
            return attributes
        }
        let ok = UIButton(configuration: configuration, primaryAction: UIAction { [weak self, weak container = box.container] _ in
            guard let self else { return }
            Task { @MainActor in
                if let container { await self.fadeOut(container) }
                self.extensionContext?.completeRequest(returningItems: nil)
            }
        })
        ok.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        box.stack.setCustomSpacing(8, after: box.stack.arrangedSubviews[box.stack.arrangedSubviews.count - 1])
        box.stack.addArrangedSubview(ok)
        present(box.container)
        // The failure never goes away by itself; VoiceOver lands on it.
        UIAccessibility.post(notification: .screenChanged, argument: box.stack.arrangedSubviews.first)
    }

    // MARK: - The box

    private func makeBox() -> (container: UIVisualEffectView, stack: UIStackView) {
        let container = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        container.layer.cornerRadius = 22
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true
        container.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.contentView.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: container.contentView.bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: container.contentView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: container.contentView.trailingAnchor, constant: -24),
        ])
        return (container, stack)
    }

    private func label(_ text: String, style: UIFont.TextStyle, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    private func present(_ box: UIView) {
        view.addSubview(box)
        NSLayoutConstraint.activate([
            box.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            box.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            box.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
            box.widthAnchor.constraint(lessThanOrEqualTo: view.readableContentGuide.widthAnchor),
        ])
        box.alpha = 0
        UIView.animate(withDuration: 0.15) { box.alpha = 1 }
    }

    private func fadeOut(_ box: UIView) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UIView.animate(withDuration: 0.2, animations: { box.alpha = 0 }, completion: { _ in continuation.resume() })
        }
    }
}
