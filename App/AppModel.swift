import Foundation
import Observation
import PhotosUI
import SwiftUI

/// Uygulamanın parçalarını birbirine bağlar.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let fileSettings: FileSettingsStore
    let bookmarks: BookmarkStore
    let positions: PositionStore
    let inbox: InboxStore
    let recents: RecentStore
    let library: LibraryStore
    let playlists: PlaylistStore
    let lock = ContentLock()
    let backup: BackupManager
    let voiceDream: VoiceDreamImporter
    let photos: PhotoImporter
    let player: PlayerController
    /// Kullanıcıya gösterilecek hata.
    private var ownErrorMessage: String?
    var errorMessage: String? {
        get {
            ownErrorMessage ?? player.problem ?? library.errorMessage ?? playlists.errorMessage ?? bookmarks.errorMessage
                ?? fileSettings.errorMessage ?? lock.errorMessage
        }
        set {
            ownErrorMessage = newValue
            guard newValue == nil else { return }
            player.problem = nil
            library.errorMessage = nil
            playlists.errorMessage = nil
            bookmarks.errorMessage = nil
            fileSettings.errorMessage = nil
            lock.errorMessage = nil
        }
    }

    @ObservationIgnored private let delivery: ShareDelivery
    @ObservationIgnored private let systemControls: SystemControls
    @ObservationIgnored private var incoming: [URL] = []
    @ObservationIgnored private var incomingTask: Task<Void, Never>?

    init() {
        let settings = AppSettings()
        self.settings = settings
        let fileSettings = FileSettingsStore()
        self.fileSettings = fileSettings
        let bookmarks = BookmarkStore()
        self.bookmarks = bookmarks
        let positions = PositionStore()
        self.positions = positions
        let inbox = InboxStore(inbox: SharedStorage.inbox())
        self.inbox = inbox
        recents = RecentStore()
        let library = LibraryStore()
        self.library = library
        let playlists = PlaylistStore()
        self.playlists = playlists
        backup = BackupManager(
            settings: settings, fileSettings: fileSettings, library: library, playlists: playlists, bookmarks: bookmarks,
            positions: positions
        )
        voiceDream = VoiceDreamImporter(library: library, bookmarks: bookmarks, positions: positions)
        Backup.removeLeftovers()
        VoiceDreamLibrary.removeLeftovers()
        photos = PhotoImporter()
        let player = PlayerController(
            engine: MediaEngine(), session: AudioSessionCoordinator(), settings: settings,
            fileSettings: fileSettings, bookmarks: bookmarks, positions: positions
        )
        self.player = player
        delivery = ShareDelivery(desk: SharedStorage.desk(), inbox: inbox, library: library, playlists: playlists) { [player] url in
            player.queue.contains { $0.url == url }
        }
        systemControls = SystemControls(player: player)
        player.onOpen = { [recents] in recents.record($0) }
        player.onDuration = { [recents] in recents.setDuration($1, for: $0) }
        player.onBook = { [weak self] in self?.repairTitle(of: $0, from: $1) }
        settings.onChange = { [weak self] in self?.applySettings() }
        applySettings()
        TemporaryCopies.removeOld(olderThan: Double(settings.temporaryDays) * 24 * 3600)
    }

    private func applySettings() {
        Announcer.level = settings.announcements
        player.settingsChanged()
    }

    // MARK: Depolama

    func storageUsage() async -> StorageUsage {
        await Task.detached {
            StorageUsage(
                saved: StorageUsage.size(of: LibraryStore.defaultDirectory),
                temporary: StorageUsage.size(of: TemporaryCopies.directory)
            )
        }.value
    }

    func clearTemporaryCopies() {
        TemporaryCopies.removeOld(olderThan: -1, except: player.queue.map(\.url))
    }

    // MARK: Paylaşılanlar

    var shareTargets: ShareTargets { delivery.targets }
    func publishShareTargets() { delivery.publishTargets() }

    /// Dosyalar uygulama arka plandayken eklentiden gelir.
    func receiveShared() {
        Task { await delivery.deliver() }
    }

    // MARK: Açma

    func openFiles(_ result: Result<[URL], Error>) async {
        switch result {
        case let .success(urls):
            await waitForPickerToClose()
            player.open(urls.map { MediaItem(url: $0) })
        case let .failure(error):
            errorMessage = "Dosya açılamadı. \(error.localizedDescription)"
        }
    }

    /// Paylaşım penceresindeki "Şimdi Oynat" veya başka bir uygulamadaki "FePlay'de Aç".
    func openIncoming(_ url: URL) {
        if let names = PlayLink.fileNames(in: url) {
            Task { await playShared(names) }
            return
        }
        // iOS birden çok dosyayı tek tek bildirir; hepsi aynı sıraya girsin diye kısa bir süre beklenir.
        guard url.isFileURL else { return }
        incoming.append(url)
        incomingTask?.cancel()
        incomingTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let urls = incoming
            incoming = []
            await playIncoming(urls)
        }
    }

    private func playShared(_ names: [String]) async {
        await delivery.deliver()
        let items = names.compactMap { name -> MediaItem? in
            if let id = delivery.delivered[name], let item = library.items.first(where: { $0.id == id }) {
                return library.mediaItem(for: item)
            }
            // Kaydedilemeyen dosya (örneğin yer kalmadıysa) durduğu yerden çalar.
            return inbox.items.first { $0.url.lastPathComponent == name }.map { MediaItem(url: $0.url, isListed: true) }
        }
        await present(items)
        if items.isEmpty { fail("Paylaşılan dosya bulunamadı.") }
    }

    private func playIncoming(_ urls: [URL]) async {
        var items: [MediaItem] = []
        var failure: String?
        for url in urls {
            do {
                items.append(MediaItem(url: try TemporaryCopies.adopt(url)))
            } catch {
                failure = "\(url.deletingPathExtension().lastPathComponent.withWholeLetters) açılamadı. \(error.localizedDescription)"
            }
        }
        await present(items)
        if let failure { fail(failure) }
    }

    private func present(_ items: [MediaItem]) async {
        if !player.isPresented { await PresentedScreen.dismiss() }
        player.open(items)
    }

    /// Uyarı ile oynatıcı aynı anda açılamaz; oynatıcı bu durumda altta küçük kalır.
    private func fail(_ message: String) {
        player.isPresented = false
        errorMessage = message
    }

    func openPhotos(_ selection: [PhotosPickerItem]) async {
        var picked = await photos.load(selection)
        var urls = picked.movies
        // Birlikte seçilen fotoğraflar tek bir belgenin sayfalarıdır.
        if !picked.images.isEmpty {
            let images = picked.images
            if let document = try? await Task.detached(operation: { try ScannedDocument.write(images, named: ScannedDocument.name()) }).value {
                urls.append(document)
            } else {
                picked.failed += images.count
            }
        }
        await waitForPickerToClose()
        player.open(urls.map { MediaItem(url: $0) })
        if picked.failed > 0 {
            fail(picked.failed == 1 ? "Bir dosya Fotoğraflar'dan alınamadı." : "\(picked.failed) dosya Fotoğraflar'dan alınamadı.")
        }
    }

    /// Kamerayla çekilen sayfalar. Başka yerde kopyası olmadığı için doğrudan Kaydedilenler'e konur.
    func openScan(_ outcome: DocumentCamera.Outcome) async {
        await waitForPickerToClose()
        switch outcome {
        case .cancelled: return
        case let .failed(error): errorMessage = "Kamera kullanılamadı. \(error.localizedDescription)"
        case let .pages(scan):
            Announcer.say("Sayfalar hazırlanıyor")
            var pages: [Data] = []
            for index in 0..<scan.pageCount {
                let image = scan.imageOfPage(at: index)
                if let page = await Task.detached(operation: { image.jpegData(compressionQuality: 0.9) }).value { pages.append(page) }
            }
            do {
                let file = try await Task.detached { [pages] in try ScannedDocument.write(pages, named: ScannedDocument.name()) }.value
                let item = MediaItem(url: file)
                if let id = await library.save(item, quietly: true), let saved = library.items.first(where: { $0.id == id }) {
                    try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
                    await present([library.mediaItem(for: saved)])
                } else {
                    await present([item])
                }
            } catch {
                errorMessage = "Taranan sayfalar kaydedilemedi. \(error.localizedDescription)"
            }
        }
    }

    /// Seçici kapanırken yeni bir ekran açılırsa iOS onu göstermeyebiliyor.
    private func waitForPickerToClose() async {
        try? await Task.sleep(for: .milliseconds(600))
    }

    func openRecent(_ entry: RecentEntry) {
        if let item = resolve(entry) { player.open([item]) }
    }

    private func resolve(_ entry: RecentEntry) -> MediaItem? {
        if let item = recents.resolve(entry) { return item }
        recents.remove(entry)
        errorMessage = "\(entry.title) artık bulunamıyor. Silinmiş veya taşınmış olabilir. Listeden çıkarıldı."
        return nil
    }

    // MARK: Kaydedilenler

    func save(_ entry: RecentEntry) {
        guard let item = resolve(entry) else { return }
        Task { await library.save(item) }
    }

    /// Ekrandaki listeyi, görünen sırasıyla çalar.
    func openSaved(_ visible: [SavedItem], at id: UUID) {
        guard let index = visible.firstIndex(where: { $0.id == id }) else { return }
        player.open(visible.map(library.mediaItem), at: index)
    }

    func renameSaved(_ item: SavedItem, to name: String) {
        library.rename(item.id, to: name)
        guard let renamed = library.items.first(where: { $0.id == item.id }) else { return }
        player.rename(library.url(for: renamed), to: renamed.title)
    }

    /// Dosya adında kaybolmuş Türkçe harfleri, açılan kitabın yazısına bakarak düzeltir.
    private func repairTitle(of item: MediaItem, from book: Book) {
        let saved = library.items.first { library.url(for: $0) == item.url }
        // Kaydedilen kitabın adına bir kez bakılır; kullanıcının sonradan verdiği ada karışılmaz.
        if let saved, !saved.needsTitleCheck {
            if saved.title != item.title { player.rename(item.url, to: saved.title) }
            return
        }
        Task {
            if let saved {
                let title = await saved.checkedTitle(from: book)
                if library.repairTitle(saved.id, to: title) { player.rename(item.url, to: title) }
            } else if let title = await Task.detached(operation: { BookTitle.repaired(item.title, from: book) }).value {
                recents.rename(item, to: title)
                player.rename(item.url, to: title)
            }
        }
    }

    func deleteSaved(_ ids: Set<UUID>) {
        player.remove(Set(library.items.filter { ids.contains($0.id) }.map(library.url)))
        library.delete(ids)
        // Silinemeyen dosya listelerde de kalır.
        playlists.removeEverywhere(ids.subtracting(library.items.map(\.id)))
    }

    /// Oynatıcıdan silme. Çalan dosya siliniyorsa oynatıcı kapanmaz, sıradaki dosyaya geçer.
    /// Başka yerden açılmış bir dosyanın Kaydedilenler'deki kopyası siliniyorsa çalma sürer.
    func deleteFromPlayer(_ item: SavedItem) {
        let isCurrent = player.current?.url == library.url(for: item)
        if isCurrent { player.removeCurrent() }
        deleteSaved([item.id])
        guard !library.items.contains(where: { $0.id == item.id }) else { return }
        let next = isCurrent ? player.current.map { " Şimdiki dosya: \($0.title)" } : nil
        Announcer.say("\(item.title) silindi.\(next ?? "")")
    }

    // MARK: Dosya bilgisi

    func fileInfo(for item: SavedItem) -> FileInfoTarget {
        FileInfoTarget(item: library.mediaItem(for: item), duration: item.duration, lines: [
            InfoLine(title: "Klasör", value: library.folder(item.folderID)?.name ?? "Yok, ana listede"),
            InfoLine(title: "Eklenme tarihi", value: item.addedAt.formatted(date: .long, time: .shortened)),
        ])
    }

    /// Dosya artık bulunamıyorsa `nil`; nedeni hata olarak gösterilir.
    func fileInfo(for entry: RecentEntry) -> FileInfoTarget? {
        guard let item = resolve(entry) else { return nil }
        return FileInfoTarget(item: item, duration: entry.duration, lines: [
            InfoLine(title: "Son açılma tarihi", value: entry.openedAt.formatted(date: .long, time: .shortened)),
            InfoLine(title: "Kaydedilenler'de", value: library.isSaved(entry.id) ? "Var" : "Yok"),
        ])
    }

    // MARK: Kilit

    /// Dosyaları şu an hiçbir yerde gösterilmeyecek klasörler.
    var hiddenFolders: Set<UUID> { lock.isOpen ? [] : library.lockedFolders }

    /// Kilitli bir şeyle ilgili işi, gerekiyorsa önce kilidi açtırarak yapar.
    func whenOpen(_ isLocked: Bool, _ action: @escaping () -> Void) {
        guard isLocked, !lock.isOpen else { return action() }
        Task { if await lock.open() { action() } }
    }

    func setLocked(_ isLocked: Bool, _ target: LockTarget) {
        Task {
            // Kilitlerken de sorulur: açılamayacak bir kilit kurulmasın.
            guard await lock.confirm(isLocked ? "\(target.name) kilitlenecek." : "\(target.name) artık kilitli olmayacak.") else { return }
            switch target {
            case let .folder(folder): library.setLocked(isLocked, folder: folder.id)
            case let .playlist(playlist): playlists.setLocked(isLocked, playlist.id)
            }
            if isLocked { lock.close() }
            Announcer.say(isLocked ? "\(target.name) kilitlendi" : "\(target.name) artık kilitli değil")
        }
    }

    /// Uygulamadan çıkmadan kilitler. Kilit ortak olduğu için hepsi birden kapanır.
    func lockNow(_ target: LockTarget) {
        lock.close()
        let count = library.lockedFolders.count + playlists.playlists.count(where: \.isLocked)
        Announcer.say(count > 1 ? "Kilitli klasör ve listelerin hepsi kilitlendi" : "\(target.name) kilitlendi")
    }

    /// Yedek, kilitli klasörlerdeki dosyaları da açık olarak içerir.
    func authorizeBackup() async -> Bool {
        guard !library.lockedFolders.isEmpty || playlists.playlists.contains(where: \.isLocked) else { return true }
        return await lock.confirm("Kilitli klasörlerini ve listelerini de yedeklemek için.")
    }

    // MARK: Çalma listeleri

    /// Listenin şu an gösterilebilen dosyaları.
    func items(inPlaylist id: UUID) -> [SavedItem] { playlists.items(in: id, from: library, hiding: hiddenFolders) }

    /// Listenin, kilitli klasörde olduğu için gösterilmeyen dosyalarının sayısı.
    func hiddenCount(inPlaylist id: UUID) -> Int {
        hiddenFolders.isEmpty ? 0 : playlists.items(in: id, from: library).count - items(inPlaylist: id).count
    }

    /// `itemID` verilmezse listenin ilk dosyası çalar.
    func openPlaylist(_ id: UUID, at itemID: UUID? = nil) {
        let items = items(inPlaylist: id)
        guard let first = itemID ?? items.first?.id else { return }
        openSaved(items, at: first)
        // İlk dosya zaten açık ve duraklatılmış olabilir.
        if itemID == nil { player.play() }
    }

    func shufflePlaylist(_ id: UUID) {
        player.open(items(inPlaylist: id).shuffled().map(library.mediaItem))
        player.play()
    }
}
