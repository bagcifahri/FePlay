import SwiftUI
import UIKit

final class ShareViewController: UIViewController {
    private let model = ShareModel(desk: SharedStorage.desk())
    private var isCancelling = false

    override func viewDidLoad() {
        super.viewDidLoad()

        let host = UIHostingController(
            rootView: ShareView(
                model: model,
                onCancel: { [weak self] in
                    self?.cancel()
                },
                onDone: { [weak self] in
                    self?.extensionContext?.completeRequest(returningItems: nil)
                },
                onPlay: { [weak self] in await self?.play() ?? true }
            )
        )
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        Task { await model.importFiles(from: providers, to: SharedStorage.inbox()) }
    }

    /// iOS, paylaşım eklentilerine uygulamalarını açmak için ayrı bir yol sunmuyor.
    /// Bu yüzden eklentinin kendi `UIApplication` nesnesi bulunup bağlantı ondan açılır.
    private func play() async -> Bool {
        guard let link = PlayLink.url(for: model.fileNames) else { return false }
        var responder: UIResponder? = self
        while let current = responder, !(current is UIApplication) { responder = current.next }
        guard let application = responder as? UIApplication else { return false }
        let isOpened = await withCheckedContinuation { continuation in
            application.open(link, options: [:]) { continuation.resume(returning: $0) }
        }
        if isOpened { extensionContext?.completeRequest(returningItems: nil) }
        return isOpened
    }

    private func cancel() {
        guard !isCancelling else { return }
        isCancelling = true
        Task {
            await model.cancel()
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }

    /// VoiceOver'da iki parmakla Z: sürüyorsa vazgeçer, bittiyse kapatır.
    override func accessibilityPerformEscape() -> Bool {
        if case .working = model.phase {
            cancel()
        } else {
            extensionContext?.completeRequest(returningItems: nil)
        }
        return true
    }
}
