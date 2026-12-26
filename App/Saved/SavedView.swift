import SwiftUI

/// Kaydedilenler sekmesi. Klasörler aynı listenin içeriği süzülmüş hâlidir.
struct SavedView: View {
    let model: AppModel

    @State private var path: [FolderRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            SavedList(model: model, folderID: nil, openFolder: { path = [FolderRoute(id: $0)] })
                .navigationDestination(for: FolderRoute.self) { route in
                    let folder = model.library.folder(route.id)
                    LockGate(model: model, title: folder?.name ?? "Klasör", isLocked: folder?.isLocked ?? false) {
                        SavedList(model: model, folderID: route.id)
                    }
                }
        }
    }
}

private struct FolderRoute: Hashable {
    let id: UUID
}

struct SavedList: View {
    let model: AppModel
    let folderID: UUID?
    var openFolder: (UUID) -> Void = { _ in }

    /// Ad sorulan işler.
    private enum Naming {
        case file(SavedItem), folder(SavedFolder), newFolder

        var title: String {
            switch self {
            case .file: "Yeniden adlandır"
            case .folder: "Klasörü yeniden adlandır"
            case .newFolder: "Yeni klasör"
            }
        }
    }

    @State private var editMode = EditMode.inactive
    @State private var selection: Set<UUID> = []
    @State private var search = ""
    @State private var naming: Naming?
    @State private var name = ""
    @State private var filesToDelete: [SavedItem] = []
    @State private var folderToDelete: SavedFolder?
    @State private var moving: MoveRequest?
    @State private var sharing: ShareRequest?
    @State private var addingToPlaylist: AddToPlaylistRequest?
    @State private var settingsTarget: FileSettingsTarget?
    @State private var infoTarget: FileInfoTarget?
    @State private var locking: LockTarget?

    private var library: LibraryStore { model.library }
    private var isEditing: Bool { editMode.isEditing }
    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        withSheets(withAlerts(list(visible)))
    }

    private var visible: [SavedItem] { library.visible(in: folderID, search: search, hiding: model.hiddenFolders) }

    private func list(_ files: [SavedItem]) -> some View {
        List(selection: $selection) {
            if folderID == nil, !isSearching, !library.folders.isEmpty { folderSection }
            fileSection(files)
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(library.folder(folderID)?.name ?? "Kaydedilenler")
        .navigationBarBackButtonHidden(isEditing)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Dosya ara")
        .toolbar { toolbar(files) }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if isEditing { selectionBar(files.filter { selection.contains($0.id) }) }
                MiniPlayer(player: model.player)
            }
        }
    }

    private func withAlerts(_ content: some View) -> some View {
        content
            .lockAlert($locking, model: model)
            .alert(naming?.title ?? "", isPresented: isPresent($naming), presenting: naming) { naming in
                TextField("Ad", text: $name)
                Button("Kaydet") { finish(naming) }
                Button("Vazgeç", role: .cancel) {}
            }
            .alert(
                filesToDelete.count > 1 ? "\(filesToDelete.count) dosya silinsin mi?" : "Dosya silinsin mi?",
                isPresented: Binding(get: { !filesToDelete.isEmpty }, set: { if !$0 { filesToDelete = [] } }),
                presenting: filesToDelete
            ) { items in
                Button("Sil", role: .destructive) { delete(items) }
                Button("Vazgeç", role: .cancel) {}
            } message: { items in
                let subject = items.count == 1 ? "\(items[0].title) FePlay'den" : "Seçilen dosyalar FePlay'den"
                Text("\(subject) silinecek. Başka yerde kopyası yoksa geri getirilemez.")
            }
            .alert("Klasör silinsin mi?", isPresented: isPresent($folderToDelete), presenting: folderToDelete) { folder in
                Button("Sil", role: .destructive) { model.whenOpen(folder.isLocked) { library.deleteFolder(folder.id) } }
                Button("Vazgeç", role: .cancel) {}
            } message: { folder in
                Text("\(folder.name) klasörü silinecek. İçindeki dosyalar silinmez, ana listeye taşınır\(folder.isLocked ? " ve artık kilitli olmaz" : "").")
            }
    }

    private func withSheets(_ content: some View) -> some View {
        content
            .fileSettingsSheet($settingsTarget, player: model.player)
            .fileInfoSheet($infoTarget, model: model)
            .sheet(item: $moving) { request in
                MoveSheet(library: library, request: request) { endEditing() }
            }
            .sheet(item: $addingToPlaylist) { request in
                AddToPlaylistSheet(store: model.playlists, request: request, isLockOpen: model.lock.isOpen) { endEditing() }
                    .accessibilityAction(.magicTap) { model.player.toggle() }
            }
            .sheet(item: $sharing) { request in
                ShareSheet(urls: request.urls) {
                    sharing = nil
                    // FePlay'in kendisiyle de paylaşılmış olabilir.
                    model.receiveShared()
                }
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
    }

    // MARK: Klasörler

    private var folderSection: some View {
        Section {
            ForEach(library.folders) { folder in
                // NavigationLink, seçilebilen listede klasörü üst üste iki kez açabiliyor.
                Group {
                    if isEditing {
                        folderRow(folder)
                    } else {
                        Button { openFolder(folder.id) } label: { folderRow(folder) }.buttonStyle(.plain)
                    }
                }
                .selectionDisabled()
                .contextMenu {
                    folderActions(folder)
                    Button("Sil", systemImage: "trash", role: .destructive) { askToDelete(folder) }
                }
                .rowActions {
                    Button("Sil", systemImage: "trash") { askToDelete(folder) }
                } others: {
                    folderActions(folder)
                }
            }
        } header: {
            header("Klasörler")
        }
    }

    private func folderRow(_ folder: SavedFolder) -> some View {
        HStack(spacing: 8) {
            ListRow(
                symbol: folder.isLocked && !model.lock.isOpen ? "lock.fill" : "folder.fill",
                name: folder.name, detail: detail(folder)
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private func detail(_ folder: SavedFolder) -> String {
        if folder.isLocked, !model.lock.isOpen { return "Kilitli klasör" }
        let count = library.count(in: folder.id)
        let detail = count == 0 ? "Boş klasör" : "Klasör, \(count) dosya"
        return folder.isLocked ? "\(detail), kilidi açık" : detail
    }

    @ViewBuilder
    private func folderActions(_ folder: SavedFolder) -> some View {
        Button("Yeniden Adlandır", systemImage: "pencil") {
            model.whenOpen(folder.isLocked) { ask(.folder(folder), suggesting: folder.name) }
        }
        LockButton(model: model, target: .folder(folder)) { locking = .folder(folder) }
    }

    private func askToDelete(_ folder: SavedFolder) {
        model.whenOpen(folder.isLocked) { folderToDelete = folder }
    }

    // MARK: Dosyalar

    private func fileSection(_ files: [SavedItem]) -> some View {
        Section {
            if files.isEmpty {
                Text(emptyText).selectionDisabled()
            }
            ForEach(files) { item in
                row(item, in: files)
                    .contextMenu {
                        if !isEditing {
                            fileActions(item)
                            moveActions(item, in: files)
                            Button("Sil", systemImage: "trash", role: .destructive) { filesToDelete = [item] }
                        }
                    }
                    .rowActions {
                        // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
                        Button("Sil", systemImage: "trash") { filesToDelete = [item] }
                    } others: {
                        fileActions(item)
                        moveActions(item, in: files)
                    }
            }
            .onMove(perform: isEditing && !isSearching ? { library.move(files, from: $0, to: $1) } : nil)
        } header: {
            // Klasör yokken başlık yalnızca ekran adını yineler.
            if folderID == nil, !isSearching, !library.folders.isEmpty { header("Dosyalar") }
        }
    }

    @ViewBuilder
    private func row(_ item: SavedItem, in files: [SavedItem]) -> some View {
        let label = SavedRow(
            item: item, positions: model.positions, note: folderNote(item),
            hasOwnSettings: model.fileSettings.hasOwn(item.fingerprint)
        )
        if isEditing {
            // Dokunmayı liste yönetir; VoiceOver'ın çift dokunuşu burada açıkça karşılanır.
            label
                .accessibilityAddTraits(selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { selection.formSymmetricDifference([item.id]) }
        } else {
            Button { model.openSaved(files, at: item.id) } label: { label }.buttonStyle(.plain)
        }
    }

    /// Ana listedeki arama klasörlerin içine de baktığı için dosyanın yeri söylenir.
    private func folderNote(_ item: SavedItem) -> String? {
        guard isSearching, folderID == nil, let folder = library.folder(item.folderID) else { return nil }
        return "\(folder.name) klasöründe"
    }

    private var emptyText: String {
        if isSearching {
            let isPartial = folderID == nil && !model.hiddenFolders.isEmpty
            return "Aramaya uyan dosya yok.\(isPartial ? " Kilitli klasörlerin içine bakılmadı." : "")"
        }
        if folderID != nil { return "Bu klasör boş. Bir dosyayı buraya koymak için dosyanın Klasöre Taşı eylemini kullan." }
        if !library.folders.isEmpty { return "Ana listede dosya yok." }
        return "Henüz kaydedilen dosya yok. Başka bir uygulamadan FePlay ile dosya paylaş ya da bir dosyayı açıp oynatıcıdaki Kaydedilenlere ekle düğmesine bas; kopyası burada kalır."
    }

    @ViewBuilder
    private func fileActions(_ item: SavedItem) -> some View {
        Button("Yeniden Adlandır", systemImage: "pencil") { ask(.file(item), suggesting: item.title) }
        Button("Paylaş", systemImage: "square.and.arrow.up") { share([item]) }
        Button("Klasöre Taşı", systemImage: "folder") { moving = MoveRequest(ids: [item.id], from: item.folderID) }
        Button("Çalma Listesine Ekle", systemImage: "text.badge.plus") {
            addingToPlaylist = AddToPlaylistRequest(itemIDs: [item.id])
        }
        FileSettingsButton { settingsTarget = FileSettingsTarget(item) }
        FileInfoButton { infoTarget = model.fileInfo(for: item) }
    }

    @ViewBuilder
    private func moveActions(_ item: SavedItem, in files: [SavedItem]) -> some View {
        if !isSearching {
            if item.id != files.first?.id {
                Button("Yukarı Taşı", systemImage: "arrow.up") { move(item, .up, in: files) }
            }
            if item.id != files.last?.id {
                Button("Aşağı Taşı", systemImage: "arrow.down") { move(item, .down, in: files) }
            }
            if item.id != files.first?.id {
                Button("En Başa Taşı", systemImage: "arrow.up.to.line") { move(item, .top, in: files) }
            }
        }
    }

    // MARK: Çubuklar

    @ToolbarContentBuilder
    private func toolbar(_ files: [SavedItem]) -> some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .topBarLeading) {
                let all = Set(files.map(\.id))
                let isAllSelected = !all.isEmpty && all.isSubset(of: selection)
                Button(isAllSelected ? "Seçimi Kaldır" : "Tümünü Seç") { selection = isAllSelected ? [] : all }
                    .disabled(files.isEmpty)
            }
        } else {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Sıralama", selection: Bindable(library).sort) {
                        ForEach(SavedSort.allCases) { Text($0.title).tag($0) }
                    }
                    if folderID == nil {
                        Button("Yeni Klasör", systemImage: "folder.badge.plus") { ask(.newFolder, suggesting: "") }
                    }
                } label: {
                    Label("Sıralama ve klasör", systemImage: "ellipsis")
                }
            }
        }
        if isEditing || !files.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                Button(isEditing ? "Bitti" : "Düzenle") {
                    if isEditing { endEditing() } else { withAnimation { editMode = .active } }
                }
            }
        }
    }

    private func selectionBar(_ selected: [SavedItem]) -> some View {
        HStack(spacing: 4) {
            Text(selected.isEmpty ? "Dosya seç" : "\(selected.count) dosya seçildi")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                barButton("Paylaş", "square.and.arrow.up") { share(selected) }
                barButton("Klasöre taşı", "folder") {
                    moving = MoveRequest(ids: Set(selected.map(\.id)), from: folderID)
                }
                barButton("Çalma listesine ekle", "text.badge.plus") {
                    addingToPlaylist = AddToPlaylistRequest(itemIDs: selected.map(\.id))
                }
                barButton("Sil", "trash") { filesToDelete = selected }
            }
            .disabled(selected.isEmpty)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 12)
    }

    private func barButton(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }

    /// Sistemin gri başlık rengi yeterli kontrastı vermiyor.
    private func header(_ title: String) -> some View {
        Text(title).foregroundStyle(Color.primary)
    }

    // MARK: İşler

    private func ask(_ next: Naming, suggesting suggestion: String) {
        name = suggestion
        naming = next
    }

    private func finish(_ naming: Naming) {
        switch naming {
        case let .file(item): model.renameSaved(item, to: name)
        case let .folder(folder): library.renameFolder(folder.id, to: name)
        case .newFolder: library.addFolder(name)
        }
    }

    private func move(_ item: SavedItem, _ step: LibraryStore.MoveStep, in files: [SavedItem]) {
        let position = withAnimation { library.move(item.id, step, in: files) }
        guard let position else { return }
        Announcer.say("\(item.title), \(position + 1). sırada")
    }

    private func share(_ items: [SavedItem]) {
        Task {
            if let urls = await library.prepareForSharing(items) { sharing = ShareRequest(urls: urls) }
        }
    }

    private func delete(_ items: [SavedItem]) {
        withAnimation { model.deleteSaved(Set(items.map(\.id))) }
        selection = []
        if visible.isEmpty { endEditing() }
    }

    private func endEditing() {
        withAnimation { editMode = .inactive }
        selection = []
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}
