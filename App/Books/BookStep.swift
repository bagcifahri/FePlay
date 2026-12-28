import Foundation

/// Kitapta ileri ve geri giderken ne kadar gidileceği.
enum BookStep: String, Codable, CaseIterable, Sendable {
    case sentence, paragraph, page, chapter, bookmark, seconds15, seconds30, seconds60

    var title: String {
        switch self {
        case .sentence: "Cümle"
        case .paragraph: "Paragraf"
        case .page: "Sayfa"
        case .chapter: "Bölüm"
        case .bookmark: "Yer işareti"
        case .seconds15: "15 saniye"
        case .seconds30: "30 saniye"
        case .seconds60: "60 saniye"
        }
    }

    /// Süreyle gidilmiyorsa `nil`.
    var seconds: Double? {
        switch self {
        case .seconds15: 15
        case .seconds30: 30
        case .seconds60: 60
        default: nil
        }
    }

    /// İleri ve geri düğmelerinin adı.
    func label(isForward: Bool) -> String {
        if seconds != nil { return "\(title) \(isForward ? "ileri" : "geri")" }
        return "\(isForward ? "Sonraki" : "Önceki") \(title.lowercased(with: Locale(identifier: "tr_TR")))"
    }
}
