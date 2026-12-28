import Foundation

/// Paylaşım sonucunun kullanıcıya söylenen hâli.
enum ShareText {
    static func title(_ summary: ShareModel.Summary) -> String {
        switch (summary.added, summary.existing) {
        case (0, 0): summary.failures.count > 1 ? "Dosyalar eklenemedi" : "Dosya eklenemedi"
        case (0, 1): "Bu dosya zaten eklenmiş"
        case (0, _): "Bu dosyalar zaten eklenmiş"
        case (1, _): "Dosya eklendi"
        default: "\(summary.added) dosya eklendi"
        }
    }

    static func detail(_ summary: ShareModel.Summary, folder: String? = nil, playlists: [String] = []) -> String {
        if summary.added + summary.existing == 0 {
            return summary.failures.isEmpty ? "Paylaşılan içerikte dosya yok." : "Nedenini aşağıda görebilirsin."
        }
        var parts: [String] = []
        if summary.added > 0, summary.existing > 0 { parts.append("\(summary.existing) dosya zaten oradaydı, yeniden eklenmedi.") }
        if !summary.failures.isEmpty { parts.append("\(summary.failures.count) dosya eklenemedi.") }
        let places = [
            folder.map { "\($0) klasörüne" },
            playlists.isEmpty ? nil : "\(list(playlists)) \(playlists.count == 1 ? "listesine" : "listelerine")",
        ].compactMap { $0 }
        parts.append(places.isEmpty
            ? "FePlay'i açtığında Kaydedilenler'de bulabilirsin."
            : "FePlay'i açtığında \(places.joined(separator: ", ayrıca ")) eklenecek.")
        return parts.joined(separator: " ")
    }

    /// "Spor, Yolculuk ve Akşam"
    static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return "\(names.dropLast().joined(separator: ", ")) ve \(last)"
    }

    static func reason(_ reason: ShareModel.Failure.Reason) -> String {
        switch reason {
        case .notSupported: "Bu dosya türü desteklenmiyor. Ses, video, PDF, EPUB, Word ve metin dosyaları eklenebilir."
        case .noSpace: "iPhone'da yeterli boş yer yok."
        case .notDownloaded: "Dosya indirilemedi. İnternet bağlantını denetle."
        case .unreadable: "Dosya okunamadı."
        }
    }
}
