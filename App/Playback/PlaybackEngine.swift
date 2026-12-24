import AVFoundation
import UIKit

struct MediaDetails: Equatable {
    var duration: Double
    /// Dosyadan kesin okundu; oynatıcının tahmini bunun yerine geçmez.
    var isDurationExact = false
    var hasVideo = false
    var artist: String?
    var artwork: UIImage?
}

enum PlaybackEvent: Equatable {
    case ready(MediaDetails)
    case time(Double)
    /// Uzunluğu baştan bilinmeyen dosyanın uzunluğu öğrenildi ya da düzeldi.
    case duration(Double)
    case playing(Bool)
    /// `boundary` ile verilen konuma gelindi.
    case boundary
    case finished
    case failed
}

/// Dosyayı gerçekten çalan parça: iOS'un kendi oynatıcısı (`AVPlayerEngine`) ya da VLC (`VLCEngine`).
/// Uygulama ikisini `MediaEngine` üzerinden kullanır.
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((PlaybackEvent) -> Void)? { get set }
    var rate: Float { get set }
    /// 0 ile 1 arası; telefonun ses düzeyine dokunmaz.
    var volume: Float { get set }
    /// Oynarken bu konuma gelince `.boundary` bildirilir.
    var boundary: Double? { get set }
    var playsVideoInBackground: Bool { get set }
    var equalizer: EqualizerSettings { get set }
    /// Görüntüyü ekrana bağlamak için.
    var videoPlayer: AVPlayer? { get }
    /// Açık dosyanın görüntüsü `videoPlayer`dan gelmiyorsa onu çizen görünüm.
    var videoView: UIView? { get }

    /// Dosyayı hazırlar ama başlatmaz; hazır olunca `.ready` bildirir.
    func load(_ url: URL, startAt position: Double)
    func play()
    func pause()
    func seek(to position: Double)
    func unload()
}
