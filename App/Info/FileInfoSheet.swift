import SwiftUI

/// Bilgisi gösterilecek dosya.
struct FileInfoTarget: Identifiable {
    let id = UUID()
    let item: MediaItem
    /// Listede bilinen süre; bilinmiyorsa dosyadan okunur.
    let duration: Double?
    /// Dosyanın FePlay'deki yeriyle ilgili satırlar.
    let lines: [InfoLine]

    /// Dosyanın içine bakmadan bilinenler.
    func generalLines(progress: FileProgress?) -> [InfoLine] {
        let fileName = item.url.lastPathComponent.withWholeLetters
        let format = item.url.pathExtension.uppercased()
        var lines = [
            InfoLine(title: "Ad", value: item.title),
            InfoLine(title: "Tür", value: item.kind.name),
            InfoLine(title: "Format", value: format.isEmpty ? "Bilinmiyor" : format),
            InfoLine(title: "Büyüklük", value: item.size.formatted(.byteCount(style: .file))),
            InfoLine(title: item.kind == .book ? "Yaklaşık okuma süresi" : "Süre", value: progress.map { TimeText.spoken($0.duration) } ?? "Bilinmiyor"),
        ]
        if let progress {
            if progress.isStarted {
                lines.append(InfoLine(title: "Kalınan yer", value: "\(TimeText.spoken(progress.position)), yüzde \(progress.percent)"))
            }
            let kilobits = Double(item.size) * 8 / 1000 / progress.duration
            if item.kind != .book, kilobits >= 1 {
                lines.append(InfoLine(title: "Ortalama bit hızı", value: "Saniyede \(Int(kilobits.rounded()).formatted()) kilobit"))
            }
        }
        lines.append(InfoLine(title: "Dosyanın özgün adı", value: fileName))
        return lines
    }
}

extension Book {
    var infoLines: [InfoLine] {
        let locale = Locale(identifier: "tr_TR")
        let pages = pageStarts.count.formatted()
        let lines: [InfoLine?] = [
            title.map { InfoLine(title: "Kitabın adı", value: $0) },
            author.map { InfoLine(title: "Yazar", value: $0) },
            language.flatMap { locale.localizedString(forIdentifier: $0) }.map { InfoLine(title: "Dil", value: $0) },
            InfoLine(title: "Sayfa sayısı", value: hasOwnPages ? pages : "Yaklaşık \(pages)"),
            chapters.isEmpty ? nil : InfoLine(title: "Bölüm sayısı", value: chapters.count.formatted()),
            InfoLine(title: "Sözcük sayısı", value: wordCount.formatted()),
        ]
        return lines.compactMap { $0 }
    }
}

/// Listelerdeki eylem.
struct FileInfoButton: View {
    let action: () -> Void

    var body: some View { Button("Dosya Bilgisi", systemImage: "info.circle", action: action) }
}

extension View {
    func fileInfoSheet(_ target: Binding<FileInfoTarget?>, model: AppModel) -> some View {
        sheet(item: target) { target in
            FileInfoSheet(target: target, player: model.player)
                .accessibilityAction(.magicTap) { model.player.toggle() }
        }
    }
}

private struct FileInfoSheet: View {
    let target: FileInfoTarget
    let player: PlayerController

    @Environment(\.dismiss) private var dismiss
    @State private var content: MediaContent?
    @State private var book: Book?
    @State private var bookError: String?
    @State private var isReading = true

    var body: some View {
        NavigationStack {
            List {
                section(nil, target.generalLines(progress: progress))
                section(nil, target.lines)
                // Sonradan gelen bilgiler sonda; VoiceOver okurken yukarıdaki satırlar yer değiştirmesin.
                if let book {
                    section("Kitap", book.infoLines)
                } else if target.item.kind == .book {
                    Section { Text(bookError ?? "Kitap bilgileri okunuyor.") }
                } else if let content {
                    section("Etiketler", content.tagLines)
                    section("Görüntü", content.videoLines)
                    section("Ses", content.audioLines)
                } else {
                    Section {
                        Text(isReading ? "Ses ve görüntü bilgileri okunuyor." : "Ses ve görüntü bilgileri okunamadı. Dosya bozuk veya türü desteklenmiyor olabilir.")
                    }
                }
            }
            .navigationTitle("Dosya bilgisi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .task {
                if target.item.kind == .book {
                    let settings = player.fileSettings.settings(for: target.item.fingerprint).applied(to: player.generalSettings.values)
                    do { book = try await BookReader.read(target.item.url, prefersImages: settings.readsPageImages) } catch { bookError = BookError.message(for: error) }
                } else {
                    content = await MediaContent.read(target.item.url)
                }
                isReading = false
            }
        }
    }

    private var progress: FileProgress? {
        let read = book?.duration ?? content.flatMap { $0.duration > 0 ? $0.duration : nil }
        let item = target.item
        return FileProgress(
            player.positions.entries[item.fingerprint], duration: target.duration ?? read,
            scale: player.timeScale(of: item.kind, item.fingerprint, book: book)
        )
    }

    @ViewBuilder
    private func section(_ title: String?, _ lines: [InfoLine]) -> some View {
        if !lines.isEmpty {
            Section {
                ForEach(lines) { StatusRow(title: $0.title, value: $0.value) }
            } header: {
                if let title { Text(title).foregroundStyle(Color.primary) }
            }
        }
    }
}
