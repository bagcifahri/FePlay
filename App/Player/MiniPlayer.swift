import SwiftUI

/// Oynatıcı küçültüldüğünde listenin altında duran çubuk.
struct MiniPlayer: View {
    let player: PlayerController

    var body: some View {
        // Tam ekran açılırken aynı düğmeler VoiceOver'da iki kez bulunmasın.
        if let item = player.current, !player.isPresented {
            HStack(spacing: 4) {
                Button { player.isPresented = true } label: {
                    HStack(spacing: 12) {
                        Artwork(image: player.details.artwork, kind: item.kind, cornerRadius: 8)
                            .frame(width: 44, height: 44)
                        Text(item.title)
                            .font(.headline)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Oynatıcı, \(item.title)")
                .accessibilityHint("Oynatıcıyı tam ekran açar.")

                PlayPauseButton(player: player, size: 34)
                    .disabled(player.status != .ready)

                Button { player.close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Oynatmayı bitir")
            }
            .buttonStyle(.plain)
            .padding(8)
            .background(alignment: .bottomLeading) { MiniProgress(player: player) }
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }
}

/// Çubuğun altındaki ince ilerleme çizgisi. Ayrı bir görünümdür; saniyede iki kez yalnızca bu çizilir.
private struct MiniProgress: View {
    let player: PlayerController

    var body: some View {
        let progress = CGFloat(min(1, player.time / max(player.duration, 1)))
        GeometryReader { proxy in
            Rectangle()
                .fill(.tint)
                .frame(width: proxy.size.width * progress, height: 3)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}
