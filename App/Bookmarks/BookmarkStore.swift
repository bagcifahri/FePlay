import Foundation
import Observation

struct Bookmark: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var time: Double
    var name: String
    var note: String

    init(id: UUID = UUID(), time: Double, name: String, note: String = "") {
        self.id = id
        self.time = time
        self.name = name
        self.note = note
    }
}

/// Dosyaların yer işaretleri. Dosya adı ve boyutuyla tutulur; aynı dosya Son Açılanlar'dan da
/// Kaydedilenler'den de açılsa işaretleri yerindedir.
@MainActor
@Observable
final class BookmarkStore {
    var errorMessage: String?
    @ObservationIgnored var onChange: (() -> Void)?
    private(set) var all: [String: [Bookmark]] = [:]
    @ObservationIgnored private let file: URL

    init(directory: URL = .applicationSupportDirectory) {
        file = directory.appending(path: "yer-isaretleri.json")
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        do {
            all = try JSONDecoder().decode([String: [Bookmark]].self, from: Data(contentsOf: file))
        } catch {
            // Okunamayan dosyanın üzerine yazılmaz, kenara konur.
            let backup = directory.appending(path: "yer-isaretleri-bozuk.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: file, to: backup)
            errorMessage = "Yer işaretleri okunamadı. Yeni yer işaretleri ekleyebilirsin."
            NSLog("FePlay: yer işaretleri okunamadı: %@", String(describing: error))
        }
    }

    /// Dosyadaki sıralarıyla.
    func bookmarks(for item: MediaItem?) -> [Bookmark] {
        item.flatMap { all[$0.fingerprint] } ?? []
    }

    /// Aynı yerde zaten bir işaret varsa `nil`.
    @discardableResult
    func add(at time: Double, for item: MediaItem) -> Bookmark? {
        let existing = bookmarks(for: item)
        guard !existing.contains(where: { abs($0.time - time) < 0.5 }) else { return nil }
        let names = Set(existing.map(\.name))
        var number = existing.count + 1
        while names.contains(Self.standardName(number)) { number += 1 }
        let bookmark = Bookmark(time: time, name: Self.standardName(number))
        set(existing + [bookmark], for: item)
        return bookmark
    }

    /// Boş ad kabul edilmez; eski ad kalır.
    func update(_ bookmark: Bookmark, for item: MediaItem) {
        var list = bookmarks(for: item)
        guard let index = list.firstIndex(where: { $0.id == bookmark.id }) else { return }
        var bookmark = bookmark
        bookmark.name = bookmark.name.trimmingCharacters(in: .whitespacesAndNewlines)
        bookmark.note = bookmark.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if bookmark.name.isEmpty { bookmark.name = list[index].name }
        list[index] = bookmark
        set(list, for: item)
    }

    func remove(_ id: UUID, for item: MediaItem) {
        set(bookmarks(for: item).filter { $0.id != id }, for: item)
    }

    /// Yedekteki işaretleri ekler; aynı işaret ya da aynı yerdeki işaret ikinci kez eklenmez.
    func merge(_ others: [String: [Bookmark]]) {
        for (fingerprint, bookmarks) in others {
            var list = all[fingerprint] ?? []
            for bookmark in bookmarks where !list.contains(where: { $0.id == bookmark.id || abs($0.time - bookmark.time) < 0.5 }) {
                list.append(bookmark)
            }
            all[fingerprint] = list.isEmpty ? nil : list.sorted { $0.time < $1.time }
        }
        persist()
    }

    private static func standardName(_ number: Int) -> String { "Yer işareti \(number)" }

    private func set(_ list: [Bookmark], for item: MediaItem) {
        all[item.fingerprint] = list.isEmpty ? nil : list.sorted { $0.time < $1.time }
        persist()
    }

    private func persist() {
        defer { onChange?() }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(all).write(to: file, options: .atomic)
        } catch {
            errorMessage = "Yer işaretleri kaydedilemedi. \(error.localizedDescription)"
        }
    }
}
