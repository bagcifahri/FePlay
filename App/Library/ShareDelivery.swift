import Foundation

/// Paylaşırken yeri seçilmiş dosyaları Gelenler'den o klasöre ve listelere taşır.
@MainActor
final class ShareDelivery {
    private let desk: ShareDesk?
    private let inbox: InboxStore
    private let library: LibraryStore
    private let playlists: PlaylistStore
    /// Çalma sırasındaki dosya Gelenler'den silinmez; yoksa oynatma kesilir.
    private let isInUse: (URL) -> Bool
    /// Taşınan dosyaların Gelenler'deki adları ve Kaydedilenler'deki kimlikleri.
    private(set) var delivered: [String: UUID] = [:]
    private var last: Task<Void, Never>?

    init(
        desk: ShareDesk?, inbox: InboxStore, library: LibraryStore, playlists: PlaylistStore,
        isInUse: @escaping (URL) -> Bool
    ) {
        self.desk = desk
        self.inbox = inbox
        self.library = library
        self.playlists = playlists
        self.isInUse = isInUse
    }

    /// Eklentinin göstereceği klasör ve listeler.
    var targets: ShareTargets {
        ShareTargets(
            folders: library.folders.map { ShareTarget(id: $0.id, name: $0.name, isLocked: $0.isLocked) },
            playlists: playlists.playlists.map { ShareTarget(id: $0.id, name: $0.name, isLocked: $0.isLocked) }
        )
    }

    func publishTargets() {
        do {
            try desk?.write(targets)
        } catch {
            NSLog("FePlay: paylaşma hedefleri yazılamadı: %@", String(describing: error))
        }
    }

    /// Uygulama açılınca ve "Şimdi Oynat"ta, belki aynı anda çağrılır; işler sırayla yapılır.
    func deliver() async {
        let previous = last
        let task = Task {
            await previous?.value
            await process()
        }
        last = task
        await task.value
    }

    private func process() async {
        guard let desk else { return }
        let requests = desk.requests()
        guard !requests.isEmpty else { return }
        inbox.refresh()
        // Aynı dosya art arda iki kez paylaşılmış olabilir; Gelenler'den bu yüzden en son silinir.
        var saved: [String: UUID] = [:]
        var failed: Set<String> = []
        for request in requests {
            let destination = request.destination
            // Seçilen yerler bu arada silindiyse dosya Gelenler'de kalır.
            if library.folder(destination.folderID) != nil || destination.playlistIDs.contains(where: { playlists.playlist($0) != nil }) {
                for name in destination.fileNames where saved[name] == nil && !failed.contains(name) {
                    guard let item = inbox.items.first(where: { $0.url.lastPathComponent == name }) else { continue }
                    let media = MediaItem(url: item.url, size: item.size, isListed: true)
                    if let id = await library.save(media, quietly: true) { saved[name] = id } else { failed.insert(name) }
                }
                let ids = destination.fileNames.compactMap { saved[$0] }
                if let folder = library.folder(destination.folderID) { library.put(Set(ids), in: folder.id) }
                for list in destination.playlistIDs { playlists.add(ids, to: list) }
            }
            desk.remove(request)
        }
        guard !saved.isEmpty else { return }
        delivered.merge(saved) { $1 }
        for item in inbox.items where saved[item.url.lastPathComponent] != nil && !isInUse(item.url) { inbox.delete(item) }
        Announcer.say(
            saved.count == 1 ? "Paylaştığın dosya seçtiğin yere eklendi" : "Paylaştığın \(saved.count) dosya seçtiğin yerlere eklendi",
            isDetail: true
        )
        Task { await library.loadMissingDurations() }
    }
}
