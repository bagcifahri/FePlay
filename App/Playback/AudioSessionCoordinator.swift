import AVFoundation

@MainActor
protocol AudioSessionControlling: AnyObject {
    /// Arama veya alarm bitti; sistem devam etmeyi uygun görüyorsa `true`.
    var onInterruptionEnded: ((Bool) -> Void)? { get set }
    /// Kulaklık çıkarıldı ya da bağlantısı koptu.
    var onOutputLost: (() -> Void)? { get set }

    func activate()
    func deactivate()
}

@MainActor
final class AudioSessionCoordinator: AudioSessionControlling {
    var onInterruptionEnded: ((Bool) -> Void)?
    var onOutputLost: (() -> Void)?

    private let session = AVAudioSession.sharedInstance()

    init() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            guard
                let type = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
                AVAudioSession.InterruptionType(rawValue: type) == .ended
            else { return }
            let options = AVAudioSession.InterruptionOptions(
                rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            )
            MainActor.assumeIsolated { self?.onInterruptionEnded?(options.contains(.shouldResume)) }
        }
        center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] notification in
            guard
                let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                AVAudioSession.RouteChangeReason(rawValue: reason) == .oldDeviceUnavailable
            else { return }
            MainActor.assumeIsolated { self?.onOutputLost?() }
        }
    }

    func activate() {
        do {
            // Sessiz modda ve ekran kilitliyken de çalar.
            try session.setCategory(.playback)
            try session.setActive(true)
        } catch {
            NSLog("FePlay: ses oturumu açılamadı: %@", String(describing: error))
        }
    }

    func deactivate() {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
