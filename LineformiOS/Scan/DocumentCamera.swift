import SwiftUI
import UIKit
import VisionKit

/// Apple's document camera (VisionKit, the screen Notes uses) in SwiftUI. It finds the page
/// edges, straightens each photo, counts the pages on its thumbnail and offers retake and delete;
/// all of that is Apple's. Lineform only hears how it ended.
struct DocumentCamera: UIViewControllerRepresentable {
    /// How the camera closed.
    enum Outcome {
        /// Save: the pages, read one at a time by `ScanFlow`.
        case saved(any ScanPageSource)
        case cancelled
        case failed
    }

    var onFinish: (Outcome) -> Void

    /// False in the Simulator and on devices without a camera: the + then makes a document
    /// straight away, as before.
    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {
        context.coordinator.onFinish = onFinish
    }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        var onFinish: (Outcome) -> Void

        init(onFinish: @escaping (Outcome) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(scan.pageCount > 0 ? .saved(CameraScanPages(scan: scan)) : .cancelled)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(.cancelled)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(.failed)
        }
    }
}

/// The pages a scan holds, handed out one photo at a time. Lineform never writes them anywhere:
/// each is made when its page is read and released as soon as that page is done.
protocol ScanPageSource: Sendable {
    var pageCount: Int { get }
    /// The photo of page `index`, or nil when it cannot be had.
    func image(at index: Int) -> CGImage?
}

/// VisionKit's scan. `VNDocumentCameraScan` is immutable once the camera hands it over, so it is
/// read from the recognizer's background task.
final class CameraScanPages: ScanPageSource, @unchecked Sendable {
    private let scan: VNDocumentCameraScan

    init(scan: VNDocumentCameraScan) {
        self.scan = scan
    }

    var pageCount: Int { scan.pageCount }

    func image(at index: Int) -> CGImage? {
        guard index >= 0, index < scan.pageCount else { return nil }
        return autoreleasepool { scan.imageOfPage(at: index).cgImage }
    }
}
