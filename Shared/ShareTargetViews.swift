import SwiftUI

/// Paylaşma ekranında klasör ve çalma listesi seçimine götüren satırlar.
struct ShareTargetRows: View {
    let model: ShareModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nereye eklensin?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if !model.targets.folders.isEmpty {
                NavigationLink { FolderChoice(model: model) } label: {
                    row("Klasör", value: model.chosenFolder?.name ?? "Seçilmedi", symbol: "folder")
                }
            }
            if !model.targets.playlists.isEmpty {
                NavigationLink { PlaylistChoice(model: model) } label: {
                    let names = model.chosenPlaylists.map(\.name)
                    row("Çalma listeleri", value: names.isEmpty ? "Seçilmedi" : ShareText.list(names), symbol: "music.note.list")
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, value: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(value).font(.subheadline)
            }
            .foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").foregroundStyle(.tint).accessibilityHidden(true)
        }
        .padding(16)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct FolderChoice: View {
    let model: ShareModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                TargetRow(name: "Klasör seçme", isLocked: false, isSelected: model.destination.folderID == nil) { choose(nil) }
                ForEach(model.targets.folders) { folder in
                    TargetRow(name: folder.name, isLocked: folder.isLocked, isSelected: model.destination.folderID == folder.id) {
                        choose(folder.id)
                    }
                }
            } footer: {
                Text("Klasöre konan dosya Kaydedilenler'e taşınır, Gelenler'de kalmaz.").foregroundStyle(Color.primary)
            }
        }
        .navigationTitle("Klasör seç")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ id: UUID?) {
        if model.choose(folder: id) { dismiss() }
    }
}

private struct PlaylistChoice: View {
    let model: ShareModel

    var body: some View {
        List {
            Section {
                ForEach(model.targets.playlists) { playlist in
                    TargetRow(
                        name: playlist.name, isLocked: playlist.isLocked,
                        isSelected: model.destination.playlistIDs.contains(playlist.id)
                    ) {
                        model.toggle(playlist: playlist.id)
                    }
                }
            } footer: {
                Text("Birden çok liste seçebilirsin. Listeye eklenen dosya Kaydedilenler'e taşınır, Gelenler'de kalmaz.")
                    .foregroundStyle(Color.primary)
            }
        }
        .navigationTitle("Çalma listesi seç")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TargetRow: View {
    let name: String
    let isLocked: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(name).foregroundStyle(Color.primary)
                if isLocked { Image(systemName: "lock.fill").foregroundStyle(.tint) }
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isLocked ? "\(name), kilitli" : name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
