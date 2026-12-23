import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct InboxRow: View {
    let item: InboxItem

    private enum Playability: Equatable {
        case checking
        case playable(Duration)
        case unsupported
    }

    @State private var playability = Playability.checking

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isAudio ? "waveform" : "film")
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.headline)
                Text(detail).font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .task(id: item.url) { await check() }
    }

    private var isAudio: Bool {
        UTType(filenameExtension: item.url.pathExtension)?.conforms(to: .audio) == true
    }

    private var detail: String {
        var parts = [isAudio ? "Ses" : "Video"]
        switch playability {
        case .checking: break
        case let .playable(duration):
            parts.append(duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        case .unsupported: parts.append("bu tür henüz desteklenmiyor")
        }
        parts.append(item.size.formatted(.byteCount(style: .file)))
        return parts.joined(separator: ", ")
    }

    /// Eklentiden gelen dosyanın gerçekten okunabildiğini de doğrular.
    private func check() async {
        do {
            let (duration, isPlayable) = try await AVURLAsset(url: item.url).load(.duration, .isPlayable)
            playability = isPlayable && duration.isNumeric
                ? .playable(.seconds(duration.seconds.rounded()))
                : .unsupported
        } catch is CancellationError {
            return
        } catch {
            playability = .unsupported
        }
    }
}
