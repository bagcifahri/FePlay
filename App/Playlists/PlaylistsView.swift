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
            .navigationDestination(for: UUID.self) { PlaylistView(model: model, id: $0) }
            .alert(namingTitle, isPresented: isPresent($naming), presenting: naming) { naming in
                TextField("Ad", text: $name)
                Button("Kaydet") { finish(naming) }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert("Liste silinsin mi?", isPresented: isPresent($toDelete), presenting: toDelete) { playlist in
                Button("Sil", role: .destructive) { withAnimation { store.delete(playlist.id) } }
                Button("Vazgeç", role: .cancel) {}
            } message: { playlist in
                Text("\(playlist.name) listesi silinecek. İçindeki dosyalar Kaydedilenler'de kalır.")
            }
        }
    }

    private func row(_ playlist: Playlist) -> some View {
        let items = store.items(in: playlist.id, from: model.library)
        return NavigationLink(value: playlist.id) {
            ListRow(symbol: "music.note.list", name: playlist.name, detail: Self.detail(items))
        }
        .contextMenu {
            actions(playlist, isEmpty: items.isEmpty)
            Button("Sil", systemImage: "trash", role: .destructive) { toDelete = playlist }
        }
        .rowActions {
            // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
            Button("Sil", systemImage: "trash") { toDelete = playlist }
        } others: {
            actions(playlist, isEmpty: items.isEmpty)
        }
    }

    @ViewBuilder
    private func actions(_ playlist: Playlist, isEmpty: Bool) -> some View {
        if !isEmpty {
            Button("Oynat", systemImage: "play") { model.openPlaylist(playlist.id) }
            Button("Karışık Oynat", systemImage: "shuffle") { model.shufflePlaylist(playlist.id) }
        }
        Button("Yeniden Adlandır", systemImage: "pencil") {
            name = playlist.name
            naming = .rename(playlist)
        }
    }

    /// "5 dosya, 1 saat 2 dakika". Süresi bilinmeyen dosya varsa toplam yazılmaz.
    static func detail(_ items: [SavedItem]) -> String {
        guard !items.isEmpty else { return "Boş liste" }
        let durations = items.compactMap(\.duration)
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
