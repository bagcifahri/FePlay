import Foundation

/// Sürelerin ekranda ve VoiceOver'da gösterilişi.
enum TimeText {
    /// 3:12 veya 1:02:03
    static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds)) : 0
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// 3 dakika 12 saniye
    static func spoken(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(0, seconds.rounded(.down)) : 0
        return Duration.seconds(total).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}

enum RateText {
    private static func number(_ rate: Float) -> String {
        Double(rate).formatted(.number.precision(.fractionLength(0...2)))
    }

    static func short(_ rate: Float) -> String { "\(number(rate))x" }
    static func spoken(_ rate: Float) -> String { "\(number(rate)) kat" }

    // Kitapta hızın yanında dakikada kaç sözcük okunduğu da söylenir.
    static func short(_ rate: Float, wordsPerMinute words: Int) -> String { "\(short(rate)) · \(words) kelime/dk" }
    static func spoken(_ rate: Float, wordsPerMinute words: Int) -> String { "\(spoken(rate)), dakikada \(words) kelime" }
}
