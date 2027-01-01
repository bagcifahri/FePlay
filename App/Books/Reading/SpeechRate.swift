import Foundation

/// Uygulamanın "1,5 kat" gibi hızlarını ses motorunun kendi ölçeğine çevirir.
enum SpeechRate {
    /// Ses motorunun hızı ve okumayı kaç kat hızlandırdığı. Türkçe ve İngilizce seslerle ölçüldü, ikisinde de aynı çıktı.
    private static let table: [(system: Float, speed: Float)] = [
        (0, 0.5), (0.1, 0.59), (0.2, 0.71), (0.3, 0.77), (0.4, 0.91), (0.5, 1), (0.52, 1.08), (0.54, 1.23), (0.56, 1.36),
        (0.58, 1.43), (0.6, 1.59), (0.65, 1.83), (0.7, 2.1), (0.8, 2.8), (0.9, 3.5), (1, 4),
    ]

    /// Ses motorunun kendi başına okuyabildiği en düşük ve en yüksek hız; ötesini `StretchedSpeaker` sağlar.
    static let slowest: Float = 0.5
    static let fastest: Float = 4

    /// Ses motorunun bu hıza en yakın kendi hızı.
    static func natural(_ speed: Float) -> Float { min(fastest, max(slowest, speed)) }

    static func system(_ speed: Float) -> Float {
        guard let next = table.firstIndex(where: { $0.speed >= speed }) else { return table[table.count - 1].system }
        guard next > 0 else { return table[0].system }
        let (low, high) = (table[next - 1], table[next])
        return low.system + (high.system - low.system) * (speed - low.speed) / (high.speed - low.speed)
    }
}
