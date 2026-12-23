import Foundation
import Observation

struct RecentEntry: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let kind: MediaItem.Kind
    /// Dosyanın yerini, uygulama kapansa da hatırlayan sistem verisi.
    let bookmark: Data
    let openedAt: Date
}

/// Uygulamaya kaydedilmeden açılan dosyalar. Yalnızca yerleri tutulur, kopyaları değil.
@MainActor
@Observable
final class RecentStore {
    private static let limit = 30
    private(set) var entries: [RecentEntry]
    @ObservationIgnored private let file: URL

    init(directory: URL = .applicationSupportDirectory) {
        let file = directory.appending(path: "son-acilanlar.json")
        self.file = file
        entries = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([RecentEntry].self, from: $0) } ?? []
    }

    func record(_ item: MediaItem) {
        guard !item.isInInbox, let bookmark = try? item.url.withSecurityScope({ try $0.bookmarkData() }) else { return }
        entries.removeAll { $0.id == item.fingerprint }
        entries.insert(
            RecentEntry(id: item.fingerprint, title: item.title, kind: item.kind, bookmark: bookmark, openedAt: .now),
            at: 0
        )
        entries = Array(entries.prefix(Self.limit))
        save()
    }

    /// Dosya silindiyse veya taşındıktan sonra bulunamıyorsa `nil`.
    func resolve(_ entry: RecentEntry) -> MediaItem? {
        var isStale = false
        guard
            let url = try? URL(resolvingBookmarkData: entry.bookmark, bookmarkDataIsStale: &isStale),
            (try? url.withSecurityScope({ try $0.checkResourceIsReachable() })) == true
        else { return nil }
        return MediaItem(url: url)
    }

    func remove(_ entry: RecentEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(entries).write(to: file, options: .atomic)
        } catch {
            NSLog("FePlay: son açılanlar kaydedilemedi: %@", String(describing: error))
        }
    }
}
