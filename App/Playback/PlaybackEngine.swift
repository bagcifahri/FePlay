import AVFoundation
import UIKit

struct MediaDetails: Equatable {
    var duration: Double
    var hasVideo = false
    var artist: String?
    var artwork: UIImage?
}

enum PlaybackEvent: Equatable {
    case ready(MediaDetails)
    case time(Double)
    case playing(Bool)
    /// `boundary` ile verilen konuma gelindi.
    case boundary
    case finished
    case failed
}

/// Dosyayı gerçekten çalan parça. İleride MKV gibi türler için ikinci bir motor eklenebilir.
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((PlaybackEvent) -> Void)? { get set }
    var rate: Float { get set }
    /// 0 ile 1 arası; telefonun ses düzeyine dokunmaz.
    var volume: Float { get set }
    /// Oynarken bu konuma gelince `.boundary` bildirilir.
    var boundary: Double? { get set }
    var playsVideoInBackground: Bool { get set }
    /// Görüntüyü ekrana bağlamak için.
    var videoPlayer: AVPlayer? { get }

    /// Dosyayı hazırlar ama başlatmaz; hazır olunca `.ready` bildirir.
    func load(_ url: URL, startAt position: Double)
    func play()
    func pause()
    func seek(to position: Double)
    func unload()
}
