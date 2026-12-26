import Foundation

/// Paylaşılan dosyaları ortak alandan Kaydedilenler'e, yeri seçildiyse o klasöre ve listelere de taşır.
@MainActor
final class ShareDelivery {
    private let desk: ShareDesk?
    private let inbox: InboxStore
    private let library: LibraryStore
    private let playlists: PlaylistStore
    /// Çalma sırasındaki dosya ortak alandan silinmez; yoksa oynatma kesilir.
    private let isInUse: (URL) -> Bool
    /// Taşınan dosyaların ortak alandaki adları ve Kaydedilenler'deki kimlikleri.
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
        // İstekler dosyalardan sonra yazıldığı için önce onlar okunur.
        let requests = desk?.requests() ?? []
        inbox.refresh()
        // En eski paylaşılan önce eklenir.
        let arrivals = Array(inbox.items.reversed())
        guard !requests.isEmpty || !arrivals.isEmpty else { return }
        let known = Set(library.items.map(\.id))

        var saved: [String: UUID] = [:]
        var failed: Set<String> = []
        for item in arrivals {
            let name = item.url.lastPathComponent
            if let id = await library.save(MediaItem(url: item.url, size: item.size, isListed: true), quietly: true) {
                saved[name] = id
            } else {
                failed.insert(name)
                // Bu ad, daha önce eklenen başka bir dosyayı gösteriyor olabilir.
                delivered[name] = nil
            }
        }
        if !failed.isEmpty, let message = library.errorMessage {
            library.errorMessage = "\(message) Paylaştığın dosya silinmedi; FePlay'i yeniden açınca bir daha denenecek."
        }
        let isFresh = saved.contains { delivered[$0.key] != $0.value }
        delivered.merge(saved) { $1 }

        var placed: Set<UUID> = []
        for request in requests {
            let destination = request.destination
            // Yer, dosya eklendikten sonra seçilmiş olabilir; o yüzden önceki aktarmalara da bakılır.
            let ids = destination.fileNames.compactMap { delivered[$0] }.filter { id in library.items.contains { $0.id == id } }
            if !ids.isEmpty, let folder = library.folder(destination.folderID) {
                library.put(Set(ids), in: folder.id)
                placed.formUnion(ids)
            }
            for list in destination.playlistIDs where playlists.playlist(list) != nil {
                playlists.add(ids, to: list)
                placed.formUnion(ids)
            }
            // Eklenemeyen dosyanın yeri de unutulmaz.
            if failed.isDisjoint(with: destination.fileNames) { desk?.remove(request) }
        }
        for item in arrivals where saved[item.url.lastPathComponent] != nil && !isInUse(item.url) { inbox.delete(item) }

        let ids = Set(saved.values).union(placed)
        guard !ids.isEmpty, isFresh || !placed.isEmpty else { return }
        Announcer.say(Self.message(count: ids.count, isPlaced: placed == ids, isNew: !ids.isSubset(of: known)), isDetail: true)
        Task { await library.loadMissingDurations() }
    }

    static func message(count: Int, isPlaced: Bool, isNew: Bool) -> String {
        let subject = count == 1 ? "Paylaştığın dosya" : "Paylaştığın \(count) dosya"
        if isPlaced { return "\(subject) seçtiğin \(count == 1 ? "yere" : "yerlere") eklendi" }
        return isNew ? "\(subject) Kaydedilenler'e eklendi" : "\(subject) zaten Kaydedilenler'de"
    }
}
