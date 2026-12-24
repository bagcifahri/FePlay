import Foundation

/// Ekolayzerin hazır ayarı, kullanıcının kendi ayarı ve ses yükseltme.
struct EqualizerSettings: Codable, Equatable, Sendable {
    enum Preset: String, Codable, CaseIterable, Sendable {
        case flat, speech, bass, treble, music, soft, custom

        var title: String {
            switch self {
            case .flat: "Kapalı"
            case .speech: "Konuşma"
            case .bass: "Güçlü bas"
            case .treble: "Güçlü tiz"
            case .music: "Müzik"
            case .soft: "Yumuşak"
            case .custom: "Kendi ayarım"
            }
        }

        /// `frequencies` sırasıyla, desibel.
        fileprivate var gains: [Double] {
            switch self {
            case .flat, .custom: EqualizerSettings.flatGains
            case .speech: [-8, -6, -3, 0, 2, 4, 5, 4, 1, -2]
            case .bass: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]
            case .treble: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]
            case .music: [4, 3, 1, 0, -1, -1, 0, 2, 3, 4]
            case .soft: [0, 0, 0, 0, 0, -1, -2, -4, -5, -6]
            }
        }
    }

    /// Kısık kayıtlar için; değeri desibeldir.
    enum Boost: Int, Codable, CaseIterable, Sendable {
        case off = 0, medium = 4, high = 8

        var title: String {
            switch self {
            case .off: "Yok"
            case .medium: "Orta"
            case .high: "Yüksek"
            }
        }
    }

    static let frequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandCount = 10
    static let limits = -12.0...12.0
    fileprivate static let flatGains = [Double](repeating: 0, count: bandCount)

    var preset: Preset
    var boost: Boost
    private var custom = Self.flatGains

    init(preset: Preset = .flat, boost: Boost = .off) {
        self.preset = preset
        self.boost = boost
    }

    var gains: [Double] {
        guard preset == .custom else { return preset.gains }
        // Yedekten gelen değerler bozuk olabilir.
        guard custom.count == Self.bandCount else { return Self.flatGains }
        return custom.map { min(max($0, Self.limits.lowerBound), Self.limits.upperBound) }
    }

    /// Kapalıyken ses hiç işlenmez.
    var isActive: Bool { boost != .off || gains.contains { $0 != 0 } }

    /// Bir bandı değiştirince o anki ayar, kullanıcının kendi ayarının başlangıcı olur.
    mutating func set(_ gain: Double, forBand index: Int) {
        var gains = gains
        guard gains.indices.contains(index) else { return }
        gains[index] = min(max(gain.rounded(), Self.limits.lowerBound), Self.limits.upperBound)
        custom = gains
        preset = .custom
    }

    /// Bantların arasındaki bir frekansın düzeyi.
    func gain(at frequency: Double) -> Double {
        let gains = gains
        let frequencies = Self.frequencies
        guard frequency > frequencies[0] else { return gains[0] }
        guard let upper = frequencies.firstIndex(where: { $0 >= frequency }) else { return gains[gains.count - 1] }
        let (low, high) = (frequencies[upper - 1], frequencies[upper])
        let share = log(frequency / low) / log(high / low)
        return gains[upper - 1] + (gains[upper] - gains[upper - 1]) * share
    }
}

extension EqualizerSettings {
    /// "Konuşma, ses yükseltme orta" gibi.
    var summary: String {
        switch (preset, boost) {
        case (_, .off): preset.title
        case (.flat, _): "Ses yükseltme \(boost.title.lowercased())"
        default: "\(preset.title), ses yükseltme \(boost.title.lowercased())"
        }
    }

    static func shortName(of frequency: Double) -> String {
        frequency < 1000 ? "\(Int(frequency)) Hz" : "\(Int(frequency / 1000)) kHz"
    }

    static func spokenName(of frequency: Double) -> String {
        let name = frequency < 1000 ? "\(Int(frequency)) hertz" : "\(Int(frequency / 1000)) kilohertz"
        let region = switch frequency {
        case ..<200: "bas"
        case ..<3000: "orta"
        default: "tiz"
        }
        return "\(name), \(region)"
    }

    static func shortText(_ gain: Double) -> String {
        let value = Int(gain.rounded())
        return "\(value > 0 ? "+" : value < 0 ? "−" : "")\(abs(value)) dB"
    }

    static func spokenText(_ gain: Double) -> String {
        let value = Int(gain.rounded())
        return "\(value > 0 ? "artı " : value < 0 ? "eksi " : "")\(abs(value)) desibel"
    }
}
