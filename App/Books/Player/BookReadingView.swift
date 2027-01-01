import SwiftUI

/// Okunan cümle; hazırlanırken bunu söyler.
struct BookReadingView: View {
    let player: PlayerController

    var body: some View {
        Group {
            if let book = player.book {
                Text(book.sentence(at: book.offset(at: player.time)).text)
                    .font(.title3)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityLabel(book.sentence(at: book.offset(at: player.time)).text)
            } else if player.status == .loading, let scan = player.scan {
                let text = "Sayfalardaki yazı okunuyor: \(scan.done) / \(scan.count)"
                VStack(spacing: 12) {
                    Text(text).font(.headline).multilineTextAlignment(.center)
                    ProgressView(value: Double(scan.done), total: Double(scan.count))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Sayfalardaki yazı okunuyor")
                .accessibilityValue("\(scan.count) sayfadan \(scan.done) sayfa okundu")
                .accessibilityAddTraits(.updatesFrequently)
            } else if player.status == .loading {
                ProgressView("Kitap hazırlanıyor").controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Artwork(image: player.details.artwork, kind: .book, cornerRadius: 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Konum sürgüsü, geçen ve kalan süre, sayfa.
struct BookPosition: View {
    private static let step = 5

    let player: PlayerController

    /// Parmak sürgünün üzerindeyken seçilen yüzde; bırakınca oraya gidilir.
    @State private var dragged: Int?

    var body: some View {
        let offset = player.book.map { $0.offset(at: player.time) } ?? 0
        let percent = player.book?.percent(at: offset) ?? 0
        let shown = dragged.map { Double($0) } ?? player.time / max(player.duration, 1) * 100
        VStack(spacing: 6) {
            SeekSlider(value: shown, end: 100) {
                dragged = Self.rounded($0)
            } onRelease: { target in
                dragged = nil
                player.seek(toPercent: Self.rounded(target))
                Announcer.say("Yüzde \(Self.rounded(target))", isDetail: true)
            } spoken: {
                "Yüzde \(Self.rounded($0))"
            }
            .frame(height: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Konum")
            .accessibilityValue("Yüzde \(percent)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.slide(.forward, percent: Self.step)
                case .decrement: player.slide(.back, percent: Self.step)
                @unknown default: break
                }
            }

            let elapsed = player.shown(player.time)
            let left = player.shown(player.duration).rounded(.down) - elapsed.rounded(.down)
            HStack {
                Text(TimeText.clock(elapsed))
                Spacer()
                Text("-" + TimeText.clock(left))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Geçen süre \(TimeText.spoken(elapsed)), kalan süre \(TimeText.spoken(left))")
            .accessibilityAddTraits(.isStaticText)

            if let book = player.book { place(in: book, at: offset, percent: dragged ?? percent) }
        }
        .font(.subheadline.monospacedDigit())
        .disabled(player.status != .ready)
    }

    private func place(in book: Book, at offset: Int, percent: Int) -> some View {
        let page = book.page(at: offset)
        let count = book.pageStarts.count
        let chapter = book.chapter(at: offset)?.title
        return VStack(spacing: 2) {
            Text("Sayfa \(page) / \(count) · %\(percent)")
            if let chapter { Text(chapter).lineLimit(2) }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sayfa \(page), toplam \(count) sayfa" + (chapter.map { ". Bölüm: \($0)" } ?? ""))
        .accessibilityAddTraits(.isStaticText)
    }

    private static func rounded(_ percent: Double) -> Int { Int((percent / Double(step)).rounded()) * step }
}

/// Sayfaya gitme, dolaşma şekli ve bölümler.
struct BookNavigation: View {
    let player: PlayerController
    let onShowPages: () -> Void
    let onShowChapters: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if textSize.isAccessibilitySize {
            // Büyük yazıda üçü yan yana sığmaz.
            VStack(spacing: 12) {
                BookStepMenu(player: player)
                HStack(spacing: 24) {
                    pages
                    chapters
                }
            }
        } else {
            HStack(spacing: 8) {
                pages
                Spacer(minLength: 0)
                BookStepMenu(player: player)
                Spacer(minLength: 0)
                chapters
            }
        }
    }

    private var pages: some View {
        button("Sayfaya git", "book.pages", action: onShowPages)
    }

    private var chapters: some View {
        let count = player.book?.chapters.count ?? 0
        return button("Bölümler", "list.number", action: onShowChapters)
            .accessibilityValue(count == 0 ? "Yok" : "\(count) bölüm")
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
        .disabled(player.status != .ready)
    }
}

/// Kitapta ileri ve geri gidince ne kadar gidileceğini seçer. VoiceOver'da tek parmakla yukarı aşağı kaydırarak
/// da değişir.
struct BookStepMenu: View {
    @Bindable var player: PlayerController

    var body: some View {
        Menu {
            Picker("Dolaşma şekli", selection: $player.bookStep) {
                ForEach(player.bookSteps, id: \.self) { Text($0.title).tag($0) }
            }
        } label: {
            Label("Dolaşma: \(player.bookStep.title)", systemImage: "arrow.left.and.right")
                .font(.headline)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(.white.opacity(0.16), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dolaşma şekli")
        .accessibilityValue(player.bookStep.title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.changeBookStep(.forward)
            case .decrement: player.changeBookStep(.back)
            @unknown default: break
            }
        }
        .disabled(player.status != .ready)
    }
}
