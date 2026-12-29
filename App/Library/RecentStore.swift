import Foundation
import Observation

struct RecentEntry: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    let kind: MediaItem.Kind
    /// Dosyanın yerini, uygulama kapansa da hatırlayan sistem verisi.
    let bookmark: Data
    let openedAt: Date
    /// Dosya açılınca öğrenilir.
    var duration: Double?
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
        for index in entries.indices { entries[index].title = entries[index].title.withWholeLetters }
    }

    func record(_ item: MediaItem) {
        guard !item.isListed, let bookmark = try? item.url.withSecurityScope({ try $0.bookmarkData() }) else { return }
        let duration = entries.first { $0.id == item.fingerprint }?.duration
        entries.removeAll { $0.id == item.fingerprint }
        entries.insert(
            RecentEntry(
                id: item.fingerprint, title: item.title, kind: item.kind, bookmark: bookmark, openedAt: .now, duration: duration
            ),
            at: 0
        )
        entries = Array(entries.prefix(Self.limit))
        save()
    }

    func setDuration(_ duration: Double, for item: MediaItem) {
        guard !item.isListed, let index = entries.firstIndex(where: { $0.id == item.fingerprint }) else { return }
        if let known = entries[index].duration, abs(known - duration) < 1 { return }
        entries[index].duration = duration
        save()
    }

    func rename(_ item: MediaItem, to title: String) {
        guard let index = entries.firstIndex(where: { $0.id == item.fingerprint }), entries[index].title != title else { return }
        entries[index].title = title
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
