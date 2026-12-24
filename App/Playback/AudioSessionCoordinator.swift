import AVFoundation

@MainActor
protocol AudioSessionControlling: AnyObject {
    /// Arama veya alarm bitti; sistem devam etmeyi uygun görüyorsa `true`.
    var onInterruptionEnded: ((Bool) -> Void)? { get set }
    /// Kulaklık çıkarıldı ya da bağlantısı koptu.
    var onOutputLost: (() -> Void)? { get set }

    /// Oturumu gerekiyorsa açar, sonra `start` çağrılır. Oturum açıksa hemen çağrılır.
    func activate(then start: @escaping @MainActor () -> Void)
    func deactivate()
}

@MainActor
final class AudioSessionCoordinator: AudioSessionControlling {
    var onInterruptionEnded: ((Bool) -> Void)?
    var onOutputLost: (() -> Void)?

    private let session = AVAudioSession.sharedInstance()
    /// Oturum işlemleri yüzlerce milisaniye sürebilir. Ana iş parçacığında yapılırsa VoiceOver donar.
    private let queue = DispatchQueue(label: "app.feplay.ses-oturumu", qos: .userInitiated)
    private(set) var isActive = false

    init() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] notification in
            let info = notification.userInfo
            guard
                let rawType = info?[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: rawType)
            else { return }
            guard type == .ended else {
                // Sistem oturumu kapattı; bir sonraki oynatmada yeniden açılmalı.
                MainActor.assumeIsolated { self?.isActive = false }
                return
            }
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

    /// Her oynatmada yeniden açılmaz: oturumu kurcalamak VoiceOver'ın sesini de keser.
    func activate(then start: @escaping @MainActor () -> Void) {
        guard !isActive else {
            start()
            return
        }
        isActive = true
        queue.async { [weak self, session] in
            var isOpen = true
            do {
                // Sessiz modda ve ekran kilitliyken de çalar.
                try session.setCategory(.playback)
                try session.setActive(true)
            } catch {
                isOpen = false
                NSLog("FePlay: ses oturumu açılamadı: %@", String(describing: error))
            }
            let failed = !isOpen
            DispatchQueue.main.async {
                if failed { self?.isActive = false }
                start()
            }
        }
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        close(attemptsLeft: 5)
    }

    /// VLC sesi biraz geç bırakır; o ana kadar sistem oturumu kapatmaz ve diğer uygulamaların sesi geri gelmez.
    private func close(attemptsLeft: Int) {
        queue.async { [weak self, session] in
            do {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                guard attemptsLeft > 0 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    guard let self, !self.isActive else { return }
                    self.close(attemptsLeft: attemptsLeft - 1)
                }
            }
        }
    }
}
