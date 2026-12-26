import Foundation

struct InboxItem: Identifiable, Equatable, Sendable {
    let url: URL
    let size: Int64
    let addedAt: Date

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Paylaşım menüsünden gelen dosyaların, uygulama açılıp onları alana kadar durduğu klasör.
struct Inbox: Sendable {
    let directory: URL

    private static let partialExtension = "yarim"

    init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// En son eklenen en üstte.
    func items() throws -> [InboxItem] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .addedToDirectoryDateKey, .creationDateKey, .isRegularFileKey]
        return try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .filter { $0.pathExtension != Self.partialExtension }
            .compactMap { url in
                let values = try url.resourceValues(forKeys: keys)
                guard values.isRegularFile == true else { return nil }
                return InboxItem(
                    url: url,
                    size: Int64(values.fileSize ?? 0),
                    addedAt: values.addedToDirectoryDate ?? values.creationDate ?? .distantPast
                )
            }
            .sorted {
                $0.addedAt == $1.addedAt
                    ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                    : $0.addedAt > $1.addedAt
            }
    }

    /// Dosyayı kopyalar. Kopyalama yarıda kalırsa eksik dosya listede görünmez.
    @discardableResult
    func add(copying source: URL, suggestedName: String? = nil) throws -> URL {
        let fileManager = FileManager.default
        let partial = directory
            .appending(path: UUID().uuidString)
            .appendingPathExtension(Self.partialExtension)
        do {
            try fileManager.copyItem(at: source, to: partial)
            let destination = availableURL(for: Self.fileName(for: source, suggestedName: suggestedName))
            try fileManager.moveItem(at: partial, to: destination)
            return destination
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    /// Aynı ad ve içerikteki dosya; yoksa `nil`.
    func existing(_ source: URL, suggestedName: String? = nil) -> URL? {
        let existing = directory.appending(path: Self.fileName(for: source, suggestedName: suggestedName))
        guard let size = Self.size(of: source), size == Self.size(of: existing) else { return nil }
        return existing.hasSameContents(as: source, size: size) == true ? existing : nil
    }

    func remove(_ item: InboxItem) throws {
        try FileManager.default.removeItem(at: item.url)
    }

    /// Eklenti kopyalama sırasında kapatıldıysa geride kalan eksik dosyaları siler.
    func removeAbandonedCopies(olderThan age: TimeInterval = 3600) {
        let fileManager = FileManager.default
        let files = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.addedToDirectoryDateKey]
        )) ?? []
        for file in files where file.pathExtension == Self.partialExtension {
            let added = try? file.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
            if let added, Date.now.timeIntervalSince(added) > age {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    /// Önerilen adda uzantı yoksa kaynağın uzantısını ekler.
    static func fileName(for source: URL, suggestedName: String?) -> String {
        let suggestion = (suggestedName ?? "")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
        guard !suggestion.isEmpty else { return source.lastPathComponent }

        let fileExtension = source.pathExtension
        let suggestionExtension = (suggestion as NSString).pathExtension
        if fileExtension.isEmpty || suggestionExtension.lowercased() == fileExtension.lowercased() {
            return suggestion
        }
        return "\(suggestion).\(fileExtension)"
    }

    private static func size(of url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
    }

    private func availableURL(for fileName: String) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let fileExtension = (fileName as NSString).pathExtension
        var candidate = directory.appending(path: fileName)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            let name = fileExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(fileExtension)"
            candidate = directory.appending(path: name)
            number += 1
        }
        return candidate
    }
}
