import CoreTransferable
import Foundation
import Observation
import PhotosUI
import SwiftUI

/// Fotoğraflar'dan seçilen videoları geçici olarak hazırlar. iOS bu videoları yalnızca kopya olarak verir.
@MainActor
@Observable
final class PhotoImporter {
    struct Status: Equatable {
        var current: Int
        var total: Int
    }

    /// Kopyalama sürmüyorsa `nil`.
    private(set) var status: Status?
    private(set) var progress: Progress?
    @ObservationIgnored private var isCancelled = false

    init() {
        TemporaryCopies.removeOld()
    }

    func importMovies(_ selection: [PhotosPickerItem]) async -> (urls: [URL], failed: Int) {
        isCancelled = false
        var urls: [URL] = []
        var failed = 0
        for (index, item) in selection.enumerated() {
            status = Status(current: index + 1, total: selection.count)
            let url = await load(item)
            if isCancelled { break }
            if let url { urls.append(url) } else { failed += 1 }
        }
        status = nil
        progress = nil
        return isCancelled ? ([], 0) : (urls, failed)
    }

    func cancel() {
        isCancelled = true
        progress?.cancel()
        status = nil
    }

    private func load(_ item: PhotosPickerItem) async -> URL? {
        await withCheckedContinuation { continuation in
            progress = item.loadTransferable(type: PickedMovie.self) { @Sendable result in
                continuation.resume(returning: (try? result.get())?.url)
            }
        }
    }
}

struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            try PickedMovie(url: TemporaryCopies.add(received.file))
        }
    }
}
