import Foundation

/// Yedeğin içeriği. Tam yedek bir klasördür: `yedek.json` ve `Dosyalar/<kimlik>/<özgün ad>`.
/// Yalnızca kayıtların yedeği tek bir JSON dosyasıdır.
struct Backup: Codable, Sendable {
    enum Failure: LocalizedError {
        case notABackup, tooNew

        var errorDescription: String? {
            switch self {
            case .notABackup: "Bu bir FePlay yedeği değil ya da yedek bozulmuş."
            case .tooNew: "Bu yedek FePlay'in daha yeni bir sürümüyle alınmış. Önce FePlay'i güncelle."
            }
        }
    }

    static let currentVersion = 1
    static let listName = "yedek.json"
    static let filesFolder = "Dosyalar"

    var version = Self.currentVersion
    var createdAt = Date.now
    /// Ayarlar kendi biçimiyle saklanır; böylece eski yedekte olmayan ayarlar varsayılan değerini alır.
    let settings: Data
    /// 0.8.0'dan önceki yedeklerde yok.
    let fileSettings: [String: FileSettings]?
    let sort: SavedSort
    let items: [SavedItem]
    let folders: [SavedFolder]
    /// 0.7.0'dan önceki yedeklerde yok.
    let playlists: [Playlist]?
    let bookmarks: [String: [Bookmark]]
    let positions: [String: PositionStore.Entry]

    // MARK: Yazma

    static let directory = FileManager.default.temporaryDirectory.appending(path: "Yedekler", directoryHint: .isDirectory)

    static func removeLeftovers() { try? FileManager.default.removeItem(at: directory) }

    /// `files` verilirse tam yedek yazılır. Aynı diskte olduğu için hazırlanan kopyalar yer kaplamaz.
    func write(files: LibraryFiles?, to directory: URL = Self.directory) throws -> URL {
        let fileManager = FileManager.default
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let name = "FePlay yedeği \(Self.stamp(createdAt))"
        let data = try JSONEncoder().encode(self)
        guard let files else {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            let list = folder.appending(path: "\(name).json")
            try data.write(to: list)
            return list
        }
        let package = folder.appending(path: name, directoryHint: .isDirectory)
        do {
            try fileManager.createDirectory(at: package, withIntermediateDirectories: true)
            for item in items {
                let target = package.appending(path: "\(Self.filesFolder)/\(item.id.uuidString)", directoryHint: .isDirectory)
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                try fileManager.copyItem(at: files.url(item.id, item.fileName), to: target.appending(path: item.fileName))
            }
            // Liste en son yazılır; yarım kalan bir klasör yedek sayılmaz.
            try data.write(to: package.appending(path: Self.listName))
        } catch {
            try? fileManager.removeItem(at: folder)
            throw error
        }
        return package
    }

    private static func stamp(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02d %02d.%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0
        )
    }

    // MARK: Okuma

    /// Seçilen klasörü ya da dosyayı okur. Klasörse medya dosyalarının yerini de döner.
    static func read(_ url: URL) throws -> (backup: Backup, files: URL?) {
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let list = isFolder ? url.appending(path: listName) : url
        struct Header: Decodable { let version: Int }
        guard let data = try? Data(contentsOf: list), let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw Failure.notABackup
        }
        guard header.version <= currentVersion else { throw Failure.tooNew }
        guard let backup = try? JSONDecoder().decode(Backup.self, from: data) else { throw Failure.notABackup }
        return (backup, isFolder ? url.appending(path: filesFolder, directoryHint: .isDirectory) : nil)
    }
}
