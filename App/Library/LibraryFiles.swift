import Foundation

/// Kaydedilenler'in diskteki yeri. Her dosya, özgün adıyla kendi klasöründe durur:
/// `Kaydedilenler/<kimlik>/<özgün ad>`. Yeniden adlandırma yalnızca görünen adı değiştirir;
/// böylece çalan dosyanın yeri hiç oynamaz ve kalınan konum kaybolmaz.
struct LibraryFiles: Sendable {
    let directory: URL

    private static let partialExtension = "yarim"

    func url(_ id: UUID, _ fileName: String) -> URL {
        folder(id).appending(path: fileName, directoryHint: .notDirectory)
    }

    /// Dosyayı kopyalar ve boyutunu döner. Yarıda kalan kopya listede hiç görünmez.
    func add(copying source: URL, id: UUID) throws -> Int64 {
        let fileManager = FileManager.default
        let partial = directory.appending(path: "\(id.uuidString).\(Self.partialExtension)", directoryHint: .isDirectory)
        do {
            try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)
            try source.withSecurityScope { source in
                try fileManager.copyItem(at: source, to: partial.appending(path: source.lastPathComponent))
            }
            try fileManager.moveItem(at: partial, to: folder(id))
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
        return Self.size(of: url(id, source.lastPathComponent))
    }

    func remove(_ id: UUID) throws {
        do {
            try FileManager.default.removeItem(at: folder(id))
        } catch CocoaError.fileNoSuchFile {
            // Zaten yok; istenen sonuç bu.
        }
    }

    func exists(_ item: SavedItem) -> Bool {
        FileManager.default.fileExists(atPath: url(item.id, item.fileName).path(percentEncoded: false))
    }

    /// Yarım kalmış kopyaları siler; varsa `true` döner.
    func removePartialCopies() -> Bool {
        let partials = contents().filter { $0.pathExtension == Self.partialExtension }
        for folder in partials { try? FileManager.default.removeItem(at: folder) }
        return !partials.isEmpty
    }

    /// Adı ve boyutu aynı iki dosyanın başını, ortasını ve sonunu karşılaştırır.
    /// Dosyalardan biri okunamıyorsa farklı olduğu söylenemez.
    static func haveSameContents(_ first: URL, _ second: URL, size: Int64) -> Bool {
        let length = 64 * 1024
        func sample(_ url: URL) -> [Data]? {
            url.withSecurityScope { url in
                guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
                defer { try? file.close() }
                let offsets = [0, max(0, size / 2), max(0, size - Int64(length))]
                return try? offsets.map { offset in
                    try file.seek(toOffset: UInt64(offset))
                    return try file.read(upToCount: length) ?? Data()
                }
            }
        }
        guard let first = sample(first), let second = sample(second) else { return true }
        return first == second
    }

    /// Diskte olup listede olmayan dosyalar. Liste bozulsa bile hiçbir dosya kaybolmaz.
    func unlisted(known: Set<UUID>) -> [SavedItem] {
        contents().compactMap { folder -> SavedItem? in
            guard
                let id = UUID(uuidString: folder.lastPathComponent), !known.contains(id),
                let file = try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
                ).first
            else { return nil }
            let added = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            return SavedItem(id: id, fileName: file.lastPathComponent, size: Self.size(of: file), addedAt: added ?? .now)
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Paylaşma

    private static let sharedDirectory = FileManager.default.temporaryDirectory
        .appending(path: "Paylasilanlar", directoryHint: .isDirectory)

    /// Dosyaları görünen adlarıyla paylaşmak için hazırlar. Aynı diskte olduğu için kopya yer kaplamaz.
    func prepareForSharing(_ items: [SavedItem]) throws -> [URL] {
        try items.map { item in
            let source = url(item.id, item.fileName)
            let name = Inbox.fileName(for: source, suggestedName: item.title)
            if name == item.fileName { return source }
            let folder = Self.sharedDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appending(path: name, directoryHint: .notDirectory)
            try FileManager.default.copyItem(at: source, to: copy)
            return copy
        }
    }

    /// Paylaşılan kopyalar hemen silinmez; alan uygulama hâlâ okuyor olabilir.
    static func removeSharedCopies() {
        try? FileManager.default.removeItem(at: sharedDirectory)
    }

    // MARK: Yardımcılar

    private func folder(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func contents() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
    }

    private static func size(of url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
