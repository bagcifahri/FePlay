import SwiftUI

/// Listeler sekmesi.
struct PlaylistsView: View {
    let model: AppModel

    /// Ad sorulan işler.
    private enum Naming {
        case new, rename(Playlist)
    }

    @State private var path: [UUID] = []
    @State private var naming: Naming?
    @State private var name = ""
    @State private var toDelete: Playlist?
    @State private var locking: LockTarget?

    private var store: PlaylistStore { model.playlists }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if store.playlists.isEmpty {
                    Text("Henüz çalma listesi yok. Yeni Liste düğmesiyle bir liste oluştur, sonra Kaydedilenler'deki dosyalarından ekle.")
                }
                ForEach(store.playlists) { playlist in row(playlist) }
            }
            .navigationTitle("Listeler")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Yeni Liste", systemImage: "plus") {
                        name = ""
                        naming = .new
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { MiniPlayer(player: model.player) }
            .navigationDestination(for: UUID.self) { id in
                let playlist = store.playlist(id)
                LockGate(model: model, title: playlist?.name ?? "Liste", isLocked: playlist?.isLocked ?? false) {
                    PlaylistView(model: model, id: id)
                }
            }
            .lockAlert($locking, model: model)
            .alert(namingTitle, isPresented: isPresent($naming), presenting: naming) { naming in
                TextField("Ad", text: $name)
                Button("Kaydet") { finish(naming) }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Liste silinsin mi?", isPresented: isPresent($toDelete), presenting: toDelete) { playlist in
                Button("Sil", role: .destructive) {
                    model.whenOpen(playlist.isLocked) { withAnimation { store.delete(playlist.id) } }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { playlist in
                Text("\(playlist.name) listesi silinecek. İçindeki dosyalar Kaydedilenler'de kalır.")
            }
        }
    }

    private func row(_ playlist: Playlist) -> some View {
        let isHidden = playlist.isLocked && !model.lock.isOpen
        let items = model.items(inPlaylist: playlist.id)
        let detail = Self.detail(items, hiddenCount: model.hiddenCount(inPlaylist: playlist.id)) {
            model.player.timeScale(of: $0.kind, $0.fingerprint)
        }
        return NavigationLink(value: playlist.id) {
            ListRow(
                symbol: isHidden ? "lock.fill" : "music.note.list", name: playlist.name,
                detail: isHidden ? "Kilitli liste" : playlist.isLocked ? "\(detail), kilidi açık" : detail
            )
        }
        .contextMenu {
            actions(playlist, isEmpty: items.isEmpty && !isHidden)
            Button("Sil", systemImage: "trash", role: .destructive) { askToDelete(playlist) }
        }
        .rowActions {
            // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
            Button("Sil", systemImage: "trash") { askToDelete(playlist) }
        } others: {
            actions(playlist, isEmpty: items.isEmpty && !isHidden)
        }
    }

    @ViewBuilder
    private func actions(_ playlist: Playlist, isEmpty: Bool) -> some View {
        if !isEmpty {
            Button("Oynat", systemImage: "play") {
                model.whenOpen(playlist.isLocked) { model.openPlaylist(playlist.id) }
            }
            Button("Karışık Oynat", systemImage: "shuffle") {
                model.whenOpen(playlist.isLocked) { model.shufflePlaylist(playlist.id) }
            }
        }
        Button("Yeniden Adlandır", systemImage: "pencil") {
            model.whenOpen(playlist.isLocked) {
                name = playlist.name
                naming = .rename(playlist)
            }
        }
        LockButton(model: model, target: .playlist(playlist)) { locking = .playlist(playlist) }
    }

    private func askToDelete(_ playlist: Playlist) {
        model.whenOpen(playlist.isLocked) { toDelete = playlist }
    }

    /// "5 dosya, 1 saat 2 dakika". Süresi bilinmeyen dosya varsa toplam yazılmaz.
    /// `scale`: kitapların süresi okuma hızına göre değişir.
    static func detail(_ items: [SavedItem], hiddenCount: Int = 0, scale: (SavedItem) -> Double = { _ in 1 }) -> String {
        if hiddenCount > 0 {
            let hidden = "\(hiddenCount) dosya kilitli klasörde"
            return items.isEmpty ? hidden : "\(detail(items, scale: scale)), \(hidden)"
        }
        guard !items.isEmpty else { return "Boş liste" }
        let durations = items.compactMap { item in item.duration.map { $0 * scale(item) } }
        guard durations.count == items.count else { return "\(items.count) dosya" }
        return "\(items.count) dosya, \(TimeText.spoken(durations.reduce(0, +).rounded()))"
    }

    private var namingTitle: String {
        if case .rename = naming { return "Listeyi yeniden adlandır" }
        return "Yeni liste"
    }

    private func finish(_ naming: Naming) {
        switch naming {
        case .new: if let playlist = store.add(name) { path = [playlist.id] }
        case let .rename(playlist): store.rename(playlist.id, to: name)
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}
