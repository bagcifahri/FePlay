import CoreTransferable
import Foundation
import Observation
import PhotosUI
import SwiftUI

/// Fotoğraflar'dan seçilenleri geçici olarak hazırlar. iOS bunları yalnızca kopya olarak verir.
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

    struct Picked {
        var movies: [URL] = []
        /// Yazısı okunacak fotoğraflar.
        var images: [Data] = []
        var failed = 0
    }

    func load(_ selection: [PhotosPickerItem]) async -> Picked {
        isCancelled = false
        var picked = Picked()
        for (index, item) in selection.enumerated() {
            status = Status(current: index + 1, total: selection.count)
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
                if let image = await load(Data.self, from: item) { picked.images.append(image) } else { picked.failed += 1 }
            } else {
                if let movie = await load(PickedMovie.self, from: item) { picked.movies.append(movie.url) } else { picked.failed += 1 }
            }
            if isCancelled { break }
        }
        status = nil
        progress = nil
        return isCancelled ? Picked() : picked
    }

    func cancel() {
        isCancelled = true
        progress?.cancel()
        status = nil
    }

    private func load<Value: Transferable & Sendable>(_ type: Value.Type, from item: PhotosPickerItem) async -> Value? {
        await withCheckedContinuation { continuation in
            progress = item.loadTransferable(type: type) { @Sendable result in
                continuation.resume(returning: (try? result.get()) ?? nil)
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
