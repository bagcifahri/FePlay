import CryptoKit
import Foundation

/// Sayfa resimlerinden okunan yazılar. Kalın bir kitabın sayfalarını okumak dakikalar sürer; bir kez okunur,
/// yarıda kalırsa kaldığı sayfadan sürer.
struct ScanStore: Sendable {
    /// Bir belgenin okunan sayfaları. Her sayfa satır satırdır; boş satır paragrafın bittiği yerdir.
    typealias Pages = [Int: [String]]

    private struct Record: Codable {
        let version: Int
        let pages: Pages
    }

    static let shared = ScanStore(directory: .applicationSupportDirectory.appending(path: "Taranan yazilar", directoryHint: .isDirectory))
    /// Tanıma değişirse artırılır; eski kayıtlar o zaman yeniden okunur.
    private static let version = 1
    private static let limit = 200

    let directory: URL

    /// Dosyayı yer işaretlerindeki gibi adı ve boyutuyla tanır.
    func pages(of fingerprint: String) -> Pages {
        let file = file(of: fingerprint)
        guard
            let data = try? Data(contentsOf: file), let record = try? JSONDecoder().decode(Record.self, from: data),
            record.version == Self.version
        else { return [:] }
        // En son açılanlar silinmesin.
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path(percentEncoded: false))
        return record.pages
    }

    func save(_ pages: Pages, of fingerprint: String) {
        do {
            let isNew = !FileManager.default.fileExists(atPath: directory.path(percentEncoded: false))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if isNew {
                var directory = directory
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? directory.setResourceValues(values)
            }
            try JSONEncoder().encode(Record(version: Self.version, pages: pages)).write(to: file(of: fingerprint), options: .atomic)
            removeOldest()
        } catch {
            // Saklanamayan yazı yine okunur; yalnızca bir sonraki açılışta sayfalar yeniden taranır.
            NSLog("FePlay: taranan yazı saklanamadı: %@", String(describing: error))
        }
    }

    private func file(of fingerprint: String) -> URL {
        let name = SHA256.hash(data: Data(fingerprint.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(name).json")
    }

    private func removeOldest() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        guard files.count > Self.limit else { return }
        let dated = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - Self.limit) { try? FileManager.default.removeItem(at: file) }
    }
}
