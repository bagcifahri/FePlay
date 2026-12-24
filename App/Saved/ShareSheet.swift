import SwiftUI
import UIKit

struct ShareRequest: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Sistemin paylaşma ekranı.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        controller.completionWithItemsHandler = { activity, isCompleted, _, _ in
            // Seçilen bir uygulamadan vazgeçilince paylaşma ekranı açık kalır.
            if isCompleted || activity == nil { onFinish() }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
