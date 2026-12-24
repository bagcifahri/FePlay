import UIKit

/// Dışarıdan dosya açılırken ekranda kalmış bir pencere varsa kapatır; yoksa iOS oynatıcıyı gösteremez.
@MainActor
enum PresentedScreen {
    static func dismiss() async {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let root = window?.rootViewController, root.presentedViewController != nil else { return }
        await withCheckedContinuation { continuation in
            root.dismiss(animated: false) { continuation.resume() }
        }
        // SwiftUI pencerenin kapandığını bir sonraki turda öğrenir.
        try? await Task.sleep(for: .milliseconds(300))
    }
}
