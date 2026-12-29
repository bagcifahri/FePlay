import SwiftUI

/// Çalan dosyanın yer işaretleri.
struct BookmarksView: View {
    let player: PlayerController

    @Environment(\.dismiss) private var dismiss
    @State private var editing: Bookmark?
    @State private var toDelete: Bookmark?

    private var store: BookmarkStore { player.bookmarks }

    var body: some View {
        let bookmarks = store.bookmarks(for: player.current)
        NavigationStack {
            List {
                Section {
                    Button("Buraya Yer İşareti Ekle", systemImage: "bookmark") {
                        Haptics.tap()
                        player.addBookmark()
                    }
                    .disabled(player.status != .ready)
                }
                Section {
                    if bookmarks.isEmpty { Text("Bu dosyada henüz yer işareti yok.") }
                    ForEach(bookmarks) { bookmark in
                        Button {
                            player.seek(to: bookmark.time)
                            dismiss()
                        } label: {
                            BookmarkRow(bookmark: bookmark, time: player.shown(bookmark.time), text: player.book.map { $0.sentence(at: $0.offset(at: bookmark.time)).text })
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Bu yere gider.")
                        .contextMenu {
                            Button("Düzenle", systemImage: "pencil") { editing = bookmark }
                            Button("Sil", systemImage: "trash", role: .destructive) { toDelete = bookmark }
                        }
                        .rowActions {
                            Button("Düzenle", systemImage: "pencil") { editing = bookmark }
                        } trailing: {
                            // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
                            Button("Sil", systemImage: "trash") { toDelete = bookmark }
                        }
                    }
                }
            }
            .navigationTitle("Yer işaretleri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .alert("Yer işareti silinsin mi?", isPresented: isConfirmingDelete, presenting: toDelete) { bookmark in
                Button("Sil", role: .destructive) {
                    if let item = player.current { store.remove(bookmark.id, for: item) }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { bookmark in
                Text("\(bookmark.name) silinecek.")
            }
            .sheet(item: $editing) { bookmark in
                BookmarkEditor(bookmark: bookmark, duration: player.duration, scale: player.timeScale) { edited in
                    if let item = player.current { store.update(edited, for: item) }
                }
            }
        }
        .accessibilityAction(.magicTap) { player.toggle() }
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } })
    }
}

private struct BookmarkRow: View {
    let bookmark: Bookmark
    let time: Double
    /// Kitapta işaretin olduğu cümle.
    let text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(bookmark.name).font(.headline)
            Text(TimeText.clock(time))
                .font(.subheadline.monospacedDigit())
                .accessibilityLabel(TimeText.spoken(time))
            if !bookmark.note.isEmpty { Text(bookmark.note).font(.subheadline) }
            if let text { Text(text).font(.subheadline).lineLimit(3) }
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Yer işaretinin adı, notu ve konumu.
private struct BookmarkEditor: View {
    @State var bookmark: Bookmark
    let duration: Double
    /// Kitapta konumun gösterilen süreye oranı.
    let scale: Double
    let onSave: (Bookmark) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ad", text: $bookmark.name).accessibilityLabel("Ad")
                } header: { header("Ad") }
                Section {
                    TextField("İsteğe bağlı", text: $bookmark.note, axis: .vertical).accessibilityLabel("Not")
                } header: { header("Not") }
                Section {
                    Stepper(value: $bookmark.time, in: 0...max(duration, bookmark.time), step: 1 / scale) {
                        Text(TimeText.clock(bookmark.time * scale)).monospacedDigit()
                    }
                    .accessibilityLabel("Konum")
                    .accessibilityValue(TimeText.spoken(bookmark.time * scale))
                } header: { header("Konum") }
            }
            .navigationTitle("Yer işaretini düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        onSave(bookmark)
                        dismiss()
                    }
                }
            }
        }
    }

    private func header(_ title: String) -> some View { Text(title).foregroundStyle(Color.primary) }
}
