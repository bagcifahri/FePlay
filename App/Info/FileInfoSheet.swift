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
        let fileName = item.url.lastPathComponent
        let format = item.url.pathExtension.uppercased()
        var lines = [
            InfoLine(title: "Ad", value: item.title),
            InfoLine(title: "Tür", value: item.kind.name),
            InfoLine(title: "Format", value: format.isEmpty ? "Bilinmiyor" : format),
            InfoLine(title: "Büyüklük", value: item.size.formatted(.byteCount(style: .file))),
            InfoLine(title: "Süre", value: progress.map { TimeText.spoken($0.duration) } ?? "Bilinmiyor"),
        ]
        if let progress {
            if progress.isStarted {
                lines.append(InfoLine(title: "Kalınan yer", value: "\(TimeText.spoken(progress.position)), yüzde \(progress.percent)"))
            }
            let kilobits = Double(item.size) * 8 / 1000 / progress.duration
            if kilobits >= 1 {
                lines.append(InfoLine(title: "Ortalama bit hızı", value: "Saniyede \(Int(kilobits.rounded()).formatted()) kilobit"))
            }
        }
        lines.append(InfoLine(title: "Dosyanın özgün adı", value: fileName))
        return lines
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
            FileInfoSheet(target: target, positions: model.positions)
                .accessibilityAction(.magicTap) { model.player.toggle() }
        }
    }
}

private struct FileInfoSheet: View {
    let target: FileInfoTarget
    let positions: PositionStore

    @Environment(\.dismiss) private var dismiss
    @State private var content: MediaContent?
    @State private var isReading = true

    var body: some View {
        NavigationStack {
            List {
                section(nil, target.generalLines(progress: progress))
                section(nil, target.lines)
                // Sonradan gelen bilgiler sonda; VoiceOver okurken yukarıdaki satırlar yer değiştirmesin.
                if let content {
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
                content = await MediaContent.read(target.item.url)
                isReading = false
            }
        }
    }

    private var progress: FileProgress? {
        let read = content.flatMap { $0.duration > 0 ? $0.duration : nil }
        return FileProgress(positions.entries[target.item.fingerprint], duration: target.duration ?? read)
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
