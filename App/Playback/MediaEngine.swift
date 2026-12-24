import AVFoundation
import UIKit

/// Dosyayı önce iOS'un kendi oynatıcısıyla açar; olmuyorsa (MKV, AVI, WMA gibi) VLC'ye geçer.
@MainActor
final class MediaEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?

    var rate: Float = 1 {
        didSet {
            apple.rate = rate
            vlc?.rate = rate
        }
    }
    var volume: Float = 1 {
        didSet {
            apple.volume = volume
            vlc?.volume = volume
        }
    }
    var boundary: Double? { didSet { active.boundary = boundary } }
    var playsVideoInBackground = true {
        didSet {
            apple.playsVideoInBackground = playsVideoInBackground
            vlc?.playsVideoInBackground = playsVideoInBackground
        }
    }
    var equalizer = EqualizerSettings() {
        didSet {
            apple.equalizer = equalizer
            vlc?.equalizer = equalizer
        }
    }

    var videoPlayer: AVPlayer? { apple.videoPlayer }
    var videoView: UIView? { active.videoView }

    private let apple: AVPlayerEngine
    /// Yalnızca gerekince kurulur; çoğu kullanıcının dosyaları VLC'ye hiç ihtiyaç duymaz.
    private var vlc: VLCEngine?
    private var active: PlaybackEngine
    private var url: URL?
    private var position = 0.0

    init() {
        let apple = AVPlayerEngine()
        self.apple = apple
        active = apple
        apple.onEvent = { [weak self] in self?.handleApple($0) }
    }

    /// Açık dosyayı VLC mi oynatıyor?
    var usesVLC: Bool { active === vlc }

    func load(_ url: URL, startAt position: Double) {
        unload()
        self.url = url
        self.position = position
        apple.load(url, startAt: position)
    }

    func play() { active.play() }
    func pause() { active.pause() }

    func seek(to position: Double) {
        self.position = position
        active.seek(to: position)
    }

    func unload() {
        url = nil
        active.unload()
        active.boundary = nil
        active = apple
        apple.boundary = boundary
    }

    private func handleApple(_ event: PlaybackEvent) {
        guard active === apple else { return }
        switch event {
        case .failed:
            if let url { switchToVLC(url) }
            return
        case let .time(time): position = time
        default: break
        }
        onEvent?(event)
    }

    /// Dosya açılırken de, çalarken iOS'un oynatıcısı pes edince de kullanılır.
    private func switchToVLC(_ url: URL) {
        let engine = vlc ?? VLCEngine()
        if vlc == nil {
            vlc = engine
            engine.rate = rate
            engine.volume = volume
            engine.playsVideoInBackground = playsVideoInBackground
            engine.equalizer = equalizer
            engine.onEvent = { [weak self, weak engine] event in
                if let self, let engine, self.active === engine { self.onEvent?(event) }
            }
        }
        // Çalarken geçiliyorsa ekran, VLC başlayana dek "çalıyor" demesin.
        onEvent?(.playing(false))
        active = engine
        apple.unload()
        apple.boundary = nil
        engine.boundary = boundary
        engine.load(url, startAt: position)
    }
}
