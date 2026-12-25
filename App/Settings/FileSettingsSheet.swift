import SwiftUI

/// Özel ayarları açılan dosya.
struct FileSettingsTarget: Identifiable {
    let title: String
    /// `MediaItem.fingerprint`
    let id: String
    let kind: MediaItem.Kind
}

extension FileSettingsTarget {
    init(_ item: MediaItem) { self.init(title: item.title, id: item.fingerprint, kind: item.kind) }
    init(_ item: SavedItem) { self.init(title: item.title, id: item.fingerprint, kind: item.kind) }
    init(_ entry: RecentEntry) { self.init(title: entry.title, id: entry.id, kind: entry.kind) }
}

/// Listelerdeki eylem.
struct FileSettingsButton: View {
    let action: () -> Void

    var body: some View { Button("Dosyaya Özel Ayarlar", systemImage: "gearshape", action: action) }
}

extension View {
    func fileSettingsSheet(_ target: Binding<FileSettingsTarget?>, player: PlayerController) -> some View {
        sheet(item: target) { target in
            FileSettingsSheet(target: target, general: player.generalSettings, store: player.fileSettings)
                .accessibilityAction(.magicTap) { player.toggle() }
        }
    }
}

private struct FileSettingsSheet: View {
    let target: FileSettingsTarget
    let general: AppSettings
    let store: FileSettingsStore

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingReset = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(target.title).font(.headline)
                        Text("Burada seçtiklerin yalnızca bu dosyada geçerlidir. Dokunmadığın ayarlar Ayarlar sekmesini izler.")
                            .font(.subheadline)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                PlaybackSettings(
                    editor: SettingsEditor(general: general, file: (store, target.id)), showsVideo: target.kind == .video
                )
                Section {
                    Button("Bu Dosyada Genel Ayarlara Dön") { isConfirmingReset = true }
                        .disabled(!store.hasOwn(target.id))
                        .alert("Dosyaya özel ayarlar silinsin mi?", isPresented: $isConfirmingReset) {
                            Button("Genel Ayarlara Dön", role: .destructive) { store.reset(target.id) }
                            Button("Vazgeç", role: .cancel) {}
                        } message: {
                            Text("\(target.title) bütün ayarlarda Ayarlar sekmesini izleyecek.")
                        }
                }
            }
            .navigationTitle("Dosyaya özel ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
        }
    }
}
