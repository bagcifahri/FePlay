import SwiftUI

struct Scrubber: View {
    let player: PlayerController

    /// Parmak çubuğun üzerindeyken gösterilen konum; bırakınca oraya gidilir.
    @State private var dragged: Double?

    var body: some View {
        let end = max(player.duration, 1)
        let shown = min(dragged ?? player.time, end)
        VStack(spacing: 2) {
            SeekSlider(value: shown, end: end) {
                dragged = $0
            } onRelease: { target in
                dragged = nil
                player.seek(to: target)
                Announcer.say(TimeText.spoken(target), isDetail: true)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(TimeText.clock(shown))
                Spacer()
                Text("-" + TimeText.clock(player.duration.rounded(.down) - shown.rounded(.down)))
            }
            .font(.subheadline.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zaman çubuğu")
        .accessibilityValue("\(TimeText.spoken(shown)), toplam \(TimeText.spoken(player.duration))")
        .accessibilityAdjustableAction { direction in
            let chosen = Double(player.settings.scrubberStep)
            let step = chosen > 0 ? chosen : Self.accessibilityStep(for: player.duration)
            switch direction {
            case .increment: player.skip(step)
            case .decrement: player.skip(-step)
            @unknown default: break
            }
        }
        .accessibilityActions {
            if player.canGo(.forward, by: .bookmark) {
                Button("Sonraki yer işareti") { player.go(.forward, by: .bookmark) }
                Button("Önceki yer işareti") { player.go(.back, by: .bookmark) }
            }
        }
        .disabled(player.status != .ready)
    }

    /// Kısa dosyada ince, uzun dosyada geniş adımlar.
    static func accessibilityStep(for duration: Double) -> Double {
        switch duration {
        case ..<120: 5
        case ..<600: 10
        case ..<3600: 30
        case ..<7200: 60
        default: 300
        }
    }
}
