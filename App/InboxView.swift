import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Paylaşılan dosyalar, son açılanlar ve dosya açma.
struct InboxView: View {
    let model: AppModel

    @State private var itemToDelete: InboxItem?
    @State private var isPickingFiles = false
    @State private var isPickingPhotos = false
    @State private var pickedPhotos: [PhotosPickerItem] = []

    var body: some View {
        NavigationStack {
            List {
                inboxSection
                if !model.recents.entries.isEmpty { recentsSection }
                Section {
                    StatusRow(title: "Paylaşım alanı", value: model.inbox.inbox == nil ? "Ulaşılamıyor" : "Çalışıyor")
                    StatusRow(title: "Sürüm", value: Self.version)
                } header: {
                    header("Kurulum denetimi")
                }
            }
            .navigationTitle("Gelenler")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { openMenu }
            }
            .refreshable { model.inbox.refresh() }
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
        .alert("Dosya silinsin mi?", isPresented: isConfirmingDelete, presenting: itemToDelete) { item in
            Button("Sil", role: .destructive) { model.delete(item) }
            Button("Vazgeç", role: .cancel) {}
        } message: { item in
            Text("\(item.name) FePlay'den silinecek. Özgün dosyan etkilenmez.")
        }
    }

    private var openMenu: some View {
        Menu {
            Button("Dosyalar'dan Aç", systemImage: "folder") { isPickingFiles = true }
            Button("Fotoğraflar'dan Aç", systemImage: "photo.on.rectangle") { isPickingPhotos = true }
        } label: {
            Label("Dosya aç", systemImage: "plus")
        }
    }

    private var inboxSection: some View {
        Section {
            if model.inbox.inbox == nil {
                Text("Paylaşım alanına ulaşılamıyor. FePlay'i AltStore ile yeniden kur ve eklentileri koru.")
            } else if model.inbox.items.isEmpty {
                Text("Henüz dosya yok. Başka bir uygulamada bir ses ya da video seçip FePlay ile paylaş. Paylaşmadan dinlemek veya izlemek için yukarıdaki Dosya aç düğmesini kullan.")
            } else {
                ForEach(Array(model.inbox.items.enumerated()), id: \.element.id) { index, item in
                    let fingerprint = MediaItem.fingerprint(fileName: item.url.lastPathComponent, size: item.size)
                    let isSaved = model.library.isSaved(fingerprint, at: item.url)
                    Button { model.openInbox(at: index) } label: { InboxRow(item: item, isSaved: isSaved) }
                        .buttonStyle(.plain)
                        .task(id: item.url) { await model.library.verify(fingerprint, at: item.url) }
                        .swipeActions(edge: .leading) {
                            if !isSaved { saveButton { model.save(item) } }
                        }
                        .swipeActions {
                            // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
                            Button("Sil", systemImage: "trash") { itemToDelete = item }
                                .tint(.red)
                        }
                }
            }
        }
    }

    private var recentsSection: some View {
        Section {
            ForEach(model.recents.entries) { entry in
                let isSaved = model.library.isSaved(entry.id)
                Button { model.openRecent(entry) } label: {
                    MediaRow(
                        title: entry.title,
                        kind: entry.kind,
                        detail: "\(entry.kind.name), \(entry.openedAt.formatted(date: .long, time: .shortened))"
                            + (isSaved ? ", kaydedildi" : "")
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .leading) {
                    if !isSaved { saveButton { model.save(entry) } }
                }
                .swipeActions {
                    Button("Listeden Çıkar", systemImage: "minus.circle") { model.recents.remove(entry) }
                        .tint(.red)
                }
            }
        } header: {
            header("Son Açılanlar")
        }
    }

    private func saveButton(_ action: @escaping () -> Void) -> some View {
        Button("Kaydedilenlere Ekle", systemImage: "square.and.arrow.down", action: action).tint(.accentColor)
    }

    /// Sistemin gri başlık rengi yeterli kontrastı vermiyor.
    private func header(_ title: String) -> some View {
        Text(title).foregroundStyle(Color.primary)
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { itemToDelete != nil }, set: { if !$0 { itemToDelete = nil } })
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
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

/// Ad ve değeri her yazı boyutunda alt alta gösterir; VoiceOver tek öğe olarak okur.
private struct StatusRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value).font(.subheadline)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
