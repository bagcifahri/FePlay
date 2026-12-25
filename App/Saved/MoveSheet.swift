import SwiftUI

struct MoveRequest: Identifiable {
    let id = UUID()
    let ids: Set<UUID>
    /// Dosyaların şu anki klasörü; `nil` ana listedir.
    let from: UUID?

    init(ids: Set<UUID>, from: UUID?) {
        self.ids = ids
        self.from = from
    }
}

/// Dosyaların taşınacağı klasörü seçtirir.
struct MoveSheet: View {
    let library: LibraryStore
    let request: MoveRequest
    let onMoved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isNamingFolder = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Yeni Klasör", systemImage: "folder.badge.plus") {
                        name = ""
                        isNamingFolder = true
                    }
                }
                Section {
                    row("Ana liste", symbol: "books.vertical", folderID: nil)
                    ForEach(library.folders) { folder in
                        row(folder.name, symbol: folder.isLocked ? "lock.fill" : "folder", folderID: folder.id, isLocked: folder.isLocked)
                    }
                }
            }
            .navigationTitle("Klasöre taşı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
            .alert("Yeni klasör", isPresented: $isNamingFolder) {
                TextField("Ad", text: $name)
                Button("Oluştur ve Taşı") {
                    // Aynı adda klasör varsa o kullanılır.
                    if let folder = library.folder(named: name) ?? library.addFolder(name) { move(to: folder.id, name: folder.name) }
                }
                Button("Vazgeç", role: .cancel) {}
            }
        }
    }

    private func row(_ title: String, symbol: String, folderID: UUID?, isLocked: Bool = false) -> some View {
        let isCurrent = folderID == request.from
        return Button { move(to: folderID, name: title) } label: {
            HStack {
                Label(title, systemImage: symbol).foregroundStyle(Color.primary)
                Spacer()
                if isCurrent { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isLocked ? "\(title), kilitli" : title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func move(to folderID: UUID?, name: String) {
        library.put(request.ids, in: folderID)
        dismiss()
        onMoved()
        Announcer.say("Taşındı: \(name)")
    }
}
