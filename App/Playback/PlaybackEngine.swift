import AVFoundation
import UIKit

struct MediaDetails: Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.duration == b.duration && a.isDurationExact == b.isDurationExact && a.hasVideo == b.hasVideo
            && a.artist == b.artist && a.artwork === b.artwork && a.book === b.book
    }

    var duration: Double
    /// Dosyadan kesin okundu; oynatıcının tahmini bunun yerine geçmez.
    var isDurationExact = false
    var hasVideo = false
    var artist: String?
    var artwork: UIImage?
    /// Kitaplarda okunan yazı.
    var book: Book?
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
    /// Belge taranmış; sayfalarındaki yazı okunuyor.
    case scanning(done: Int, count: Int)
    /// Dosya açılamadı; nedeni kullanıcıya söylenir.
    case rejected(String)
    /// Oynatma, kullanıcının düzeltebileceği bir nedenle durdu.
    case problem(String)
    /// Oynatma sürüyor, ama kullanıcının bilmesi gereken bir şey var.
    case notice(String)
    /// Kitapta bu kadar harf okundu. `seconds`, 1 kat hızda süreceği zamandır.
    case read(characters: Int, seconds: Double)
}

/// Dosyayı gerçekten çalan parça: iOS'un kendi oynatıcısı (`AVPlayerEngine`), VLC (`VLCEngine`)
/// ya da kitapları okuyan `BookEngine`. Uygulama üçünü `MediaEngine` üzerinden kullanır.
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
    /// Yalnızca kitaplarda.
    var speech: SpeechSettings { get set }
    /// PDF'in kendi yazısı yerine sayfa resimleri okunsun mu? Bir sonraki `load`da geçerli olur.
    var readsPageImages: Bool { get set }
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

extension PlaybackEngine {
    var speech: SpeechSettings {
        get { SpeechSettings() }
        set {}
    }
    var readsPageImages: Bool {
        get { false }
        set {}
    }
}
