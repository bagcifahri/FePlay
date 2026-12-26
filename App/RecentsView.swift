import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Dosya açma ve kaydedilmeden açılan son dosyalar.
struct RecentsView: View {
    let model: AppModel

    @State private var isPickingFiles = false
    @State private var isPickingPhotos = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var settingsTarget: FileSettingsTarget?

    var body: some View {
        NavigationStack {
            List {
                if model.recents.entries.isEmpty {
                    Text("Henüz açılan dosya yok. Yukarıdaki Dosya aç düğmesiyle ya da başka bir uygulamada Birlikte Aç'tan FePlay'i seçerek açtığın dosyalar burada görünür.")
                }
                ForEach(model.recents.entries) { entry in row(entry) }
            }
            .navigationTitle("Son Açılanlar")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { openMenu }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    PhotoImportBar(importer: model.photos)
                    MiniPlayer(player: model.player)
                }
            }
        }
        .fileImporter(
            isPresented: $isPickingFiles,
            allowedContentTypes: [.audiovisualContent],
            allowsMultipleSelection: true
        ) { result in
            Task { await model.openFiles(result) }
        }
        .photosPicker(
            isPresented: $isPickingPhotos,
            selection: $pickedPhotos,
            maxSelectionCount: 50,
            selectionBehavior: .ordered,
            matching: .videos
        )
        .onChange(of: pickedPhotos) {
            guard !pickedPhotos.isEmpty else { return }
            let selection = pickedPhotos
            pickedPhotos = []
            Task { await model.openPhotos(selection) }
        }
        .fileSettingsSheet($settingsTarget, player: model.player)
    }

    private var openMenu: some View {
        Menu {
            Button("Dosyalar'dan Aç", systemImage: "folder") { isPickingFiles = true }
            Button("Fotoğraflar'dan Aç", systemImage: "photo.on.rectangle") { isPickingPhotos = true }
        } label: {
            Label("Dosya aç", systemImage: "plus")
        }
    }

    private func row(_ entry: RecentEntry) -> some View {
        let isSaved = model.library.isSaved(entry.id)
        return Button { model.openRecent(entry) } label: {
            MediaRow(title: entry.title, kind: entry.kind, detail: detail(entry, isSaved: isSaved))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !isSaved { saveButton { model.save(entry) } }
            FileSettingsButton { settingsTarget = FileSettingsTarget(entry) }
            Button("Listeden Çıkar", systemImage: "minus.circle") { model.recents.remove(entry) }
        }
        .rowActions {
            if !isSaved { saveButton { model.save(entry) } }
        } trailing: {
            Button("Listeden Çıkar", systemImage: "minus.circle") { model.recents.remove(entry) }
        } others: {
            FileSettingsButton { settingsTarget = FileSettingsTarget(entry) }
        }
    }

    private func detail(_ entry: RecentEntry, isSaved: Bool) -> String {
        var parts = [entry.kind.name, entry.openedAt.formatted(date: .long, time: .shortened)]
        if isSaved { parts.append("kaydedildi") }
        if model.fileSettings.hasOwn(entry.id) { parts.append(MediaRow.ownSettingsNote) }
        return parts.joined(separator: ", ")
    }

    private func saveButton(_ action: @escaping () -> Void) -> some View {
        Button("Kaydedilenlere Ekle", systemImage: "square.and.arrow.down", action: action)
    }
}

/// Fotoğraflar videoyu hazırlarken gösterilir; iCloud'daki büyük videolarda sürebilir.
private struct PhotoImportBar: View {
    let importer: PhotoImporter

    var body: some View {
        if let status = importer.status {
            let title = status.total > 1
                ? "Video hazırlanıyor: \(status.current) / \(status.total)"
                : "Video hazırlanıyor"
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline).accessibilityHidden(true)
                    if let progress = importer.progress {
                        ProgressView(progress).labelsHidden().accessibilityLabel(title)
                    }
                }
                Button("Vazgeç") { importer.cancel() }.buttonStyle(.bordered)
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12)
            .onAppear { AccessibilityNotification.Announcement("Video hazırlanıyor").post() }
        }
    }
}
