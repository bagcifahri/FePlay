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
        PickedMovie.removeOldCopies()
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
            try PickedMovie(url: adopt(received.file))
        }
    }

    private static let directory = URL.cachesDirectory.appending(path: "Fotograflar", directoryHint: .isDirectory)

    /// Dosyanın özgün adı korunsun diye her kopya kendi klasörüne konur.
    private static func adopt(_ file: URL) throws -> URL {
        let folder = directory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
    }

    /// Kaydedilmeyen videolar yer kaplamasın diye bir hafta sonra silinir.
    static func removeOldCopies(olderThan age: TimeInterval = 7 * 24 * 3600) {
        let fileManager = FileManager.default
        let folders = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in folders {
            let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            if let created, Date.now.timeIntervalSince(created) > age { try? fileManager.removeItem(at: folder) }
        }
    }
}
