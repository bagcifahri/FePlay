import AVFoundation
import SwiftUI

/// Listelerdeki dosya satırı. VoiceOver tek öğe olarak okur.
struct MediaRow: View {
    let title: String
    let kind: MediaItem.Kind
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: kind.symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline)
            }
            .foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct InboxRow: View {
    let item: InboxItem
    let isSaved: Bool

    private enum Playability: Equatable {
        case checking
        case playable(Double)
        case unsupported
    }

    @State private var playability = Playability.checking

    var body: some View {
        MediaRow(title: item.name, kind: kind, detail: detail)
            .task(id: item.url) { await check() }
    }

    private var kind: MediaItem.Kind { MediaItem.Kind(fileExtension: item.url.pathExtension) }

    private var detail: String {
        var parts = [kind.name]
        switch playability {
        case .checking: break
        case let .playable(duration): parts.append(TimeText.spoken(duration))
        case .unsupported: parts.append("bu tür henüz desteklenmiyor")
        }
        parts.append(item.size.formatted(.byteCount(style: .file)))
        if isSaved { parts.append("kaydedildi") }
        return parts.joined(separator: ", ")
    }

    /// Süre bir kez okunur; liste kaydırıldıkça dosya yeniden açılmaz.
    @MainActor private static var known: [String: Double] = [:]

    private func check() async {
        let key = "\(item.url.path(percentEncoded: false))|\(item.size)"
        if let duration = Self.known[key] {
            playability = .playable(duration)
            return
        }
        do {
            let (duration, isPlayable) = try await AVURLAsset(url: item.url).load(.duration, .isPlayable)
            guard isPlayable, duration.isNumeric else {
                playability = .unsupported
                return
            }
            let seconds = duration.seconds.rounded()
            Self.known[key] = seconds
            playability = .playable(seconds)
        } catch {
            if !Task.isCancelled { playability = .unsupported }
        }
    }
}
