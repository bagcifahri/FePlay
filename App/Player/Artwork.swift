import SwiftUI

/// Dosyanın kapağı; kapağı yoksa FePlay renklerinde bir simge.
struct Artwork: View {
    let image: UIImage?
    let kind: MediaItem.Kind
    let cornerRadius: CGFloat

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [Color(red: 0.36, green: 0.28, blue: 0.91), Color(red: 0.89, green: 0.29, blue: 0.59)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            Image(systemName: kind.symbol)
                                .font(.system(size: proxy.size.width * 0.4, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Kapağın renklerinden gelen koyu arka plan. Beyaz yazı her kapakta okunur.
struct PlayerBackground: View {
    let image: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.17, green: 0.12, blue: 0.42), Color(red: 0.05, green: 0.04, blue: 0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
            if let image {
                Color.clear
                    .overlay { Image(uiImage: image).resizable().scaledToFill().blur(radius: 60, opaque: true) }
                    .clipped()
                // Bembeyaz kapakta bile beyaz yazının kontrastı en az 5:1 kalır.
                Color.black.opacity(0.7)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
