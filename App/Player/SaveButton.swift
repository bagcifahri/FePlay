import SwiftUI

/// Oynatıcıdaki "Kaydedilenlere ekle" düğmesi.
struct SaveButton: View {
    let player: PlayerController
    let library: LibraryStore
    var isCompact = false

    var body: some View {
        if let item = player.current {
            let isSaved = library.isSaved(item)
            let isSaving = library.isSaving(item.fingerprint)
            let title = isSaved ? "Kaydedildi" : isSaving ? "Kaydediliyor" : "Kaydedilenlere ekle"
            let symbol = isSaved ? "checkmark" : "square.and.arrow.down"
            Button {
                let duration = player.status == .ready && player.duration > 0 ? player.duration : nil
                Task { await library.save(item, duration: duration) }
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
            .disabled(isSaved || isSaving)
            .accessibilityLabel(title)
            .task(id: item.url) { await library.verify(item.fingerprint, at: item.url) }
        }
    }
}
