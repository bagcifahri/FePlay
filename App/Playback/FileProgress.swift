import Foundation

/// Bir dosyanın neresinde kalındığı ve ne kadar sürdüğü.
struct FileProgress: Equatable {
    let position: Double
    let duration: Double

    /// Uzunluğu bilinmeyen dosyada `nil`. `scale`: kitapta sürelerin okuma hızına göre çarpanı.
    init?(_ entry: PositionStore.Entry?, duration: Double?, scale: Double = 1) {
        guard let duration = duration ?? entry?.duration, duration.isFinite, duration > 0 else { return nil }
        self.duration = max(1, (duration * scale).rounded())
        position = min((entry?.position ?? 0) * scale, self.duration)
    }

    var isStarted: Bool { position >= 1 }
    var percent: Int { Int(position / duration * 100) }

    /// Ekranda: 30 dakika 23 saniye / 40 dakika 10 saniye, %75. Başlanmamış dosyada yalnızca süre.
    var text: String {
        let total = TimeText.spoken(duration)
        return isStarted ? "\(TimeText.spoken(position)) / \(total), %\(percent)" : total
    }

    /// VoiceOver'da: eğik çizgi ve yüzde işareti yerine sözcükler.
    var spoken: String {
        let total = TimeText.spoken(duration)
        return isStarted ? "\(TimeText.spoken(position)), toplam \(total), yüzde \(percent)" : total
    }
}
