import Foundation
import Observation
import UIKit

/// Voice Dream'deki kitapları Kaydedilenler'e ekler. Burada zaten olanları ikinci kez eklemez, hiçbir şeyi silmez.
@MainActor
@Observable
final class VoiceDreamImporter {
    struct Report: Equatable {
        var added = 0
        var existing = 0
        var positions = 0
        var bookmarks = 0
        /// Alınamayan kitaplar ve nedenleri.
        var failures: [String] = []
        var isCancelled = false
    }

    struct Message: Equatable {
        let title: String
        let detail: String
    }

    static let folderName = "Voice Dream"

    /// Süren işin açıklaması; iş yoksa `nil`.
    private(set) var status: String?
    /// Biten aktarımın kullanıcıya gösterilecek sonucu.
    var message: Message?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let bookmarks: BookmarkStore
    @ObservationIgnored private let positions: PositionStore

    init(library: LibraryStore, bookmarks: BookmarkStore, positions: PositionStore) {
        self.library = library
        self.bookmarks = bookmarks
        self.positions = positions
    }

    func start(_ folder: URL) {
        guard task == nil else { return }
        task = Task {
            let result = await run(folder)
            task = nil
            // Klasör seçici kapanırken açılan uyarıyı iOS göstermeyebiliyor.
            try? await Task.sleep(for: .milliseconds(600))
            message = result
        }
    }

    func cancel() { task?.cancel() }

    private func run(_ folder: URL) async -> Message {
        do {
            let report = try await importBooks(from: folder)
            return Message(title: report.isCancelled ? "Aktarım durduruldu" : "Aktarım bitti", detail: Self.detail(report))
        } catch {
            return Message(title: "Aktarılamadı", detail: error.localizedDescription)
        }
    }

    func importBooks(from root: URL) async throws -> Report {
        status = "Voice Dream klasörü okunuyor"
        Announcer.say("Voice Dream klasörü okunuyor")
        let background = BackgroundTime()
        // Telefon kendiliğinden kilitlenirse aktarım durur.
        let wasIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        let isScoped = root.startAccessingSecurityScopedResource()
        defer {
            if isScoped { root.stopAccessingSecurityScopedResource() }
            UIApplication.shared.isIdleTimerDisabled = wasIdleTimerDisabled
            VoiceDreamLibrary.removeLeftovers()
            background.end()
            status = nil
        }

        let folders = try await Task.detached(priority: .userInitiated) { try await VoiceDreamLibrary.folders(in: root) }.value
        guard !folders.isEmpty else { throw ImportError.nothingFound }
        var report = Report()
        for (index, folder) in folders.enumerated() {
            if Task.isCancelled {
                report.isCancelled = true
                break
            }
            status = "Aktarılıyor: \(index + 1) / \(folders.count)"
            do {
                let work = Task.detached(priority: .userInitiated) { try await VoiceDreamLibrary.prepare(folder) }
                let book = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                await add(book, to: &report)
                try? FileManager.default.removeItem(at: book.file.deletingLastPathComponent())
            } catch {
                if Task.isCancelled {
                    report.isCancelled = true
                    break
                }
                NSLog("FePlay: Voice Dream kitabı alınamadı: %@", String(describing: error))
                let name = await Task.detached { Self.name(of: folder) }.value
                report.failures.append("\(name): \(error.localizedDescription)")
            }
        }
        return report
    }

    private func add(_ book: VoiceDreamLibrary.Prepared, to report: inout Report) async {
        let known = Set(library.items.map(\.id))
        guard
            let id = await library.save(MediaItem(url: book.file, title: book.title), duration: book.duration, quietly: true),
            let saved = library.items.first(where: { $0.id == id })
        else {
            report.failures.append(library.errorMessage ?? book.title)
            library.errorMessage = nil
            return
        }
        if known.contains(id) {
            report.existing += 1
        } else {
            report.added += 1
            if let folder = library.folder(named: Self.folderName) ?? library.addFolder(Self.folderName) {
                library.put([id], in: folder.id)
            }
        }
        let key = library.mediaItem(for: saved).fingerprint
        if let position = book.position, let duration = book.duration, position > 5, duration - position > 10 {
            // FePlay'de daha sonra okunduysa oradaki yer korunur.
            let entry = PositionStore.Entry(position: position, savedAt: book.openedAt ?? .distantPast, duration: duration)
            let old = positions.entries[key]
            positions.merge([key: entry])
            if positions.entries[key]?.savedAt == entry.savedAt, old?.savedAt != entry.savedAt { report.positions += 1 }
        }
        if !book.bookmarks.isEmpty {
            let count = bookmarks.all[key]?.count ?? 0
            bookmarks.merge([key: book.bookmarks])
            report.bookmarks += (bookmarks.all[key]?.count ?? 0) - count
        }
    }

    /// Kitabın kendisi okunamadıysa klasöründeki dosyanın adı.
    private nonisolated static func name(of folder: URL) -> String {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return (files.first { $0.pathExtension != VoiceDreamLibrary.metadataExtension }?.deletingPathExtension() ?? folder)
            .lastPathComponent.withWholeLetters
    }

    enum ImportError: LocalizedError {
        case nothingFound

        var errorDescription: String? {
            "Seçtiğin klasörde Voice Dream kitabı bulunamadı. iCloud Drive'daki Voice Dream klasörünün içinde Library klasörünü seç."
        }
    }

    static func detail(_ report: Report) -> String {
        var parts = [report.added == 0 ? "Eklenecek yeni kitap yoktu." : "\(report.added) kitap Kaydedilenler'de \(folderName) klasörüne eklendi."]
        if report.existing > 0 { parts.append("\(report.existing) kitap zaten vardı.") }
        if report.positions > 0 { parts.append("\(report.positions) kitapta kaldığın yer alındı.") }
        if report.bookmarks > 0 { parts.append("\(report.bookmarks) yer işareti alındı.") }
        if !report.failures.isEmpty {
            let shown = report.failures.prefix(5).joined(separator: "\n")
            parts.append("\(report.failures.count) kitap alınamadı:\n\(shown)" + (report.failures.count > 5 ? "\nve diğerleri" : ""))
        }
        return parts.joined(separator: " ")
    }
}
