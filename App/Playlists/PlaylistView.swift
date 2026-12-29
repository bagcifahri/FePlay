import SwiftUI

/// Bir çalma listesinin dosyaları.
struct PlaylistView: View {
    let model: AppModel
    let id: UUID

    @State private var editMode = EditMode.inactive
    @State private var isAdding = false
    @State private var settingsTarget: FileSettingsTarget?
    @State private var infoTarget: FileInfoTarget?

    private var store: PlaylistStore { model.playlists }
    private var isEditing: Bool { editMode.isEditing }

    var body: some View {
        let items = model.items(inPlaylist: id)
        let hiddenCount = model.hiddenCount(inPlaylist: id)
        List {
            if !items.isEmpty, !isEditing {
                Section {
                    Button("Oynat", systemImage: "play.fill") { model.openPlaylist(id) }
                    Button("Karışık Oynat", systemImage: "shuffle") { model.shufflePlaylist(id) }
                }
            }
            Section {
                if hiddenCount > 0 {
                    Button("Kilitli Klasördeki \(hiddenCount) Dosyayı da Göster", systemImage: "lock.open") {
                        Task { await model.lock.open() }
                    }
                } else if items.isEmpty {
                    Text(emptyText)
                }
                ForEach(items) { item in row(item, in: items) }
                    .onMove(perform: isEditing ? { store.move(items.map(\.id), from: $0, to: $1, in: id) } : nil)
                    .onDelete(perform: isEditing ? { offsets in remove(offsets.map { items[$0] }) } : nil)
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(store.playlist(id)?.name ?? "Liste")
        .navigationBarBackButtonHidden(isEditing)
        .toolbar {
            if !isEditing {
                ToolbarItem(placement: .primaryAction) {
                    Button("Dosya Ekle", systemImage: "plus") { isAdding = true }
                        .disabled(model.library.items.isEmpty)
                }
            }
            if isEditing || !items.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(isEditing ? "Bitti" : "Düzenle") { withAnimation { editMode = isEditing ? .inactive : .active } }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { MiniPlayer(player: model.player) }
        .sheet(isPresented: $isAdding) {
            AddFilesSheet(model: model, id: id)
                .accessibilityAction(.magicTap) { model.player.toggle() }
        }
        .fileSettingsSheet($settingsTarget, player: model.player)
        .fileInfoSheet($infoTarget, model: model)
    }

    private var emptyText: String {
        model.library.items.isEmpty
            ? "Bu liste boş. Listelere yalnızca Kaydedilenler'deki dosyalar eklenebilir; orada henüz dosya yok."
            : "Bu liste boş. Dosya Ekle düğmesiyle Kaydedilenler'den dosya ekle."
    }

    private func row(_ item: SavedItem, in items: [SavedItem]) -> some View {
        content(of: item)
            .contextMenu {
                if !isEditing {
                    settingsButton(item)
                    infoButton(item)
                    moveActions(item, in: items)
                    removeButton(item)
                }
            }
            .rowActions {
                if !isEditing { removeButton(item) }
            } others: {
                settingsButton(item)
                infoButton(item)
                moveActions(item, in: items)
            }
    }

    @ViewBuilder
    private func content(of item: SavedItem) -> some View {
        let label = SavedRow(item: item, player: model.player, hasOwnSettings: model.fileSettings.hasOwn(item.fingerprint))
        if isEditing {
            label
        } else {
            Button { model.openPlaylist(id, at: item.id) } label: { label }.buttonStyle(.plain)
        }
    }

    private func infoButton(_ item: SavedItem) -> some View {
        FileInfoButton { infoTarget = model.fileInfo(for: item) }
    }

    private func settingsButton(_ item: SavedItem) -> some View {
        FileSettingsButton { settingsTarget = FileSettingsTarget(item) }
    }

    private func removeButton(_ item: SavedItem) -> some View {
        Button("Listeden Çıkar", systemImage: "minus.circle") { remove([item]) }
    }

    @ViewBuilder
    private func moveActions(_ item: SavedItem, in items: [SavedItem]) -> some View {
        if item.id != items.first?.id {
            Button("Yukarı Taşı", systemImage: "arrow.up") { move(item, .up, in: items) }
        }
        if item.id != items.last?.id {
            Button("Aşağı Taşı", systemImage: "arrow.down") { move(item, .down, in: items) }
        }
        if item.id != items.first?.id {
            Button("En Başa Taşı", systemImage: "arrow.up.to.line") { move(item, .top, in: items) }
        }
    }

    private func move(_ item: SavedItem, _ step: LibraryStore.MoveStep, in items: [SavedItem]) {
        let position = withAnimation { store.move(item.id, step, visible: items.map(\.id), in: id) }
        if let position { Announcer.say("\(item.title), \(position + 1). sırada") }
    }

    private func remove(_ items: [SavedItem]) {
        withAnimation { store.remove(Set(items.map(\.id)), from: id) }
        if model.items(inPlaylist: id).isEmpty { editMode = .inactive }
        if let first = items.first { Announcer.say("\(first.title) listeden çıkarıldı") }
    }
}

/// Kaydedilenler'deki bir dosyanın, kalınan yeri ve süresiyle satırı.
struct SavedRow: View {
    let item: SavedItem
    let player: PlayerController
    /// Satırın sonuna eklenen bilgi.
    var note: String?
    var hasOwnSettings = false

    var body: some View {
        let notes: [String?] = [note, hasOwnSettings ? MediaRow.ownSettingsNote : nil]
        MediaRow(
            title: item.title, kind: item.kind,
            progress: FileProgress(
                player.positions.entries[item.fingerprint], duration: item.duration,
                scale: player.timeScale(of: item.kind, item.fingerprint)
            ),
            notes: notes.compactMap { $0 }
        )
    }
}

/// Klasör ve çalma listesi satırı.
struct ListRow: View {
    let symbol: String
    let name: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
