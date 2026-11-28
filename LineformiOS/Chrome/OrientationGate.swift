import LineformCore
import SwiftUI
import UIKit

/// Which way the screen may turn (slides spec §5.2). Info.plist lists Portrait and both
/// Landscapes, the most the app ever uses; this gate decides the live set, and the app delegate
/// hands iOS its mask (`application(_:supportedInterfaceOrientationsFor:)`, the only place iOS asks).
///
/// Read and slides may turn sideways; everything else stays upright: Write, Preview, the word menu
/// and every page in it (Files, Settings…) from any mode, first run, an announcement sheet, the
/// scan camera and a picker. The Themes sheet over Read keeps landscape. `DocumentScreen` feeds the
/// gate from the state it already owns; no view reads the device orientation itself.
@MainActor
final class OrientationGate {
    static let shared = OrientationGate()

    init() {
        // `UIDevice.orientation` stays unknown until something asks for orientation events.
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    }

    /// What the screen is showing, as far as turning goes.
    struct Context: Equatable {
        var displayMode: EditorDisplayMode = .write
        var isShowingSlides = false
        var isShowingMenu = false
        var isShowingStyling = false
        var isShowingFirstRun = false
        /// An announcement sheet, the scan camera, a share sheet or a picker is up.
        var isShowingOtherSheet = false
    }

    /// The pure rule.
    static func mask(for context: Context) -> UIInterfaceOrientationMask {
        if context.isShowingSlides { return .allButUpsideDown }
        if context.isShowingFirstRun || context.isShowingMenu || context.isShowingOtherSheet { return .portrait }
        // The Themes sheet over Read keeps Read's landscape (a scrolling layout).
        if context.displayMode == .read { return .allButUpsideDown }
        return .portrait
    }

    private(set) var mask: UIInterfaceOrientationMask = .portrait

    /// Whether the screen is sideways now (the foreground scene's interface orientation).
    var isLandscape: () -> Bool = { OrientationGate.foregroundScene()?.effectiveGeometry.interfaceOrientation.isLandscape ?? false }
    /// Asks iOS to re-read the mask (the root view controller's `setNeedsUpdateOf…`).
    var invalidate: () -> Void = {
        guard let scene = OrientationGate.foregroundScene() else { return }
        for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }
    /// Turns the screen upright at once (a sideways Read switched to Write, or ⋯ opened).
    var requestPortrait: () -> Void = {
        OrientationGate.foregroundScene()?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
    }

    /// Which landscape the phone itself is held in, as an interface orientation (the device's
    /// landscape left is the interface's landscape right), or nil when it is upright or flat.
    var heldLandscape: () -> UIInterfaceOrientationMask? = {
        switch UIDevice.current.orientation {
        case .landscapeLeft: return .landscapeRight
        case .landscapeRight: return .landscapeLeft
        default: return nil
        }
    }
    /// Turns the screen to the given landscape at once (Read opened while the phone is sideways).
    var requestLandscape: (UIInterfaceOrientationMask) -> Void = { target in
        OrientationGate.foregroundScene()?.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
    }

    /// The screen's state changed: a new mask goes to iOS, and a sideways screen whose new mask is
    /// portrait only turns upright. When the new mask allows landscape and the phone is already
    /// held sideways (Write switched to Read, slides opened), the screen turns to match at once;
    /// iOS would otherwise wait for the next physical turn.
    func update(_ context: Context) {
        let newMask = Self.mask(for: context)
        guard newMask != mask else { return }
        mask = newMask
        invalidate()
        let allowsLandscape = newMask.contains(.landscapeLeft) || newMask.contains(.landscapeRight)
        if !allowsLandscape, isLandscape() {
            requestPortrait()
        } else if allowsLandscape, !isLandscape(), let held = heldLandscape(), newMask.contains(held) {
            requestLandscape(held)
        }
    }

    private static func foregroundScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// The app delegate, for the one question iOS asks about orientation.
final class LineformiOSAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationGate.shared.mask }
    }
}
