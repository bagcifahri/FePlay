import SwiftUI

/// Oynatıcıda, kayıtlı olmayan dosyayı "Kaydedilenlere ekle", kayıtlı olanı "Sil" düğmesi.
struct SaveButton: View {
    let player: PlayerController
    let library: LibraryStore
    var isCompact = false
    /// Silmeden önce sorulması için kaydı bildirir.
    let onDelete: (SavedItem) -> Void

    var body: some View {
        if let item = player.current {
            let isSaved = library.isSaved(item)
            let isSaving = library.isSaving(item.fingerprint)
            let title = isSaved ? "Sil" : isSaving ? "Kaydediliyor" : "Kaydedilenlere ekle"
            let symbol = isSaved ? "trash" : "square.and.arrow.down"
            Button {
                if isSaved { findAndDelete(item) } else { save(item) }
            } label: {
                Group {
                    if isCompact {
                        Image(systemName: symbol).frame(minWidth: 48)
                    } else {
                        // Büyük yazıda sığmazsa yalnızca simge kalır.
                        ViewThatFits(in: .horizontal) {
                            Label(title, systemImage: symbol).lineLimit(1).padding(.horizontal, 16)
                            Image(systemName: symbol).frame(minWidth: 48)
                        }
                    }
                }
                .font(.headline)
                .frame(minHeight: 48)
                .background(.white.opacity(0.16), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isSaving)
            // Başka yerden açılmış dosyanın kendisi değil, yalnızca kopyası silinir.
            .accessibilityLabel(isSaved && !library.contains(item.url) ? "Kaydedilenlerden sil" : title)
            .task(id: item.url) { await library.verify(item.fingerprint, at: item.url) }
        }
    }

    private func save(_ item: MediaItem) {
        let duration = player.status == .ready && player.duration > 0 ? player.duration : nil
        Task { await library.save(item, duration: duration) }
    }

    /// Aynı ad ve boyutta başka bir kayıt da olabilir; içeriğe bakılıp doğru olan bulunur.
    private func findAndDelete(_ item: MediaItem) {
        Task {
            guard let id = await library.verify(item.fingerprint, at: item.url) else { return }
            if let saved = library.items.first(where: { $0.id == id }) { onDelete(saved) }
        }
    }
}
