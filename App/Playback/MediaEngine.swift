import AVFoundation
import UIKit

/// Kitapları okutur; diğer dosyaları önce iOS'un kendi oynatıcısıyla açar, olmuyorsa (MKV, AVI, WMA gibi) VLC'ye geçer.
@MainActor
final class MediaEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?

    var rate: Float = 1 { didSet { engines.forEach { $0.rate = rate } } }
    var volume: Float = 1 { didSet { engines.forEach { $0.volume = volume } } }
    var boundary: Double? { didSet { active.boundary = boundary } }
    var playsVideoInBackground = true { didSet { engines.forEach { $0.playsVideoInBackground = playsVideoInBackground } } }
    var equalizer = EqualizerSettings() { didSet { engines.forEach { $0.equalizer = equalizer } } }
    var speech = SpeechSettings() { didSet { book?.speech = speech } }
    var readsPageImages = false { didSet { book?.readsPageImages = readsPageImages } }

    var videoPlayer: AVPlayer? { apple.videoPlayer }
    var videoView: UIView? { active.videoView }

    private let apple: AVPlayerEngine
    /// VLC ve kitap okuyucu yalnızca gerekince kurulur.
    private var vlc: VLCEngine?
    private var book: BookEngine?
    private var active: PlaybackEngine
    private var url: URL?
    private var position = 0.0

    private var engines: [PlaybackEngine] { ([apple, vlc, book] as [PlaybackEngine?]).compactMap { $0 } }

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
        if MediaItem.Kind(fileExtension: url.pathExtension) == .book {
            activate(bookEngine())
        }
        active.load(url, startAt: position)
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
        activate(apple)
    }

    private func activate(_ engine: PlaybackEngine) {
        active.boundary = nil
        active = engine
        engine.boundary = boundary
    }

    private func bookEngine() -> BookEngine {
        if let book { return book }
        let engine = BookEngine()
        book = engine
        engine.speech = speech
        engine.readsPageImages = readsPageImages
        connect(engine)
        return engine
    }

    private func vlcEngine() -> VLCEngine {
        if let vlc { return vlc }
        let engine = VLCEngine()
        vlc = engine
        connect(engine)
        return engine
    }

    /// Sonradan kurulan motor da o anki ayarları alır; yalnızca çalan motorun bildirimleri iletilir.
    private func connect(_ engine: PlaybackEngine) {
        engine.rate = rate
        engine.volume = volume
        engine.playsVideoInBackground = playsVideoInBackground
        engine.equalizer = equalizer
        engine.onEvent = { [weak self, weak engine] event in
            if let self, let engine, self.active === engine { self.onEvent?(event) }
        }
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
        let engine = vlcEngine()
        // Çalarken geçiliyorsa ekran, VLC başlayana dek "çalıyor" demesin.
        onEvent?(.playing(false))
        apple.unload()
        activate(engine)
        engine.load(url, startAt: position)
    }
}
