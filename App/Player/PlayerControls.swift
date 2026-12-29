import SwiftUI

/// Önceki, geri sar, oynat, ileri sar, sonraki.
struct TransportControls: View {
    let player: PlayerController

    var body: some View {
        let settings = player.settings
        let isReady = player.status == .ready
        HStack(spacing: 0) {
            navigationButton(.back, "backward.end.fill")
            if player.isBook {
                stepButton(.back)
                BookPlayPauseButton(player: player)
                    .frame(maxWidth: .infinity)
                    .disabled(!isReady)
                stepButton(.forward)
            } else {
                button("\(TimeText.spoken(Double(settings.skipBackward))) geri") {
                    SkipIcon(name: "gobackward", seconds: settings.skipBackward)
                } action: { player.skipBackward() }
                    .disabled(!isReady)
                PlayPauseButton(player: player, size: 72)
                    .frame(maxWidth: .infinity)
                    .disabled(!isReady)
                button("\(TimeText.spoken(Double(settings.skipForward))) ileri") {
                    SkipIcon(name: "goforward", seconds: settings.skipForward)
                } action: { player.skipForward() }
                    .disabled(!isReady)
            }
            navigationButton(.forward, "forward.end.fill")
        }
    }

    /// Kitapta seçili dolaşma şekli kadar gider.
    private func stepButton(_ direction: PlayerController.Direction) -> some View {
        let isForward = direction == .forward
        let step = player.bookStep
        return button(step.label(isForward: isForward)) {
            if let seconds = step.seconds {
                SkipIcon(name: isForward ? "goforward" : "gobackward", seconds: Int(seconds))
            } else {
                Image(systemName: isForward ? "chevron.forward.2" : "chevron.backward.2").font(.system(size: 28, weight: .semibold))
            }
        } action: { player.step(direction) }
            .disabled(player.status != .ready)
    }

    private func navigationButton(_ direction: PlayerController.Direction, _ symbol: String) -> some View {
        let role = player.settings.buttonRole
        return button(label(direction, role)) {
            Image(systemName: symbol).font(.system(size: 24, weight: .semibold))
        } action: { player.go(direction, by: role) }
            .disabled(!player.canGo(direction, by: role))
    }

    private func label(_ direction: PlayerController.Direction, _ role: NavigationRole) -> String {
        let isBack = direction == .back
        switch role {
        case .file: return isBack ? "Önceki" : "Sonraki"
        case .bookmark: return isBack ? "Önceki yer işareti" : "Sonraki yer işareti"
        case .skip, .longSkip: return "\(TimeText.spoken(Double(player.settings.longSkip))) \(isBack ? "geri" : "ileri")"
        }
    }

    private func button(_ label: String, @ViewBuilder icon: () -> some View, action: @escaping () -> Void) -> some View {
        let icon = icon()
        return Button {
            Haptics.tap()
            action()
        } label: {
            icon.frame(maxWidth: .infinity, minHeight: 64).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// iOS'ta yalnızca bazı sürelerin sayılı simgesi var; diğerlerinde sayı simgenin altına yazılır.
private struct SkipIcon: View {
    let name: String
    let seconds: Int

    var body: some View {
        if [5, 10, 15, 30, 45, 60, 75, 90].contains(seconds) {
            Image(systemName: "\(name).\(seconds)").font(.system(size: 32, weight: .semibold))
        } else {
            VStack(spacing: 2) {
                Image(systemName: name).font(.system(size: 26, weight: .semibold))
                Text("\(seconds)").font(.system(size: 13, weight: .bold))
            }
        }
    }
}

struct PlayPauseButton: View {
    let player: PlayerController
    let size: CGFloat

    var body: some View {
        Button {
            Haptics.tap()
            player.toggle()
        } label: {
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

/// Kitapta çift dokunuş oynatıp duraklatır, VoiceOver'da tek parmakla yukarı aşağı kaydırmak kitapta dolaştırır.
private struct BookPlayPauseButton: View {
    let player: PlayerController

    var body: some View {
        let step = player.bookStep
        PlayPauseButton(player: player, size: 72)
            .accessibilityHint("Yukarı kaydırınca: \(step.label(isForward: true)). Aşağı kaydırınca: \(step.label(isForward: false)).")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.step(.forward)
                case .decrement: player.step(.back)
                @unknown default: break
                }
            }
    }
}

struct SpeedMenu: View {
    @Bindable var player: PlayerController
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Menu {
            Picker("Hız", selection: $player.rate) {
                ForEach(player.settings.rates(including: player.rate, isBook: player.isBook), id: \.self) { rate in
                    Text(short(rate)).accessibilityLabel(spoken(rate)).tag(rate)
                }
            }
        } label: {
            HStack {
                Image(systemName: "gauge.with.dots.needle.67percent")
                VStack(alignment: .leading, spacing: 0) {
                    Text(RateText.short(player.rate))
                    // Çok büyük yazıda sığmaz; menüde yine görünür.
                    if let words = words(at: player.rate), !textSize.isAccessibilitySize {
                        Text("\(words) kelime/dk").font(.caption.bold()).lineLimit(1)
                    }
                }
            }
            .font(.headline)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(.white.opacity(0.16), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hız")
        .accessibilityValue(spoken(player.rate) + (player.hasOwnRate ? ", bu dosyaya özel" : ""))
    }

    /// Yalnızca kitapta.
    private func words(at rate: Float) -> Int? {
        player.isBook ? player.pace.wordsPerMinute(at: rate, voice: player.settings.bookVoice, book: player.book) : nil
    }

    private func short(_ rate: Float) -> String {
        words(at: rate).map { RateText.short(rate, wordsPerMinute: $0) } ?? RateText.short(rate)
    }

    private func spoken(_ rate: Float) -> String {
        words(at: rate).map { RateText.spoken(rate, wordsPerMinute: $0) } ?? RateText.spoken(rate)
    }
}
