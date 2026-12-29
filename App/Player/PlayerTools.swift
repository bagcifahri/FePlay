import SwiftUI

/// Yer işareti, tekrar, ekolayzer (kitapta belgede arama), dosyaya özel ayarlar ve uyku zamanlayıcısı düğmeleri.
struct PlayerTools: View {
    let player: PlayerController
    let onShowBookmarks: () -> Void
    let onShowEqualizer: () -> Void
    let onShowSearch: () -> Void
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
                if player.isBook {
                    button("Belgede ara", "magnifyingglass", action: onShowSearch)
                } else {
                    button("Ekolayzer", "slider.vertical.3", action: onShowEqualizer)
                        .accessibilityValue(player.settings.equalizer.summary + (own.contains(\.equalizer) ? ", bu dosyaya özel" : ""))
                }
                Spacer()
                button("Bu dosyanın ayarları", own.isEmpty ? "gearshape" : "gearshape.fill", action: onShowFileSettings)
                    .accessibilityValue(own.isEmpty ? "Genel ayarlar" : "Özel ayar var")
                Spacer()
                SleepMenu(timer: player.sleepTimer)
            }
            .disabled(player.status != .ready)
            // VoiceOver bunları düğmelerin değerinden okur.
            ForEach([loopText, sleepText].compactMap { $0 }, id: \.self) {
                Text($0).font(.subheadline.monospacedDigit()).accessibilityHidden(true)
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

    private var sleepText: String? {
        player.sleepTimer.mode == nil ? nil : "Uyku: \(player.sleepTimer.summary)"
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
        case let .started(start): "Başlangıç \(TimeText.spoken(player.shown(start)))"
        case let .on(range): "\(TimeText.spoken(player.shown(range.lowerBound))) ile \(TimeText.spoken(player.shown(range.upperBound))) arası"
        }
    }

    private var loopText: String? {
        switch player.loop {
        case .off: nil
        case let .started(start): "Tekrar: \(TimeText.clock(player.shown(start))) – bitişi seç"
        case let .on(range): "Tekrar: \(TimeText.clock(player.shown(range.lowerBound))) – \(TimeText.clock(player.shown(range.upperBound)))"
        }
    }
}

private struct ToolIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.headline)
            .frame(minWidth: 48, minHeight: 48)
            .background(.white.opacity(0.16), in: Capsule())
            .contentShape(Capsule())
    }
}

private extension SleepTimer {
    var summary: String {
        switch mode {
        case nil: "Kapalı"
        case .until: "\(minutesLeft ?? 0) dakika kaldı"
        case .endOfFile: "Dosya bitince"
        }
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
                        Announcer.say("Uyku zamanlayıcısı: \(timer.summary)")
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
            ToolIcon(symbol: timer.mode == nil ? "moon.zzz" : "moon.zzz.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Uyku zamanlayıcısı")
        .accessibilityValue(timer.summary)
    }
}
