import SwiftUI

/// VoiceOver'ın "iki parmakla Z" hareketini içindeki her öğe için yakalar.
/// SwiftUI'ın `.accessibilityAction(.escape)` eylemi bir kapsayıcıya eklenince telefonda çalışmadı;
/// VoiceOver hareketi öğeden yukarı doğru taşıdığı için burada UIKit düzeyinde karşılanır.
struct EscapeHost<Content: View>: UIViewControllerRepresentable {
    let onEscape: () -> Void
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> EscapeController<Content> {
        let controller = EscapeController(rootView: content)
        controller.view.backgroundColor = .clear
        controller.onEscape = onEscape
        return controller
    }

    func updateUIViewController(_ controller: EscapeController<Content>, context: Context) {
        controller.onEscape = onEscape
        controller.rootView = content
    }
}

final class EscapeController<Content: View>: UIHostingController<Content> {
    var onEscape: (() -> Void)?

    override func accessibilityPerformEscape() -> Bool {
        guard let onEscape else { return false }
        onEscape()
        return true
    }
}
