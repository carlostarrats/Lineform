import AppKit
import LineformCore
import SwiftUI

/// What the presentation shows: the deck over the note, the theme it is drawn with, whether the
/// overview grid is up, and whether the controls are showing (they fade 2 s after the mouse last
/// moved, never while VoiceOver runs). Presenting only reads the note.
@MainActor
final class PresentationModel: ObservableObject {
    @Published private(set) var deck: SlideDeck
    @Published private(set) var text: String
    @Published var isShowingOverview = false
    @Published private(set) var controlsVisible = true
    let profile: ReadingProfile
    let documentDirectory: URL?
    let providers = SlideRenderProviders(
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    )
    /// How long the controls stay after the mouse last moved.
    static let controlsFadeDelay: Duration = .seconds(2)
    private var fadeTask: Task<Void, Never>?
    /// Whether VoiceOver runs (nothing a listener needs goes away on a timer). Tests replace it.
    var isVoiceOverRunning: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }
    /// The move was announced (VoiceOver hears "Slide 3 of 8"). Tests replace it.
    var announce: (String) -> Void = { _ in }

    init(text: String, startingAt location: Int, profile: ReadingProfile, documentDirectory: URL?) {
        self.text = text
        self.deck = SlideDeck(text: text, startingAt: location)
        self.profile = profile
        self.documentDirectory = documentDirectory
    }

    var theme: Theme { Theme.theme(for: profile) }

    /// "Slide 3 of 8".
    var positionLabel: String {
        String(localized: "Slide \(deck.index + 1) of \(deck.count)")
    }

    func move(by delta: Int) {
        guard deck.move(by: delta) else { return }
        announce(positionLabel)
    }

    func go(to index: Int) {
        isShowingOverview = false
        guard deck.go(to: index) else { return }
        announce(positionLabel)
    }

    func toggleOverview() {
        isShowingOverview.toggle()
        wake()
    }

    /// The note changed while presenting: split again, same slide number, clamped.
    func update(text: String) {
        guard text != self.text else { return }
        self.text = text
        deck.update(text: text)
    }

    /// The mouse moved (or the presentation opened): the controls show, then fade.
    func wake() {
        controlsVisible = true
        fadeTask?.cancel()
        guard !isVoiceOverRunning() else { return }
        fadeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.controlsFadeDelay)
            guard !Task.isCancelled, let self, !self.isVoiceOverRunning() else { return }
            self.controlsVisible = false
        }
    }

    func stopTimers() {
        fadeTask?.cancel()
        fadeTask = nil
    }
}

/// The presentation window: key-capable, so every key reaches it without a mouse.
final class PresentationWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// View ▸ Present (⌥⌘P). One full-screen window on the screen the document window is on; the
/// document window is left exactly as it was. Its appearance is forced to the theme, as document
/// windows are (`NSApp.appearance` is never set). Keys: → / Space / Page Down next, ← / Page Up
/// back, G the overview, Esc closes the overview or ends. Leaving full screen by the system's
/// own means ends too. The display stays awake until it ends.
@MainActor
final class PresentationWindowController: NSObject, NSWindowDelegate {
    /// The presentation on screen, if any (one at a time).
    private(set) static var current: PresentationWindowController?

    let model: PresentationModel
    /// The document window it was started from.
    let documentWindowNumber: Int?
    private(set) var window: PresentationWindow?
    private weak var documentWindow: NSWindow?
    private var monitors: [Any] = []
    private var activity: NSObjectProtocol?
    private var isEnding = false
    /// Ends the presentation's display-sleep activity (tests read it).
    var isKeepingDisplayAwake: Bool { activity != nil }

    init(model: PresentationModel, documentWindow: NSWindow?) {
        self.model = model
        self.documentWindow = documentWindow
        self.documentWindowNumber = documentWindow?.windowNumber
        super.init()
    }

    /// Starts a presentation of `text` from `documentWindow`, ending any other one first.
    @discardableResult
    static func present(
        text: String,
        startingAt location: Int,
        profile: ReadingProfile,
        documentDirectory: URL?,
        from documentWindow: NSWindow?
    ) -> PresentationWindowController? {
        current?.end()
        let model = PresentationModel(text: text, startingAt: location, profile: profile, documentDirectory: documentDirectory)
        guard model.deck.count >= 2 else { return nil }
        let controller = PresentationWindowController(model: model, documentWindow: documentWindow)
        current = controller
        controller.show()
        return controller
    }

    // MARK: Showing

    func show() {
        let screen = documentWindow?.screen ?? NSScreen.main
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let window = PresentationWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        window.title = String(localized: "Presentation")
        window.isRestorable = false
        window.acceptsMouseMovedEvents = true
        window.delegate = self
        let theme = model.theme
        window.appearance = NSAppearance(named: theme.usesDarkChrome ? .darkAqua : .aqua)
        window.backgroundColor = theme.backgroundColor
        window.contentView = NSHostingView(rootView: PresentationView(model: model, onEnd: { [weak self] in self?.end() }))
        model.announce = { [weak window] message in
            guard let window else { return }
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
                .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
        }
        self.window = window
        installMonitors(for: window)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiated],
            reason: "Presenting slides"
        )
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        model.wake()
        window.toggleFullScreen(nil)
    }

    private func installMonitors(for window: NSWindow) {
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
            guard let self, let window, event.window === window else { return event }
            return self.handle(event) ? nil : event
        }
        let mouse = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self, weak window] event in
            if let window, event.window === window { self?.model.wake() }
            return event
        }
        monitors = [keys, mouse].compactMap { $0 }
    }

    /// A key while presenting. True when it was used.
    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty || modifiers == .shift else { return false }
        return handle(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers ?? "")
    }

    /// The key rules, apart from `NSEvent` so tests can drive them.
    @discardableResult
    func handle(keyCode: UInt16, characters: String) -> Bool {
        switch keyCode {
        case 124, 49, 121: // →, Space, Page Down
            if model.isShowingOverview { return true }
            model.move(by: 1)
        case 123, 116: // ←, Page Up
            if model.isShowingOverview { return true }
            model.move(by: -1)
        case 53: // Esc: the overview first, then the presentation
            if model.isShowingOverview {
                model.isShowingOverview = false
            } else {
                end()
            }
        default:
            guard characters.lowercased() == "g" else { return false }
            model.toggleOverview()
        }
        model.wake()
        return true
    }

    // MARK: Changes and ending

    /// The note this presentation shows changed (a reload, an agent's save).
    func documentTextChanged(_ text: String) {
        model.update(text: text)
    }

    /// Ends the presentation and returns to the document window as it was.
    func end() {
        guard !isEnding else { return }
        isEnding = true
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        model.stopTimers()
        if Self.current === self { Self.current = nil }
        if let window {
            window.delegate = nil
            window.close()
        }
        window = nil
        documentWindow?.makeKeyAndOrderFront(nil)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        // Leaving full screen by the system's own means (the green button, ⌃⌘F) ends it.
        end()
    }

    func windowWillClose(_ notification: Notification) {
        end()
    }
}
