import SwiftUI

/// Listeye Kaydedilenler'den dosya seçtirir. Listede zaten olanlar gösterilmez.
struct AddFilesSheet: View {
    let model: AppModel
    let id: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    /// Seçilme sırasıyla; dosyalar listeye bu sırayla eklenir.
    @State private var selection: [UUID] = []

    var body: some View {
        let known = Set(model.playlists.playlist(id)?.itemIDs ?? [])
        let query = search.trimmingCharacters(in: .whitespaces)
        let hidden = model.hiddenFolders
        let items = model.library.items.filter { item in
            !known.contains(item.id) && (query.isEmpty || item.title.localizedStandardContains(query))
                && !(item.folderID.map(hidden.contains) ?? false)
        }
        NavigationStack {
            List {
                if items.isEmpty {
                    Text(query.isEmpty ? "Eklenebilecek başka dosya yok." : "Aramaya uyan dosya yok.")
                }
                if !hidden.isEmpty {
                    Button("Kilitli Klasörleri de Göster", systemImage: "lock.open") { Task { await model.lock.open() } }
                }
                ForEach(items) { item in row(item) }
            }
            .navigationTitle("Dosya ekle")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Dosya ara")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ekle") {
                        let count = model.playlists.add(selection, to: id)
                        dismiss()
                        Announcer.say("\(count) dosya eklendi")
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }

    private func row(_ item: SavedItem) -> some View {
        let isSelected = selection.contains(item.id)
        return Button {
            if isSelected { selection.removeAll { $0 == item.id } } else { selection.append(item.id) }
        } label: {
            HStack {
                SavedRow(item: item, positions: model.positions, note: model.library.folder(item.folderID).map { "\($0.name) klasöründe" })
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct AddToPlaylistRequest: Identifiable {
    let id = UUID()
    let itemIDs: [UUID]
}

/// Kaydedilenler'de seçilen dosyaların ekleneceği listeyi seçtirir.
struct AddToPlaylistSheet: View {
    let store: PlaylistStore
    let request: AddToPlaylistRequest
    /// Kapalıyken kilitli listelerin içinde ne olduğu söylenmez.
    let isLockOpen: Bool
    let onAdded: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Yeni Liste", systemImage: "plus") {
                        name = ""
                        isNaming = true
                    }
                }
                if !store.playlists.isEmpty {
                    Section {
                        ForEach(store.playlists) { playlist in
                            Button { add(to: playlist) } label: {
                                ListRow(symbol: isHidden(playlist) ? "lock.fill" : "music.note.list", name: playlist.name, detail: detail(playlist))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Listeye ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
            .alert("Yeni liste", isPresented: $isNaming) {
                TextField("Ad", text: $name)
                Button("Oluştur ve Ekle") {
                    // Aynı adda liste varsa o kullanılır.
                    if let playlist = store.playlist(named: name) ?? store.add(name) { add(to: playlist) }
                }
                Button("Vazgeç", role: .cancel) {}
            }
        }
    }

    private func isHidden(_ playlist: Playlist) -> Bool { playlist.isLocked && !isLockOpen }

    private func detail(_ playlist: Playlist) -> String {
        if isHidden(playlist) { return "Kilitli liste" }
        let known = Set(playlist.itemIDs)
        let existing = request.itemIDs.count(where: known.contains)
        if existing == 0 { return playlist.itemIDs.isEmpty ? "Boş liste" : "\(playlist.itemIDs.count) dosya" }
        return existing == request.itemIDs.count ? "Zaten bu listede" : "\(existing) dosya zaten bu listede"
    }

    private func add(to playlist: Playlist) {
        let count = store.add(request.itemIDs, to: playlist.id)
        dismiss()
        onAdded()
        Announcer.say(count == 0 ? "Zaten \(playlist.name) listesinde" : "\(playlist.name) listesine eklendi")
    }
}
