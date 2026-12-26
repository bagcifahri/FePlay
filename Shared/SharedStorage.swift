import Foundation

/// Uygulama ile paylaşım eklentisinin birlikte kullandığı alan.
enum SharedStorage {
    static let baseGroupIdentifier = "group.app.feplay.player"

    /// Denenecek grup adları: önce imzadaki gerçek adlar, en son değiştirilmemiş ad.
    static func candidateGroups(profile: SigningProfile?) -> [String] {
        let signed = (profile?.appGroups ?? []).filter {
            $0 == baseGroupIdentifier || $0.hasPrefix(baseGroupIdentifier + ".")
        }
        return signed.contains(baseGroupIdentifier) ? signed : signed + [baseGroupIdentifier]
    }

    static func containerURL() -> URL? {
        for group in candidateGroups(profile: .embedded()) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                return url
            }
        }
        return nil
    }

    static func desk() -> ShareDesk? { containerURL().map(ShareDesk.init) }

    /// Ortak alana ulaşılamıyorsa `nil` döner; çağıran taraf bunu kullanıcıya söylemelidir.
    static func inbox() -> Inbox? {
        guard let container = containerURL() else { return nil }
        // Klasörün adı değişmemeli: 0.9.1 ve öncesinde "Gelenler"de kalan dosyalar da buradan taşınır.
        return try? Inbox(directory: container.appending(path: "Gelenler", directoryHint: .isDirectory))
    }
}
