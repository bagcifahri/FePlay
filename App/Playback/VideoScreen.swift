import AVKit
import Observation

/// Videonun görüntüsü ve küçük pencerede (resim içinde resim) oynatılması.
/// Tek bir görüntü katmanı vardır; oynatıcı küçülse veya telefon yan çevrilse de küçük pencere kesilmez.
@MainActor
@Observable
final class VideoScreen: NSObject {
    /// Küçük pencere şu an açılabilir mi?
    private(set) var isPossible = false
    private(set) var isActive = false
    /// VLC'nin çizdiği görüntü küçük pencerede açılamaz.
    private(set) var isExternal = false

    @ObservationIgnored let view = VideoLayerView()
    /// Küçük pencereden uygulamaya dönülünce oynatıcıyı açar.
    @ObservationIgnored var onRestore: (() -> Void)?
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    /// Pencereyi uygulama kapatıyorsa oynatıcı kendiliğinden öne gelmez.
    @ObservationIgnored private var isStopping = false

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// Uygulamadan çıkınca küçük pencere kendiliğinden açılsın mı?
    var startsAutomatically = false {
        didSet {
            controller?.canStartPictureInPictureAutomaticallyFromInline = startsAutomatically
            view.mayEnterPictureInPicture = startsAutomatically && controller != nil
        }
    }

    init(player: AVPlayer?) {
        super.init()
        view.player = player
        guard player != nil, Self.isSupported, let controller = AVPictureInPictureController(playerLayer: view.playerLayer) else { return }
        controller.delegate = self
        self.controller = controller
        observation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            let isPossible = controller.isPictureInPicturePossible
            Task { @MainActor in self?.isPossible = isPossible }
        }
    }

    /// Açılan dosyanın görüntüsü başka bir görünümden geliyorsa onu gösterir; `nil` ise AVPlayer'ınkini.
    func show(_ external: UIView?) {
        view.external = external
        if isExternal != (external != nil) { isExternal = external != nil }
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            controller?.startPictureInPicture()
        }
    }

    func stop() {
        guard isActive else { return }
        isStopping = true
        controller?.stopPictureInPicture()
    }

    private func setActive(_ isActive: Bool) {
        self.isActive = isActive
        isStopping = false
        view.isInPictureInPicture = isActive
    }
}

extension VideoScreen: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { setActive(true) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error
    ) {
        NSLog("FePlay: küçük pencere açılamadı: %@", String(describing: error))
        MainActor.assumeIsolated {
            setActive(false)
            Announcer.say("Küçük pencere açılamadı")
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { setActive(false) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { if !isStopping { onRestore?() } }
        completionHandler(true)
    }
}

final class VideoLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    var player: AVPlayer? {
        didSet { if player !== oldValue { attach() } }
    }

    /// VLC'nin görüntüsü; varsa AVPlayer'ın katmanını örter.
    var external: UIView? {
        didSet {
            guard external !== oldValue else { return }
            oldValue?.removeFromSuperview()
            guard let external else { return }
            external.frame = bounds
            external.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(external)
        }
    }

    var isInPictureInPicture = false {
        didSet { if isInPictureInPicture != oldValue { attach() } }
    }

    /// Uygulamadan çıkarken küçük pencere kendiliğinden açılabilir.
    var mayEnterPictureInPicture = false

    private var isInBackground = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isAccessibilityElement = false
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(enterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(enterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Görüntü ekrana bağlı kalırsa sistem, arka planda videonun sesini de durdurur.
    /// Küçük pencerede ise görüntü arka planda da gereklidir.
    @objc private func enterBackground() {
        isInBackground = true
        guard mayEnterPictureInPicture else { return attach() }
        // Küçük pencere tam bu sırada açılıyor olabilir; görüntü hemen ayrılırsa açılamaz.
        Task {
            try? await Task.sleep(for: .seconds(1))
            attach()
        }
    }

    @objc private func enterForeground() {
        isInBackground = false
        attach()
    }

    private func attach() {
        let wanted = isInBackground && !isInPictureInPicture ? nil : player
        if playerLayer.player !== wanted { playerLayer.player = wanted }
    }
}
