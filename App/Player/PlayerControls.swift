import SwiftUI

/// Önceki, geri sar, oynat, ileri sar, sonraki.
struct TransportControls: View {
    let player: PlayerController

    var body: some View {
        let seconds = Int(PlayerController.skipInterval)
        let isReady = player.status == .ready
        HStack(spacing: 0) {
            button("Önceki", "backward.end.fill", size: 24) { player.previous() }
            button("\(seconds) saniye geri", "gobackward.\(seconds)", size: 32) { player.skip(-PlayerController.skipInterval) }
                .disabled(!isReady)
            PlayPauseButton(player: player, size: 72)
                .frame(maxWidth: .infinity)
                .disabled(!isReady)
            button("\(seconds) saniye ileri", "goforward.\(seconds)", size: 32) { player.skip(PlayerController.skipInterval) }
                .disabled(!isReady)
            button("Sonraki", "forward.end.fill", size: 24) { player.next() }
                .disabled(!player.hasNext)
        }
    }

    private func button(_ label: String, _ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct PlayPauseButton: View {
    let player: PlayerController
    let size: CGFloat

    var body: some View {
        Button { player.toggle() } label: {
            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "Duraklat" : "Oynat")
        // `.startsMediaSession` bilerek yok: VoiceOver'ı susturur. iOS 27.3'te oynatınca VoiceOver'ın sesi
        // tamamen kaybolduğu için şüpheli olarak çıkarıldı.
    }
}

struct SpeedMenu: View {
    @Bindable var player: PlayerController

    var body: some View {
        Menu {
            Picker("Hız", selection: $player.rate) {
                ForEach(PlayerController.rates, id: \.self) { rate in
                    Text(RateText.short(rate)).accessibilityLabel(RateText.spoken(rate)).tag(rate)
                }
            }
        } label: {
            Label(RateText.short(player.rate), systemImage: "gauge.with.dots.needle.67percent")
                .font(.headline)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(.white.opacity(0.16), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hız")
        .accessibilityValue(RateText.spoken(player.rate))
    }
}
