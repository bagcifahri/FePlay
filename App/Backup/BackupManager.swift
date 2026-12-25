import Foundation
import Observation

/// Yedek alma ve geri yükleme. Geri yükleme hiçbir dosyayı silmez, yalnızca eksikleri ekler.
@MainActor
@Observable
final class BackupManager {
    struct Report: Equatable {
        var added = 0
        /// Yedekte dosyası bulunmayan ya da kopyalanamayan kayıtlar.
        var missing = 0
    }

    /// Süren işin açıklaması; iş yoksa `nil`.
    private(set) var status: String?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let fileSettings: FileSettingsStore
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let playlists: PlaylistStore
    @ObservationIgnored private let bookmarks: BookmarkStore
    @ObservationIgnored private let positions: PositionStore

    init(
        settings: AppSettings, fileSettings: FileSettingsStore, library: LibraryStore, playlists: PlaylistStore,
        bookmarks: BookmarkStore, positions: PositionStore = PositionStore()
    ) {
        self.settings = settings
        self.fileSettings = fileSettings
        self.library = library
        self.playlists = playlists
        self.bookmarks = bookmarks
        self.positions = positions
    }

    func create(includingFiles: Bool) async throws -> URL {
        let backup = Backup(
            settings: settings.data, fileSettings: fileSettings.all, sort: library.sort, items: library.items,
            folders: library.folders, playlists: playlists.playlists, bookmarks: bookmarks.all, positions: positions.entries()
        )
        let files = includingFiles ? library.files : nil
        return try await working("Yedek hazırlanıyor") {
            try await Task.detached(priority: .userInitiated) { try backup.write(files: files) }.value
        }
    }

    func restore(from url: URL) async throws -> Report {
        try await working("Yedek okunuyor") {
            // Seçilen klasöre erişim, bütün dosyalar kopyalanana dek açık kalmalı.
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let (backup, files) = try await Task.detached(priority: .userInitiated) { try Backup.read(url) }.value
            let (report, ids) = await library.restore(backup.items, folders: backup.folders, from: files) { current, total in
                self.status = "Geri yükleniyor: \(current) / \(total)"
            }
            playlists.merge(backup.playlists ?? [], ids: ids)
            bookmarks.merge(backup.bookmarks)
            positions.merge(backup.positions)
            library.sort = backup.sort
            fileSettings.merge(backup.fileSettings ?? [:])
            settings.values = AppSettings.values(from: backup.settings)
            return report
        }
    }

    private func working<Result>(_ title: String, _ work: () async throws -> Result) async rethrows -> Result {
        status = title
        Announcer.say(title)
        let background = BackgroundTime()
        defer {
            status = nil
            background.end()
        }
        return try await work()
    }
}
