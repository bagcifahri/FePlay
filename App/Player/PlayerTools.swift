import SwiftUI

/// Yer işareti, tekrar, ekolayzer, dosyaya özel ayarlar ve uyku zamanlayıcısı düğmeleri.
struct PlayerTools: View {
    let player: PlayerController
    let onShowBookmarks: () -> Void
    let onShowEqualizer: () -> Void
    let onShowFileSettings: () -> Void

    var body: some View {
        let own = player.ownSettings
        VStack(spacing: 8) {
            // Altı düğme dar telefonda da sığsın diye aralığı yalnızca Spacer verir.
            HStack(spacing: 0) {
                button("Yer işareti ekle", "bookmark") { player.addBookmark() }
                Spacer()
                button("Yer işaretleri", "list.bullet", action: onShowBookmarks)
                    .accessibilityValue(countText)
                Spacer()
                button(loopLabel, loopSymbol) { player.advanceLoop() }
                    .accessibilityValue(loopValue)
                Spacer()
                button("Ekolayzer", "slider.vertical.3", action: onShowEqualizer)
                    .accessibilityValue(player.settings.equalizer.summary + (own.contains(\.equalizer) ? ", bu dosyaya özel" : ""))
                Spacer()
                button("Bu dosyanın ayarları", own.isEmpty ? "gearshape" : "gearshape.fill", action: onShowFileSettings)
                    .accessibilityValue(own.isEmpty ? "Genel ayarlar" : "Özel ayar var")
                Spacer()
                SleepMenu(timer: player.sleepTimer)
            }
            .disabled(player.status != .ready)
            if let loopText {
                Text(loopText).font(.subheadline.monospacedDigit()).accessibilityHidden(true)
            }
        }
    }

    private func button(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            ToolIcon(symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var countText: String {
        let count = player.bookmarks.bookmarks(for: player.current).count
        return count == 0 ? "Yok" : "\(count) işaret"
    }

    // MARK: Tekrar

    private var loopLabel: String {
        switch player.loop {
        case .off: "Tekrar başlangıcını koy"
        case .started: "Tekrar bitişini koy"
        case .on: "Tekrarı kapat"
        }
    }

    private var loopSymbol: String {
        switch player.loop {
        case .off: "repeat"
        case .started: "a.circle"
        case .on: "repeat.circle.fill"
        }
    }

    private var loopValue: String {
        switch player.loop {
        case .off: ""
        case let .started(start): "Başlangıç \(TimeText.spoken(start))"
        case let .on(range): "\(TimeText.spoken(range.lowerBound)) ile \(TimeText.spoken(range.upperBound)) arası"
        }
    }

    private var loopText: String? {
        switch player.loop {
        case .off: nil
        case let .started(start): "Tekrar: \(TimeText.clock(start)) – bitişi seç"
        case let .on(range): "Tekrar: \(TimeText.clock(range.lowerBound)) – \(TimeText.clock(range.upperBound))"
        }
    }
}

private struct ToolIcon: View {
    let symbol: String
    var text: String?

    var body: some View {
        // Büyük yazıda sığmazsa yalnızca simge kalır.
        ViewThatFits(in: .horizontal) {
            if let text {
                HStack(spacing: 6) {
                    Image(systemName: symbol)
                    Text(text).lineLimit(1).fixedSize()
                }
                .padding(.horizontal, 14)
            }
            Image(systemName: symbol)
        }
        .font(.headline)
        .frame(minWidth: 48, minHeight: 48)
        .background(.white.opacity(0.16), in: Capsule())
        .contentShape(Capsule())
    }
}

private struct SleepMenu: View {
    let timer: SleepTimer

    var body: some View {
        Menu {
            if timer.mode != nil {
                Button("Zamanlayıcıyı Kapat", systemImage: "xmark") {
                    timer.cancel()
                    Announcer.say("Uyku zamanlayıcısı kapatıldı")
                }
                if timer.minutesLeft != nil {
                    Button("5 Dakika Uzat", systemImage: "plus") {
                        timer.extend(minutes: 5)
                        Announcer.say("Uyku zamanlayıcısı: \(value)")
                    }
                }
            }
            ForEach(SleepTimer.choices, id: \.self) { minutes in
                Button("\(minutes) dakika") {
                    timer.start(minutes: minutes)
                    Announcer.say("\(minutes) dakika sonra duracak")
                }
            }
            Button("Dosya Bitince") {
                timer.startUntilEndOfFile()
                Announcer.say("Dosya bitince duracak")
            }
        } label: {
            ToolIcon(symbol: timer.mode == nil ? "moon.zzz" : "moon.zzz.fill", text: shortText)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Uyku zamanlayıcısı")
        .accessibilityValue(value)
    }

    private var shortText: String? {
        switch timer.mode {
        case nil: nil
        case .until: "\(timer.minutesLeft ?? 0) dk"
        case .endOfFile: "Bitince"
        }
    }

    private var value: String {
        switch timer.mode {
        case nil: "Kapalı"
        case .until: "\(timer.minutesLeft ?? 0) dakika kaldı"
        case .endOfFile: "Dosya bitince"
        }
    }
}
