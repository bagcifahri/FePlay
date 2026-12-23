import Foundation
import Observation
import PhotosUI
import SwiftUI

/// Uygulamanın parçalarını birbirine bağlar.
@MainActor
@Observable
final class AppModel {
    let inbox: InboxStore
    let recents: RecentStore
    let photos: PhotoImporter
    let player: PlayerController
    /// Kullanıcıya gösterilecek hata.
    var errorMessage: String?

    @ObservationIgnored private let systemControls: SystemControls

    init() {
        inbox = InboxStore(inbox: SharedStorage.inbox())
        recents = RecentStore()
        photos = PhotoImporter()
        let player = PlayerController(engine: AVPlayerEngine(), session: AudioSessionCoordinator())
        self.player = player
        systemControls = SystemControls(player: player)
        player.onOpen = { [recents] in recents.record($0) }
    }

    func openInbox(at index: Int) {
        player.open(inbox.items.map { MediaItem(url: $0.url, isInInbox: true) }, at: index)
    }

    func openFiles(_ result: Result<[URL], Error>) async {
        switch result {
        case let .success(urls):
            await waitForPickerToClose()
            player.open(urls.map { MediaItem(url: $0) })
        case let .failure(error):
            errorMessage = "Dosya açılamadı. \(error.localizedDescription)"
        }
    }

    func openPhotos(_ selection: [PhotosPickerItem]) async {
        let (urls, failed) = await photos.importMovies(selection)
        await waitForPickerToClose()
        player.open(urls.map { MediaItem(url: $0) })
        if failed > 0 {
            // Uyarı ile oynatıcı aynı anda açılamaz; oynatıcı bu durumda altta küçük kalır.
            player.isPresented = false
            errorMessage = failed == 1 ? "Bir video Fotoğraflar'dan alınamadı." : "\(failed) video Fotoğraflar'dan alınamadı."
        }
    }

    /// Seçici kapanırken yeni bir ekran açılırsa iOS onu göstermeyebiliyor.
    private func waitForPickerToClose() async {
        try? await Task.sleep(for: .milliseconds(600))
    }

    func openRecent(_ entry: RecentEntry) {
        if let item = recents.resolve(entry) {
            player.open([item])
        } else {
            recents.remove(entry)
            errorMessage = "\(entry.title) artık bulunamıyor. Silinmiş veya taşınmış olabilir. Listeden çıkarıldı."
        }
    }

    func delete(_ item: InboxItem) {
        if player.current?.url == item.url { player.close() }
        inbox.delete(item)
    }
}
