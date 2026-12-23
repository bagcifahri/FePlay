import Foundation
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class ShareModel {
    enum Phase: Equatable {
        case working(current: Int, total: Int)
        case finished(added: Int, failed: Int)
        case storageUnavailable
    }

    private(set) var phase = Phase.working(current: 1, total: 1)
    /// O an kopyalanan dosyanın ilerlemesi.
    private(set) var progress: Progress?

    func importFiles(from providers: [NSItemProvider]) async {
        guard let inbox = SharedStorage.inbox() else {
            phase = .storageUnavailable
            return
        }

        let media = providers.compactMap { provider in
            Self.mediaType(of: provider).map { (provider: provider, type: $0) }
        }
        var added = 0
        for (index, item) in media.enumerated() {
            phase = .working(current: index + 1, total: media.count)
            do {
                try await copy(item.provider, type: item.type, to: inbox)
                added += 1
            } catch {
                NSLog("FePlay: dosya eklenemedi: %@", String(describing: error))
            }
        }
        progress = nil
        phase = .finished(added: added, failed: media.count - added)
    }

    private static func mediaType(of provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first {
            UTType($0)?.conforms(to: .audiovisualContent) == true
        }
    }

    private func copy(_ provider: NSItemProvider, type: String, to inbox: Inbox) async throws {
        let suggestedName = provider.suggestedName
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            progress = provider.loadFileRepresentation(forTypeIdentifier: type) { @Sendable url, error in
                // Geçici dosya bu blok bitince silinir; kopya burada alınmalı.
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    return
                }
                do {
                    try inbox.add(copying: url, suggestedName: suggestedName)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
