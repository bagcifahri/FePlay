import AVFoundation
import SwiftUI
import VisionKit

/// iOS'un belge tarama kamerası. Kâğıdı kendisi bulur, çeker ve düzeltir; VoiceOver'a da yol gösterir.
struct DocumentCamera: UIViewControllerRepresentable {
    enum Outcome {
        case pages(VNDocumentCameraScan)
        case cancelled
        case failed(Error)
    }

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }
    /// İzin daha önce geri çevrildiyse iOS yeniden sormaz.
    static var isDenied: Bool { [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) }

    let onFinish: (Outcome) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onFinish: (Outcome) -> Void

        init(onFinish: @escaping (Outcome) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(.pages(scan))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish(.cancelled) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(.failed(error))
        }
    }
}
