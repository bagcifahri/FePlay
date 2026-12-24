import Foundation

/// Yerinde açılamayan dosyaların geçici kopyaları: Fotoğraflar'dan seçilenler ve başka uygulamaların gönderdikleri.
enum TemporaryCopies {
    static let directory = URL.cachesDirectory.appending(path: "Fotograflar", directoryHint: .isDirectory)

    /// Dosyanın özgün adı korunsun diye her kopya kendi klasörüne konur.
    static func add(_ file: URL, moving: Bool = false) throws -> URL {
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.lastPathComponent)
        if moving {
            try FileManager.default.moveItem(at: file, to: copy)
        } else {
            try FileManager.default.copyItem(at: file, to: copy)
        }
        return copy
    }

    /// Dosyayı yerinde açtırmayan uygulamaların gönderdikleri, iOS tarafından bu klasöre kopyalanır ve orada unutulur.
    static let systemInbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)

    /// iOS'un bıraktığı kopyayı buraya taşır; yerinde açılan dosyaya dokunmaz.
    static func adopt(_ file: URL, from systemInbox: URL = systemInbox) throws -> URL {
        let parent = file.deletingLastPathComponent().resolvingSymlinksInPath().path(percentEncoded: false)
        let inbox = systemInbox.resolvingSymlinksInPath().path(percentEncoded: false)
        func trimmed(_ path: String) -> Substring { path.hasSuffix("/") ? path.dropLast() : path[...] }
        return trimmed(parent) == trimmed(inbox) ? try add(file, moving: true) : file
    }

    /// Kaydedilmeyen dosyalar yer kaplamasın diye bir süre sonra silinir. `kept` çalınan dosyalardır.
    static func removeOld(olderThan age: TimeInterval, except kept: [URL] = []) {
        let kept = Set(kept.map { $0.deletingLastPathComponent().lastPathComponent })
        let fileManager = FileManager.default
        let folders = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in folders where !kept.contains(folder.lastPathComponent) {
            let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            if let created, Date.now.timeIntervalSince(created) > age { try? fileManager.removeItem(at: folder) }
        }
    }
}
